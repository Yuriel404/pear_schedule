'use strict';

const fs = require('fs');
const path = require('path');

const { SDENV_UA } = require('./constants');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

let sdenvModule = null;

/**
 * sdenv 的 document.all 依赖一个 C++ 插件；没有 MSVC 时编译不出来。
 * 缺 .node 时补一个纯 JS 垫片，行为只需要“取属性不抛异常、length 存在”。
 */
function ensureDocumentAllShim() {
  const pkgDir = path.dirname(require.resolve('sdenv/package.json'));
  const dir = path.join(pkgDir, 'build', 'Release');
  const binary = path.join(dir, 'documentAll.node');
  const shim = path.join(dir, 'documentAll.js');
  if (fs.existsSync(binary) || fs.existsSync(shim)) return;
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(
    shim,
    `function getDocumentAll(options) {
  const length = (options && options.length) || 0;
  const collection = {
    length,
    item() { return null; },
    namedItem() { return null; },
  };
  return new Proxy(collection, {
    get(target, prop) {
      if (prop === Symbol.toPrimitive) return () => '';
      if (prop === 'toString') return '[object HTMLAllCollection]';
      if (prop in target) return target[prop];
      return undefined;
    },
    has(target, prop) { return prop in target; },
  });
}
module.exports = { getDocumentAll };
`,
    'utf8',
  );
}

function loadSdenv() {
  if (sdenvModule) return sdenvModule;
  ensureDocumentAllShim();
  sdenvModule = require('sdenv');
  // jsdom 未实现 canvas 会刷日志；它不影响 Cookie，直接静音。
  try {
    if (sdenvModule.logger) sdenvModule.logger.level = 'OFF';
  } catch (_) {
    // 静音失败不影响功能。
  }
  return sdenvModule;
}

function findSetCookie(headers, name) {
  const raw = headers && headers['set-cookie'];
  const list = Array.isArray(raw) ? raw : raw ? [raw] : [];
  for (const item of list) {
    const pair = String(item).split(';')[0].trim();
    if (pair.startsWith(`${name}=`)) return pair;
  }
  return null;
}

/**
 * 瑞数动态防护的会话：服务端 Cookie + sdenv 算出的 Token。
 *
 * 调用方负责传入一个已经配置好限速、UA 的 PoliteFetcher；本类只负责：
 *   1. 请求挑战页，读服务端下发的 Cookie；
 *   2. 取回外链 VM 主体、内联、用 sdenv 的 jsdom 补环境执行；
 *   3. 从 cookieJar 轮询 Token；
 *   4. 后续请求带双 Cookie；到期主动续期，遇到 202/412 或内容标记缺失时
 *      续期并重试一次。
 *
 * 如果站点没有被防护（挑战请求直接返回真实页面），自动进入直通模式。
 */
class SdenvSession {
  constructor({
    fetcher,
    baseUrl,
    bootstrapPath = '/',
    tokenTtlMs = 45000,
    serverCookieName = 'FSSBBIl1UgzbN7NS',
    tokenName = 'FSSBBIl1UgzbN7NT',
    challengeStatuses = [202, 412],
    looksLikeRealPage,
    pollAttempts = 30,
    pollIntervalMs = 300,
    headers = {},
    logger = null,
  }) {
    if (!fetcher || typeof fetcher.get !== 'function') {
      throw new Error('SdenvSession 需要传入 PoliteFetcher');
    }
    if (!baseUrl) throw new Error('SdenvSession 需要 baseUrl');
    if (typeof looksLikeRealPage !== 'function') {
      throw new Error('SdenvSession 需要 looksLikeRealPage(text) 判断真实页面');
    }
    this.fetcher = fetcher;
    this.baseUrl = String(baseUrl).replace(/\/+$/, '');
    this.bootstrapPath = bootstrapPath;
    this.tokenTtlMs = tokenTtlMs;
    this.serverCookieName = serverCookieName;
    this.tokenName = tokenName;
    this.challengeStatuses = challengeStatuses;
    this.looksLikeRealPage = looksLikeRealPage;
    this.pollAttempts = pollAttempts;
    this.pollIntervalMs = pollIntervalMs;
    this.headers = headers;
    this.logger = logger;

    this.serverCookie = '';
    this.token = '';
    this.at = 0;
    this.unprotected = false;
  }

  cookieHeader() {
    return [this.serverCookie, this.token].filter(Boolean).join('; ');
  }

