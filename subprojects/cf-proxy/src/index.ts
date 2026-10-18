/**
 * Cloudflare Workers 版教务代理。
 *
 * 与 `subprojects/go_proxy/main.go` 协议完全一致（Dart 侧无需改动）：
 *   POST /__proxy__/session   → { ok, hasActiveLogin }
 *   POST /__proxy__/request   → { statusCode, reasonPhrase, headers, bodyBase64, hasActiveLogin }
 *   GET  /__proxy__/health    → { ok, ... }
 *
 * 与 Go 版的两处结构性差异：
 *   1. 会话状态（上游 Cookie）从进程内存改为 Durable Object：
 *      每个 sessionID 一个对象，单实例强一致，等价于 Go 的 map + RWMutex。
 *   2. cleanupLoop 改为 Durable Object 的 alarm()：最后一次访问 2 小时后自动清空。
 *
 * 安全约束：
 *   - ALLOWED_TARGETS 按 scheme+host+port 精确限制可代理的源站，未配置则全部拒绝；
 *     初始 URL 与每一跳重定向都用同一规则校验。
 *   - ALLOWED_ORIGINS 限制可带凭据访问的浏览器来源，未配置则拒绝所有带 Origin 的请求。
 *   - 响应头只透传 content-type / location / cache-control，避免上游 Set-Cookie 泄漏到浏览器。
 *   - 不记录任何请求内容，日志只打方法、域名与状态码。
 */

export interface Env {
  PROXY_SESSION: DurableObjectNamespace;
  /** 逗号分隔的精确源站，如 https://bkjw.njust.edu.cn；不支持通配符。 */
  ALLOWED_TARGETS?: string;
  /** 旧配置，仅在 ALLOWED_TARGETS 缺失时兼容：每项视为 https://host。 */
  ALLOWED_HOSTS?: string;
  /** 逗号分隔的浏览器来源，可含 http://localhost:* 与 http://127.0.0.1:*。 */
  ALLOWED_ORIGINS?: string;
  PROXY_TOKEN?: string;
}

const SESSION_COOKIE = 'njust_schedule_proxy_session';
const IDLE_TIMEOUT_MS = 2 * 60 * 60 * 1000;
const UPSTREAM_TIMEOUT_MS = 40_000;
const MAX_BODY_BYTES = 8 * 1024 * 1024;
const MAX_REDIRECTS = 10;
const PASSTHROUGH_HEADERS = new Set(['content-type', 'location', 'cache-control']);
const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308]);

interface ProxyEnvelope {
  method?: string;
  url?: string;
  headers?: Record<string, string>;
  bodyBase64?: string | null;
  followRedirects?: boolean;
}

interface StoredCookie {
  name: string;
  value: string;
  domain: string;
  path: string;
  expiresAt?: number;
}

/* ------------------------------------------------------------------ *
 * Worker 入口
 * ------------------------------------------------------------------ */

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const origin = request.headers.get('origin')?.trim();
    if (origin && !isAllowedOrigin(origin, env)) {
      return jsonResponse(baseHeaders(), 403, { error: '来源不被允许' });
    }
    const cors = corsHeaders(origin);
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: cors });
    }

    const url = new URL(request.url);
    try {
      if (url.pathname === '/__proxy__/health') {
        return jsonResponse(cors, 200, await handleHealth(env));
      }
      if (url.pathname === '/__proxy__/session') {
        return jsonResponse(cors, 200, await handleSession(request, env, cors));
      }
      if (url.pathname === '/__proxy__/request') {
        return jsonResponse(cors, 200, await handleRequest(request, env, cors));
      }
      return jsonResponse(cors, 404, { error: '接口不存在' });
    } catch (error) {
      const detail = error instanceof Error ? error.message : String(error);
      return jsonResponse(cors, 500, { error: '代理内部错误', detail });
    }
  },
};

async function handleHealth(env: Env): Promise<Record<string, unknown>> {
  return {
    ok: true,
    runtime: 'cloudflare-workers',
    // 部署后第一件事就是看这个值：教务登录链依赖逐跳处理 302，
    // 一旦运行时把 manual 重定向变成 opaque response（status 0、无 Location），
    // 登录流程会静默失败，这里直接把能力探测结果暴露出来。
    manualRedirect: await probeManualRedirect(),
    allowedTargetsConfigured: parseAllowedTargets(env).size > 0,
    allowedOriginsConfigured: parseList(env.ALLOWED_ORIGINS).length > 0,
    // 兼容旧健康检查字段
    allowedHostsConfigured: parseAllowedTargets(env).size > 0,
  };
}

