import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';
import ts from 'typescript';

// 直接转译 src/index.ts 作为被测对象，不改动生产代码结构。
const source = fs.readFileSync(new URL('../src/index.ts', import.meta.url), 'utf8');
const { outputText } = ts.transpileModule(source, {
  compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ES2022 },
});
const worker = await import(`data:text/javascript;base64,${Buffer.from(outputText).toString('base64')}`);

const BASE = 'https://proxy.example/__proxy__';
const TARGETS = 'https://bkjw.njust.edu.cn';

/** 内存版 Durable Object：直接实例化 ProxySession，与生产路径一致。 */
function makeEnv(vars = {}) {
  const store = new Map();
  const state = {
    storage: {
      get: async (k) => store.get(k),
      put: async (k, v) => void store.set(k, v),
      deleteAll: async () => store.clear(),
      setAlarm: async () => {},
    },
  };
  const env = { ...vars };
  const session = new worker.ProxySession(state, env);
  env.PROXY_SESSION = {
    idFromName: (n) => n,
    get: () => ({ fetch: (url, init) => session.fetch(new Request(url, init)) }),
  };
  return env;
}

function proxyRequest(body, headers = {}) {
  return new Request(`${BASE}/request`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', ...headers },
    body: JSON.stringify(body),
  });
}

async function withFetch(fake, fn) {
  const original = globalThis.fetch;
  globalThis.fetch = fake;
  try {
    return await fn();
  } finally {
    globalThis.fetch = original;
  }
}

const get = (url, env, headers = {}) =>
  worker.default.fetch(new Request(url, { headers }), env);

test('untrusted Origin gets 403 for OPTIONS and actual requests, no ACAO', async () => {
  const env = makeEnv({ ALLOWED_TARGETS: TARGETS, ALLOWED_ORIGINS: 'https://app.example' });
  const headers = { origin: 'https://evil.example' };
  const preflight = await worker.default.fetch(
    new Request(`${BASE}/request`, { method: 'OPTIONS', headers }), env);
  const actual = await worker.default.fetch(proxyRequest({ method: 'GET', url: `${TARGETS}/` }, headers), env);
  for (const res of [preflight, actual]) {
    assert.equal(res.status, 403);
    assert.equal(res.headers.get('access-control-allow-origin'), null);
  }
});

test('Origin is denied by default when ALLOWED_ORIGINS is unset; no Origin still works', async () => {
  const env = makeEnv({});
  const denied = await get(`${BASE}/health`, env, { origin: 'https://app.example' });
  assert.equal(denied.status, 403);
  const ok = await withFetch(async () => new Response(null, { status: 200 }), () =>
    get(`${BASE}/health`, env));
  assert.equal(ok.status, 200);
  assert.equal(ok.headers.get('access-control-allow-origin'), null);
  const body = await ok.json();
  assert.equal(body.allowedTargetsConfigured, false);
  assert.equal(body.allowedOriginsConfigured, false);
});

test('allowed Origin is echoed with credentials and Vary; loopback pattern works', async () => {
  const env = makeEnv({ ALLOWED_ORIGINS: 'https://app.example,http://localhost:*' });
  for (const origin of ['https://app.example', 'http://localhost:5173']) {
    const res = await worker.default.fetch(
      new Request(`${BASE}/request`, { method: 'OPTIONS', headers: { origin } }), env);
    assert.equal(res.status, 204);
    assert.equal(res.headers.get('access-control-allow-origin'), origin);
    assert.equal(res.headers.get('access-control-allow-credentials'), 'true');
    assert.match(res.headers.get('vary') ?? '', /Origin/);
  }
  const bad = await worker.default.fetch(
    new Request(`${BASE}/request`, {
      method: 'OPTIONS',
      headers: { origin: 'http://localhost.evil.example:80' },
    }), env);
  assert.equal(bad.status, 403);
});

