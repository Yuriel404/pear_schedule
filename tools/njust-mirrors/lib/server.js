'use strict';

const http = require('http');
const fs = require('fs');
const path = require('path');

const { DatasetReader } = require('./dataset');

const STATIC_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
};

const ATTACHMENT_TYPES = {
  '.pdf': 'application/pdf',
  '.doc': 'application/msword',
  '.docx':
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  '.xls': 'application/vnd.ms-excel',
  '.xlsx':
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  '.ppt': 'application/vnd.ms-powerpoint',
  '.pptx':
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  '.zip': 'application/zip',
  '.rar': 'application/vnd.rar',
  '.7z': 'application/x-7z-compressed',
  '.txt': 'text/plain; charset=utf-8',
  '.csv': 'text/csv; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
};

const OK_SORTS = new Set(['date_desc', 'date_asc', 'title_asc']);

// 控制台只加载自身脚本/样式/接口；正文图片允许 http/https，且禁止 iframe、
// 表单、object 等可执行或可嵌入外站内容的载体，作为 HTML 清洗之外的第二道防线。
const CONSOLE_CSP = [
  "default-src 'self'",
  "script-src 'self'",
  "style-src 'self'",
  "img-src 'self' data: http: https:",
  "connect-src 'self'",
  "object-src 'none'",
  "base-uri 'none'",
  "form-action 'none'",
  "frame-ancestors 'none'",
].join('; ');

function sendJson(res, code, value) {
  const text = JSON.stringify(value);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': '*',
    'Referrer-Policy': 'no-referrer',
    'X-Content-Type-Options': 'nosniff',
    'Content-Length': Buffer.byteLength(text),
  });
  res.end(text);
}

function safeDecode(value) {
  try {
    return decodeURIComponent(value);
  } catch (_) {
    return value;
  }
}

/**
 * 只读 HTTP 服务：
 *   - 静态控制台页面（web/）
 *   - /api/sources 系列只读查询接口
 *   - /api/sources/:id/files/:name 已下载附件的本地副本
 *   - /healthz 存活检查
 *
 * 没有登录、没有写接口；默认只绑 127.0.0.1。数据损坏或不一致时返回 500，
 * 不再把坏文件当成空数据。
 */