async function handleSession(
  request: Request,
  env: Env,
  cors: Headers,
): Promise<Record<string, unknown>> {
  let reset = false;
  if (request.method === 'POST') {
    const raw = (await request.text()).trim();
    if (raw.length > 0) {
      try {
        const parsed = JSON.parse(raw) as { reset?: boolean };
        reset = parsed.reset === true;
      } catch {
        return { error: '代理请求格式无效' };
      }
    }
  }

  const { sessionId, isNew } = resolveSessionId(request);
  const result = (await callSession(env, sessionId, '/session', { reset })) as {
    hasActiveLogin: boolean;
  };
  setSessionCookie(cors, sessionId, isNew || reset);
  return { ok: true, hasActiveLogin: result.hasActiveLogin };
}

async function handleRequest(
  request: Request,
  env: Env,
  cors: Headers,
): Promise<Record<string, unknown>> {
  if (request.method !== 'POST') {
    return { error: '仅支持 POST 代理请求' };
  }

  let envelope: ProxyEnvelope;
  try {
    envelope = (await request.json()) as ProxyEnvelope;
  } catch {
    return { error: '代理请求格式无效' };
  }

  const method = (envelope.method ?? '').trim().toUpperCase();
  const rawUrl = (envelope.url ?? '').trim();
  if (!method || !rawUrl) {
    return { error: '代理请求缺少 method 或 url' };
  }

  let target: URL;
  try {
    target = new URL(rawUrl);
  } catch {
    return { error: '代理目标地址无效' };
  }
  if (target.protocol !== 'https:' && target.protocol !== 'http:') {
    return { error: '代理目标地址无效' };
  }
  if (!isAllowedTarget(target, env)) {
    return { error: '代理目标地址不在允许范围内' };
  }

  let bodyBase64: string | null = null;
  if (envelope.bodyBase64 && envelope.bodyBase64.length > 0) {
    if (envelope.bodyBase64.length > MAX_BODY_BYTES) {
      return { error: '代理请求体过大' };
    }
    bodyBase64 = envelope.bodyBase64;
  }

  const { sessionId, isNew } = resolveSessionId(request);
  const result = (await callSession(env, sessionId, '/request', {
    method,
    url: target.toString(),
    headers: envelope.headers ?? {},
    bodyBase64,
    followRedirects: envelope.followRedirects === true,
  })) as Record<string, unknown>;

  setSessionCookie(cors, sessionId, isNew);

  if (typeof result.error === 'string') {
    return result;
  }
  return result;
}

/* ------------------------------------------------------------------ *
 * 会话路由
 * ------------------------------------------------------------------ */

function resolveSessionId(request: Request): { sessionId: string; isNew: boolean } {
  const cookieHeader = request.headers.get('cookie');
  if (cookieHeader) {
    for (const part of cookieHeader.split(';')) {
      const [name, ...rest] = part.split('=');
      if (name?.trim() === SESSION_COOKIE) {
        const value = rest.join('=').trim();
        if (value.length > 0) return { sessionId: value, isNew: false };
      }
    }
  }
  return { sessionId: createSessionId(), isNew: true };
}