test('target is denied by default when ALLOWED_TARGETS is unset', async () => {
  const env = makeEnv({});
  const res = await worker.default.fetch(
    proxyRequest({ method: 'GET', url: 'https://bkjw.njust.edu.cn/' }), env);
  assert.match((await res.json()).error, /不在允许范围/);
});

test('loopback and wrong scheme/port targets are rejected', async () => {
  const env = makeEnv({ ALLOWED_TARGETS: TARGETS });
  for (const url of [
    'http://127.0.0.1/',
    'http://localhost:8080/',
    'http://bkjw.njust.edu.cn/',
    'https://bkjw.njust.edu.cn:8443/',
  ]) {
    const res = await worker.default.fetch(proxyRequest({ method: 'GET', url }), env);
    assert.match((await res.json()).error, /不在允许范围/, url);
  }
});

test('redirect to a forbidden origin is rejected', async () => {
  const env = makeEnv({ ALLOWED_TARGETS: TARGETS });
  const calls = [];
  const res = await withFetch(async (url) => {
    calls.push(String(url));
    return new Response(null, { status: 302, headers: { location: 'http://127.0.0.1/admin' } });
  }, () => worker.default.fetch(
    proxyRequest({ method: 'GET', url: 'https://bkjw.njust.edu.cn/', followRedirects: true }), env));
  assert.match((await res.json()).error, /不在允许范围/);
  assert.deepEqual(calls, ['https://bkjw.njust.edu.cn/']);
});

test('https to http downgrade redirect is rejected even if http origin is allowed', async () => {
  const env = makeEnv({ ALLOWED_TARGETS: `${TARGETS},http://bkjw.njust.edu.cn` });
  const res = await withFetch(async () =>
    new Response(null, { status: 302, headers: { location: 'http://bkjw.njust.edu.cn/' } }), () =>
    worker.default.fetch(
      proxyRequest({ method: 'GET', url: 'https://bkjw.njust.edu.cn/', followRedirects: true }), env));
  assert.match((await res.json()).error, /降级/);
});

test('allowed target succeeds and follows an allowed redirect', async () => {
  const env = makeEnv({ ALLOWED_TARGETS: `${TARGETS},https://ids.njust.edu.cn` });
  const calls = [];
  const res = await withFetch(async (url) => {
    calls.push(String(url));
    if (String(url).startsWith('https://bkjw')) {
      return new Response(null, { status: 302, headers: { location: 'https://ids.njust.edu.cn/login' } });
    }
    return new Response('hello', { status: 200, headers: { 'content-type': 'text/plain' } });
  }, () => worker.default.fetch(
    proxyRequest({ method: 'GET', url: 'https://bkjw.njust.edu.cn/', followRedirects: true }), env));
  const body = await res.json();
  assert.equal(body.statusCode, 200);
  assert.equal(Buffer.from(body.bodyBase64, 'base64').toString(), 'hello');
  assert.deepEqual(calls, ['https://bkjw.njust.edu.cn/', 'https://ids.njust.edu.cn/login']);
});

test('legacy ALLOWED_HOSTS is honored only when ALLOWED_TARGETS is absent', async () => {
  const legacy = makeEnv({ ALLOWED_HOSTS: 'bkjw.njust.edu.cn,.njust.edu.cn' });
  const ok = await withFetch(async () => new Response('x', { status: 200 }), () =>
    worker.default.fetch(proxyRequest({ method: 'GET', url: 'https://bkjw.njust.edu.cn/' }), legacy));
  assert.equal((await ok.json()).statusCode, 200);
  const sub = await worker.default.fetch(
    proxyRequest({ method: 'GET', url: 'https://other.njust.edu.cn/' }), legacy);
  assert.match((await sub.json()).error, /不在允许范围/);
  const both = makeEnv({ ALLOWED_TARGETS: 'https://ids.njust.edu.cn', ALLOWED_HOSTS: 'bkjw.njust.edu.cn' });
  const res = await worker.default.fetch(
    proxyRequest({ method: 'GET', url: 'https://bkjw.njust.edu.cn/' }), both);
  assert.match((await res.json()).error, /不在允许范围/);
});