  /** 取一次挑战页、跑一遍 VM，拿到新的 Token。 */
  async refresh() {
    const started = Date.now();
    const pageUrl = new URL(this.bootstrapPath, `${this.baseUrl}/`).toString();
    const first = await this.fetcher.get(pageUrl, {
      headers: this.headers,
      referer: `${this.baseUrl}/`,
    });

    if (first.status === 200 && this.looksLikeRealPage(first.text)) {
      this.unprotected = true;
      this.serverCookie = '';
      this.token = '';
      this.at = Date.now();
      return;
    }
    if (!this.challengeStatuses.includes(first.status)) {
      throw new Error(`挑战页状态异常：HTTP ${first.status}`);
    }

    const serverPair = findSetCookie(first.headers, this.serverCookieName);
    if (!serverPair) throw new Error('挑战页没有下发服务端 Cookie，防护可能改版');

    const scriptSrc =
      (first.text.match(/<script[^>]*src=["']([^"']*\.js)["'][^>]*>/i) || [])[1];
    if (!scriptSrc) throw new Error('挑战页里没有 VM 主体地址');
    const vmUrl = new URL(scriptSrc, pageUrl).toString();
    const vm = await this.fetcher.get(vmUrl, {
      headers: this.headers,
      cookie: serverPair,
      referer: pageUrl,
    });
    if (vm.status !== 200 || vm.text.length < 1000) {
      throw new Error(`VM 主体取不到：HTTP ${vm.status}，${vm.text.length} 字符`);
    }

    const html = first.text.replace(
      /<script[^>]*src=["'][^"']*\.js["'][^>]*>\s*<\/script>/i,
      () => `<script type="text/javascript" charset="utf-8">${vm.text}</script>`,
    );
    if (html === first.text) throw new Error('VM 主体内联失败');

    const sdenv = loadSdenv();
    const dom = sdenv.jsdomFromText(html, {
      url: pageUrl,
      referrer: `${this.baseUrl}/`,
      contentType: 'text/html',
      runScripts: 'dangerously',
    });

    let token = '';
    for (let i = 0; i < this.pollAttempts; i += 1) {
      await sleep(this.pollIntervalMs);
      let jar = '';
      try {
        jar = dom.cookieJar.getCookieStringSync(pageUrl);
      } catch (_) {
        continue;
      }
      const match = jar.match(new RegExp(`${this.tokenName}=[^;]+`));
      if (match) {
        token = match[0];
        break;
      }
    }
    try {
      dom.window.close();
    } catch (_) {
      // 关闭失败不影响结果。
    }
    if (!token) throw new Error('VM 没有生成 Cookie');

    this.unprotected = false;
    this.serverCookie = serverPair;
    this.token = token;
    this.at = Date.now();
    if (this.logger && typeof this.logger.info === 'function') {
      this.logger.info(
        `sdenv 续期完成：T 长度 ${token.split('=')[1].length}，` +
          `用时 ${((Date.now() - started) / 1000).toFixed(1)}s`,
      );
    }
  }

  /**
   * 取一个页面 HTML。
   * @param {string} url
   * @param {object} options
   * @param {string} options.marker 真实页面里的内容标记；挑战页不会包含它
   * @param {boolean} [options.cache] 是否允许读取磁盘缓存（详情页可开，列表页关闭）
   * @param {number} [options.ttlMs]
   * @param {Record<string,string>} [options.headers]
   * @param {string} [options.referer]
   */
  async get(url, { marker, cache = false, ttlMs, headers = {}, referer } = {}) {
    if (!marker) throw new Error('SdenvSession.get 需要 marker（真实页面内容标记）');
    const requestHeaders = { ...this.headers, ...headers };
    const ref = referer || `${this.baseUrl}/`;
    const baseHost = new URL(this.baseUrl).hostname;
    const isRedirect = (status) => [301, 302, 303, 307, 308].includes(status);
    const usable = (res) => res.status === 200 && res.text.includes(marker);

    // 缓存命中且内容标记有效时直接返回，不触发 Token 续期。
    if (cache && typeof this.fetcher.getCached === 'function') {
      const cached = this.fetcher.getCached(url, ttlMs);
      if (cached && cached.text.includes(marker)) return cached.text;
    }
    const remember = (res) => {
      if (cache && typeof this.fetcher.putCache === 'function') {
        this.fetcher.putCache(url, res.buffer);
      }
    };

    const fetchOnce = async (targetUrl) => {
      if (this.unprotected) {
        return this.fetcher.get(targetUrl, {
          headers: requestHeaders,
          referer: ref,
          cache: false,
        });
      }
      if (!this.at || Date.now() - this.at > this.tokenTtlMs) {
        await this.refresh();
      }
      let res = await this.fetcher.get(targetUrl, {
        headers: requestHeaders,
        cookie: this.cookieHeader(),
        referer: ref,
        cache: false,
      });
      // 跳转不算“内容不对”，不要为它续期；缺失内容标记或 202/412 才续期重试一次。
      if (!usable(res) && !isRedirect(res.status)) {
        await this.refresh();
        res = await this.fetcher.get(targetUrl, {
          headers: requestHeaders,
          cookie: this.cookieHeader(),
          referer: ref,
          cache: false,
        });
      }
      return res;
    };

    let current = url;
    let hops = 0;
    let res;
    while (true) {
      res = await fetchOnce(current);
      if (isRedirect(res.status) && res.headers && res.headers.location) {
        hops += 1;
        if (hops > 5) throw new Error(`重定向次数过多：${url}`);
        let next;
        try {
          next = new URL(res.headers.location, current);
        } catch (_) {
          throw new Error(`重定向地址不合法：${url}`);
        }
        if (!['http:', 'https:'].includes(next.protocol)) {
          throw new Error(`不支持的重定向协议：${url}`);
        }
        // 校内站点会返回 http 的 Location；原请求是 https 时直接升级回 https。
        if (next.protocol === 'http:' && current.startsWith('https://')) {
          next.protocol = 'https:';
        }
        if (next.hostname !== baseHost) {
          throw new Error(`拒绝跨域名重定向：${url} -> ${next.toString()}`);
        }
        current = next.toString();
        continue;
      }
      break;
    }
    if (res.status !== 200) throw new Error(`请求失败：HTTP ${res.status}（${current}）`);
    if (!res.text.includes(marker)) {
      throw new Error(`页面缺少内容标记「${marker}」：${current}`);
    }
    remember(res);
    return res.text;
  }
}

module.exports = { SdenvSession, loadSdenv, ensureDocumentAllShim, SDENV_UA };