async function callSession(
  env: Env,
  sessionId: string,
  path: string,
  payload: unknown,
): Promise<unknown> {
  const stub = env.PROXY_SESSION.get(env.PROXY_SESSION.idFromName(sessionId));
  const response = await stub.fetch(`https://session.internal${path}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(payload ?? {}),
  });
  return response.json();
}

/* ------------------------------------------------------------------ *
 * Durable Object：一个会话 = 一份上游 Cookie
 * ------------------------------------------------------------------ */

export class ProxySession {
  private cookies: StoredCookie[] | null = null;
  private lastAccessAt = Date.now();

  constructor(
    private readonly state: DurableObjectState,
    private readonly env: Env,
  ) {}

  async fetch(request: Request): Promise<Response> {
    await this.load();
    const url = new URL(request.url);

    if (url.pathname === '/session') {
      const payload = (await request.json().catch(() => ({}))) as { reset?: boolean };
      if (payload.reset === true) {
        await this.clearCookies();
      }
      await this.touch();
      return this.reply({ ok: true, hasActiveLogin: this.hasActiveLogin() });
    }

    if (url.pathname === '/request') {
      const envelope = (await request.json()) as ProxyEnvelope;
      await this.touch();
      try {
        return this.reply(await this.send(envelope));
      } catch (error) {
        const detail = error instanceof Error ? error.message : String(error);
        return this.reply({ error: '代理请求失败', detail });
      }
    }

    return this.reply({ error: 'unknown route' }, 404);
  }

  /** alarm() 替代 Go 版的 cleanupLoop：空闲超时后清空会话。 */
  async alarm(): Promise<void> {
    await this.state.storage.deleteAll();
    this.cookies = [];
  }

  private async send(
    envelope: ProxyEnvelope,
  ): Promise<Record<string, unknown>> {
    const method = (envelope.method ?? 'GET').toUpperCase();
    let current = new URL(envelope.url as string);
    let methodInFlight = method;
    let bodyBase64: string | null = envelope.bodyBase64 ?? null;

    const headers = new Headers();
    for (const [key, value] of Object.entries(envelope.headers ?? {})) {
      if (value != null) headers.set(key, String(value));
    }

    for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
      if (!isAllowedTarget(current, this.env)) {
        return { error: '代理目标地址不在允许范围内' };
      }

      const cookieHeader = this.buildCookieHeader(current);
      if (cookieHeader) headers.set('cookie', cookieHeader);
      else headers.delete('cookie');

      const response = await this.fetchOnce(methodInFlight, current, headers, bodyBase64);
      if (typeof response.error === 'string') {
        return response;
      }

      // 只有 followRedirects 时才在服务端继续跳；否则把 3xx 原样交给 Dart 侧处理。
      if (envelope.followRedirects !== true) {
        return response;
      }
      const responseHeaders = (response.headers ?? {}) as Record<string, string>;
      const location = responseHeaders['location'];
      const status = Number(response.statusCode);
      if (!location || !REDIRECT_STATUSES.has(status)) {
        return response;
      }
      if (hop === MAX_REDIRECTS) {
        return response;
      }

      const next = new URL(location, current);
      if (next.origin !== current.origin) {
        headers.delete('cookie');
        headers.delete('authorization');
        headers.delete('host');
      }
      // 与初始 URL 同一套规则；https 不得降级到 http。
      if (!isAllowedTarget(next, this.env)) {
        return { error: '代理目标地址不在允许范围内' };
      }
      if (current.protocol === 'https:' && next.protocol !== 'https:') {
        return { error: '不允许重定向降级到 http' };
      }
      const toGet = status === 303 || (methodInFlight === 'POST' && (status === 301 || status === 302));
      if (toGet) {
        methodInFlight = 'GET';
        bodyBase64 = null;
      }
      current = next;
    }

    return { error: '重定向次数过多' };
  }

  private async fetchOnce(
    method: string,
    target: URL,
    headers: Headers,
    bodyBase64Value: string | null,
  ): Promise<Record<string, unknown>> {
    const init: RequestInit = {
      method,
      headers,
      redirect: 'manual',
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
    };
    if (bodyBase64Value && method !== 'GET' && method !== 'HEAD') {
      init.body = decodeBase64(bodyBase64Value);
    }

    const response = await fetch(target.toString(), init);
    if (response.status === 0 || (response.type as string) === 'opaqueredirect') {
      return {
        error: '代理请求失败',
        detail:
          'runtime 未返回可用的重定向响应（opaque response），无法处理教务登录跳转链',
      };
    }

    await this.absorbSetCookies(response, target);

    const body = new Uint8Array(await response.arrayBuffer());
    if (body.byteLength > MAX_BODY_BYTES) {
      return { error: '代理响应体过大' };
    }

    const sanitized: Record<string, string> = {};
    response.headers.forEach((value, key) => {
      const normalized = key.toLowerCase();
      if (PASSTHROUGH_HEADERS.has(normalized)) sanitized[normalized] = value;
    });

    return {
      statusCode: response.status,
      reasonPhrase: response.statusText,
      headers: sanitized,
      bodyBase64: encodeBase64(body),
      hasActiveLogin: this.hasActiveLogin(),
    };
  }

  private async absorbSetCookies(response: Response, target: URL): Promise<void> {
    const jar = this.cookies ?? (this.cookies = []);
    const raw = readSetCookies(response);
    for (const header of raw) {
      const parsed = parseSetCookie(header, target.host);
      if (!parsed) continue;
      const index = jar.findIndex(
        (item) =>
          item.name === parsed.name &&
          item.domain === parsed.domain &&
          item.path === parsed.path,
      );
      if (parsed.value === '') {
        if (index >= 0) jar.splice(index, 1);
        continue;
      }
      if (index >= 0) jar[index] = parsed;
      else jar.push(parsed);
    }
    await this.persist();
  }

  private buildCookieHeader(target: URL): string {
    const jar = this.cookies ?? [];
    const now = Date.now();
    const host = target.host.toLowerCase();
    const path = target.pathname || '/';
    const usable = jar.filter((cookie) => {
      if (cookie.expiresAt != null && cookie.expiresAt <= now) return false;
      const domain = cookie.domain.toLowerCase();
      const domainHit = host === domain || host.endsWith(`.${domain}`);
      if (!domainHit) return false;
      return path.startsWith(cookie.path || '/');
    });
    if (usable.length === 0) return '';
    usable.sort((a, b) => b.path.length - a.path.length);
    return usable.map((cookie) => `${cookie.name}=${cookie.value}`).join('; ');
  }

  private hasActiveLogin(): boolean {
    const jar = this.cookies ?? [];
    return jar.some((cookie) => cookie.name === 'JSESSIONID' && cookie.value !== '');
  }

  private async load(): Promise<void> {
    if (this.cookies) return;
    const stored = await this.state.storage.get<StoredCookie[]>('cookies');
    this.cookies = stored ?? [];
  }

  private async persist(): Promise<void> {
    await this.state.storage.put('cookies', this.cookies ?? []);
  }

  private async clearCookies(): Promise<void> {
    this.cookies = [];
    await this.persist();
  }

  private async touch(): Promise<void> {
    this.lastAccessAt = Date.now();
    await this.state.storage.setAlarm(Date.now() + IDLE_TIMEOUT_MS);
  }

  private reply(value: Record<string, unknown>, status = 200): Response {
    return new Response(JSON.stringify(value), {
      status,
      headers: { 'content-type': 'application/json' },
    });
  }
}

/* ------------------------------------------------------------------ *
 * Cookie 解析
 * ------------------------------------------------------------------ */

function readSetCookies(response: Response): string[] {
  const headers = response.headers as Headers & { getSetCookie?: () => string[] };
  if (typeof headers.getSetCookie === 'function') {
    return headers.getSetCookie();
  }
  const single = headers.get('set-cookie');
  return single ? [single] : [];
}

function parseSetCookie(header: string, fallbackHost: string): StoredCookie | null {
  const parts = header.split(';');
  const pair = parts.shift();
  if (!pair) return null;
  const eq = pair.indexOf('=');
  if (eq <= 0) return null;

  const name = pair.slice(0, eq).trim();
  let value = pair.slice(eq + 1).trim();
  if (value.startsWith('"') && value.endsWith('"') && value.length > 1) {
    value = value.slice(1, -1);
  }
  if (!name) return null;

  let domain = fallbackHost.replace(/:\d+$/, '');
  let path = '/';
  let expiresAt: number | undefined;

  for (const attribute of parts) {
    const sep = attribute.indexOf('=');
    const key = (sep === -1 ? attribute : attribute.slice(0, sep)).trim().toLowerCase();
    const raw = sep === -1 ? '' : attribute.slice(sep + 1).trim();
    if (key === 'domain' && raw) {
      domain = raw.replace(/^\./, '').replace(/:\d+$/, '');
    } else if (key === 'path' && raw) {
      path = raw.startsWith('/') ? raw : '/';
    } else if (key === 'max-age') {
      const seconds = Number.parseInt(raw, 10);
      if (Number.isFinite(seconds)) {
        expiresAt = seconds <= 0 ? 0 : Date.now() + seconds * 1000;
      }
    } else if (key === 'expires') {
      const parsed = Date.parse(raw);
      if (!Number.isNaN(parsed)) expiresAt = parsed;
    }
  }

  return { name, value, domain, path, expiresAt };
}

/* ------------------------------------------------------------------ *
 * 工具
 * ------------------------------------------------------------------ */

function parseList(raw: string | undefined): string[] {
  return (raw ?? '')
    .split(',')
    .map((entry) => entry.trim())
    .filter(Boolean);
}

/** 把 scheme://host[:port] 规整成 URL.origin（省略默认端口）；非 http(s) 或带通配符返回 null。 */
function normalizeOrigin(value: string): string | null {
  if (value.includes('*')) return null;
  try {
    const url = new URL(value);
    if (url.protocol !== 'https:' && url.protocol !== 'http:') return null;
    return url.origin;
  } catch {
    return null;
  }
}

/** ALLOWED_TARGETS 优先；缺失时才读旧的 ALLOWED_HOSTS（host → https://host，http:// 前缀则两者都放行）。 */
function parseAllowedTargets(env: Env): Set<string> {
  const targets = new Set<string>();
  const add = (value: string) => {
    const origin = normalizeOrigin(value);
    if (origin) targets.add(origin);
  };
  if (env.ALLOWED_TARGETS !== undefined) {
    parseList(env.ALLOWED_TARGETS).forEach(add);
    return targets;
  }
  for (const entry of parseList(env.ALLOWED_HOSTS)) {
    const host = entry.replace(/^https?:\/\//i, '');
    add(`https://${host}`);
    if (/^http:\/\//i.test(entry)) add(`http://${host}`);
  }
  return targets;
}

/** 按 scheme + host + port 精确匹配；未配置时拒绝一切。 */
function isAllowedTarget(url: URL, env: Env): boolean {
  return parseAllowedTargets(env).has(url.origin);
}

/** 精确匹配；仅 http://localhost:* 与 http://127.0.0.1:* 两种回环写法支持端口通配。 */
function isAllowedOrigin(origin: string, env: Env): boolean {
  const normalized = normalizeOrigin(origin);
  if (!normalized) return false;
  return parseList(env.ALLOWED_ORIGINS).some((entry) => {
    if (entry === 'http://localhost:*' || entry === 'http://127.0.0.1:*') {
      return normalized.startsWith(entry.slice(0, -1)) && /^\d+$/.test(normalized.slice(entry.length - 1));
    }
    return normalizeOrigin(entry) === normalized;
  });
}

function baseHeaders(): Headers {
  const headers = new Headers();
  headers.set('content-type', 'application/json');
  headers.set('cache-control', 'no-store');
  return headers;
}

/** 调用前 origin 已通过校验；无 Origin 的请求不加任何 CORS 头。 */
function corsHeaders(origin: string | undefined): Headers {
  const headers = baseHeaders();
  if (origin) {
    headers.set('access-control-allow-origin', origin);
    headers.set('access-control-allow-credentials', 'true');
    headers.set('access-control-allow-methods', 'GET, POST, OPTIONS');
    headers.set('access-control-allow-headers', 'Content-Type, X-Proxy-Token');
    headers.append('vary', 'Origin');
  }
  return headers;
}

function setSessionCookie(headers: Headers, sessionId: string, isNew: boolean): void {
  if (!isNew) return;
  headers.append(
    'set-cookie',
    `${SESSION_COOKIE}=${sessionId}; Path=/; HttpOnly; Secure; SameSite=None; Max-Age=${Math.floor(
      IDLE_TIMEOUT_MS / 1000,
    )}`,
  );
}

function createSessionId(): string {
  const bytes = new Uint8Array(24);
  crypto.getRandomValues(bytes);
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function encodeBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunk = 0x8000;
  for (let offset = 0; offset < bytes.length; offset += chunk) {
    binary += String.fromCharCode(...bytes.subarray(offset, offset + chunk));
  }
  return btoa(binary);
}

function decodeBase64(value: string): Uint8Array {
  const binary = atob(value);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

/**
 * 探测 runtime 是否真的返回 3xx（而非 opaque response）。
 * 教务登录链完全依赖逐跳处理 302，这一步决定代理能不能用。
 */
async function probeManualRedirect(): Promise<string> {
  try {
    const response = await fetch('https://bkjw.njust.edu.cn/', {
      method: 'GET',
      redirect: 'manual',
    });
    if (response.status === 0 || (response.type as string) === 'opaqueredirect') {
      return 'unsupported(opaque)';
    }
    if (response.status >= 300 && response.status < 400) {
      return response.headers.get('location') ? 'ok(3xx with location)' : 'partial(no location)';
    }
    return `ok(status ${response.status})`;
  } catch (error) {
    return `probe failed: ${error instanceof Error ? error.message : String(error)}`;
  }
}

function jsonResponse(headers: Headers, status: number, value: unknown): Response {
  return new Response(JSON.stringify(value), { status, headers });
}
