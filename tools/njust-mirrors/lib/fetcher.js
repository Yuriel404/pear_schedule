'use strict';

const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const { SDENV_UA } = require('./constants');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function delayConfig(value, fallback) {
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? n : fallback;
}

/**
 * 带请求间隔与可选磁盘缓存的 GET 客户端。
 *
 * 限速模型：每次请求在发送前同步占一个时间槽（`_nextAt`），无论调用方并发多少，
 * 聚合后的请求间隔都不会小于 `delayMs`。翻页与详情本可以并发，但每个请求仍需排队。
 *
 * 缓存模型：按 URL 的 SHA-1 存原始响应体；仅在 2xx 时写入；命中时返回
 * `fromCache: true`。列表页这类需要实时性的请求传 `cache: false` 即可绕过。
 */
class PoliteFetcher {
  constructor({
    userAgent = SDENV_UA,
    delayMs = 600,
    cacheDir = null,
    cacheTtlMs = 0,
    timeoutMs = 30000,
    family = 4,
    logger = null,
  } = {}) {
    this.userAgent = userAgent;
    this.delayMs = delayConfig(delayMs, 600);
    this.cacheDir = cacheDir || null;
    this.cacheTtlMs = delayConfig(cacheTtlMs, 0);
    this.timeoutMs = Number(timeoutMs) > 0 ? Number(timeoutMs) : 30000;
    this.family = family;
    this.logger = logger;
    this._nextAt = 0;
  }

  async _pace() {
    const now = Date.now();
    const wait = Math.max(0, this._nextAt - now);
    this._nextAt = Math.max(now, this._nextAt) + this.delayMs;
    if (wait > 20) await sleep(wait);
  }

  _cacheFile(url) {
    const key = crypto.createHash('sha1').update(url).digest('hex');
    return path.join(this.cacheDir, `${key}.body`);
  }

  _readCache(url, ttlMs) {
    if (!this.cacheDir || !(ttlMs > 0)) return null;
    try {
      const file = this._cacheFile(url);
      const stat = fs.statSync(file);
      if (Date.now() - stat.mtimeMs > ttlMs) return null;
      return fs.readFileSync(file);
    } catch (_) {
      return null;
    }
  }

  _writeCache(url, buffer) {
    if (!this.cacheDir) return;
    try {
      fs.mkdirSync(this.cacheDir, { recursive: true });
      const file = this._cacheFile(url);
      const tmp = `${file}.${process.pid}.${Math.random().toString(36).slice(2)}.tmp`;
      fs.writeFileSync(tmp, buffer);
      fs.renameSync(tmp, file);
    } catch (error) {
      if (this.logger && typeof this.logger.warn === 'function') {
        this.logger.warn(`写入缓存失败：${error.message}`);
      }
    }
  }

  /**
   * @param {string} url
   * @param {object} [options]
   * @param {Record<string,string>} [options.headers]
   * @param {string} [options.cookie]
   * @param {string} [options.referer]
   * @param {boolean} [options.cache]
   * @param {number} [options.ttlMs]
   * @param {boolean} [options.binary]
   * @param {number} [options.timeoutMs]
   * @returns {Promise<{status:number, headers:object, buffer:Buffer, text:string, fromCache:boolean}>}
   */
  getCached(url, ttlMs = this.cacheTtlMs) {
    const buffer = this._readCache(url, ttlMs);
    if (!buffer) return null;
    return {
      status: 200,
      headers: {},
      buffer,
      text: buffer.toString('utf8'),
      fromCache: true,
    };
  }

  putCache(url, buffer) {
    this._writeCache(url, buffer);
  }

  async get(
    url,
    {
      headers = {},
      cookie = '',
      referer = '',
      cache = false,
      ttlMs = this.cacheTtlMs,
      binary = false,
      timeoutMs = this.timeoutMs,
      maxBytes = 0,
    } = {},
  ) {
    if (cache) {
      const cached = this.getCached(url, ttlMs);
      if (cached) {
        return { ...cached, text: binary ? '' : cached.text };
      }
    }

    await this._pace();

    const requestHeaders = {
      'User-Agent': this.userAgent,
      'Accept-Language': 'zh-CN,zh;q=0.9',
      Accept: binary
        ? 'application/octet-stream,*/*;q=0.8'
        : 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      ...headers,
    };
    if (cookie) requestHeaders.Cookie = cookie;
    if (referer) requestHeaders.Referer = referer;

    const target = new URL(url);
    const proto = target.protocol === 'http:' ? http : https;

    return new Promise((resolve, reject) => {
      let settled = false;
      let received = 0;
      const fail = (error) => {
        if (settled) return;
        settled = true;
        reject(error);
      };
      const req = proto.get(
        target,
        { headers: requestHeaders, family: this.family, autoSelectFamily: false },
        (res) => {
          const status = res.statusCode || 0;
          const declared = Number(res.headers['content-length']);
          if (maxBytes > 0 && Number.isFinite(declared) && declared > maxBytes) {
            res.destroy();
            fail(new Error(`响应超过大小上限（${maxBytes} 字节）：${url}`));
            return;
          }
          const chunks = [];
          res.on('data', (chunk) => {
            if (settled) return;
            received += chunk.length;
            if (maxBytes > 0 && received > maxBytes) {
              res.destroy();
              fail(new Error(`响应超过大小上限（${maxBytes} 字节）：${url}`));
              return;
            }
            chunks.push(chunk);
          });
          res.on('error', fail);
          res.on('end', () => {
            if (settled) return;
            settled = true;
            const buffer = Buffer.concat(chunks);
            if (cache && status === 200) this._writeCache(url, buffer);
            resolve({
              status,
              headers: res.headers,
              buffer,
              text: binary ? '' : buffer.toString('utf8'),
              fromCache: false,
            });
          });
        },
      );
      req.setTimeout(timeoutMs, () => {
        req.destroy(new Error(`请求超时（${timeoutMs} ms）：${url}`));
      });
      req.on('error', fail);
    });
  }
}

module.exports = { PoliteFetcher, sleep };