function createMirrorServer({ dataDir, webDir, sources, logger = null }) {
  const dataset = new DatasetReader({ dataDir, sources });

  function sendStatic(res, relativePath) {
    const file = path.join(webDir, relativePath);
    let body;
    try {
      body = fs.readFileSync(file);
    } catch (_) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Not Found');
      return;
    }
    const type =
      STATIC_TYPES[path.extname(file).toLowerCase()] || 'application/octet-stream';
    res.writeHead(200, {
      'Content-Type': type,
      'Cache-Control': 'no-cache',
      'Content-Security-Policy': CONSOLE_CSP,
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
      'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
      'X-Content-Type-Options': 'nosniff',
      'Content-Length': body.length,
    });
    res.end(body);
  }

  function sendAttachment(res, sourceId, fileName) {
    if (!sources.has(sourceId) || !/^[A-Za-z0-9._-]+$/.test(fileName) || fileName.includes('..')) {
      sendJson(res, 404, { error: '没有这个文件' });
      return;
    }
    const baseDir = path.resolve(dataDir, sourceId, 'files');
    const filePath = path.resolve(baseDir, fileName);
    if (!filePath.startsWith(`${baseDir}${path.sep}`)) {
      sendJson(res, 404, { error: '没有这个文件' });
      return;
    }
    // 附件只允许服务器自己下载的普通文件；不通过符号链接跟随到 files 目录之外。
    let stat;
    try {
      stat = fs.lstatSync(filePath);
    } catch (_) {
      sendJson(res, 404, { error: '没有这个文件' });
      return;
    }
    if (!stat.isFile()) {
      sendJson(res, 404, { error: '没有这个文件' });
      return;
    }
    let body;
    try {
      body = fs.readFileSync(filePath);
    } catch (_) {
      sendJson(res, 404, { error: '没有这个文件' });
      return;
    }
    const ext = path.extname(fileName).toLowerCase();
    res.writeHead(200, {
      'Content-Type': ATTACHMENT_TYPES[ext] || 'application/octet-stream',
      'Content-Disposition': `inline; filename="${fileName}"`,
      'Cache-Control': 'public, max-age=3600',
      'Access-Control-Allow-Origin': '*',
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
      'Content-Length': body.length,
    });
    res.end(body);
  }

  function handleRequest(req, res) {
    const started = Date.now();
    const method = req.method || 'GET';

    let url;
    try {
      url = new URL(req.url || '/', 'http://localhost');
    } catch (_) {
      sendJson(res, 400, { error: '请求地址不合法' });
      return;
    }
    const pathname = url.pathname;

    if (logger && typeof logger.info === 'function') {
      res.on('finish', () => {
        if (
          pathname === '/healthz' ||
          pathname === '/' ||
          pathname.startsWith('/assets/') ||
          pathname.startsWith('/favicon')
        ) {
          return;
        }
        logger.info(`${method} ${pathname} ${res.statusCode} ${Date.now() - started}ms`);
      });
    }

    if (method !== 'GET') {
      res.writeHead(405, {
        'Content-Type': 'application/json; charset=utf-8',
        Allow: 'GET',
      });
      res.end(JSON.stringify({ error: '只读控制台，只支持 GET' }));
      return;
    }

    if (pathname === '/healthz') {
      sendJson(res, 200, {
        ok: true,
        service: 'njust-mirrors',
        now: new Date().toISOString(),
        sources: dataset.listSources().map((source) => ({
          id: source.id,
          item_count: source.item_count,
          generated_at: source.generated_at,
          last_status: source.last_run ? source.last_run.status : null,
          last_run: source.last_run || null,
        })),
      });
      return;
    }

    if (pathname === '/api/sources') {
      sendJson(res, 200, { sources: dataset.listSources() });
      return;
    }

    let match = pathname.match(
      /^\/api\/sources\/([^/]+)\/files\/([A-Za-z0-9._-]+)$/,
    );
    if (match) {
      sendAttachment(res, safeDecode(match[1]), match[2]);
      return;
    }

    match = pathname.match(/^\/api\/sources\/([^/]+)\/items\/(.+)$/);
    if (match) {
      const sourceId = safeDecode(match[1]);
      const itemId = safeDecode(match[2]);
      const item = dataset.getItem(sourceId, itemId);
      if (!item) {
        sendJson(res, 404, { error: '没有这条数据' });
        return;
      }
      sendJson(res, 200, { source: sourceId, item });
      return;
    }

    match = pathname.match(/^\/api\/sources\/([^/]+)\/items$/);
    if (match) {
      const sourceId = safeDecode(match[1]);
      const info = dataset.getSourceInfo(sourceId);
      if (!info) {
        sendJson(res, 404, { error: '未知数据源' });
        return;
      }
      const q = (url.searchParams.get('q') || '').slice(0, 200);
      const group = (url.searchParams.get('group') || '').slice(0, 80);
      const sortRaw = url.searchParams.get('sort') || 'date_desc';
      const result = dataset.queryItems(sourceId, {
        q,
        group,
        sort: OK_SORTS.has(sortRaw) ? sortRaw : 'date_desc',
        limit: url.searchParams.get('limit'),
        offset: url.searchParams.get('offset'),
      });
      sendJson(res, 200, result);
      return;
    }

    match = pathname.match(/^\/api\/sources\/([^/]+)$/);
    if (match) {
      const sourceId = safeDecode(match[1]);
      const info = dataset.getSourceInfo(sourceId);
      if (!info) {
        sendJson(res, 404, { error: '未知数据源' });
        return;
      }
      sendJson(res, 200, info);
      return;
    }

    if (pathname.startsWith('/api/')) {
      sendJson(res, 404, { error: '接口不存在' });
      return;
    }

    if (pathname === '/' || pathname === '/index.html') {
      sendStatic(res, 'index.html');
      return;
    }
    if (pathname === '/favicon.svg') {
      sendStatic(res, path.join('assets', 'favicon.svg'));
      return;
    }
    if (pathname === '/favicon.ico') {
      res.writeHead(204);
      res.end();
      return;
    }
    if (/^\/assets\/[A-Za-z0-9._-]+$/.test(pathname)) {
      sendStatic(res, pathname.slice(1));
      return;
    }
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
  }

  const server = http.createServer((req, res) => {
    try {
      handleRequest(req, res);
    } catch (error) {
      const message = (error && error.message) || String(error);
      if (logger && typeof logger.error === 'function') {
        logger.error(`请求处理失败：${message}`);
      }
      if (!res.headersSent) {
        sendJson(res, 500, { error: `数据读取失败：${message}` });
      } else {
        try {
          res.end();
        } catch (_) {
          // 连接已断开时忽略。
        }
      }
    }
  });

  return server;
}

module.exports = { createMirrorServer };
