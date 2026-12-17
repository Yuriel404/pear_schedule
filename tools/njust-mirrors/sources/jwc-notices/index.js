'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const { PoliteFetcher } = require('../../lib/fetcher');
const { SdenvSession } = require('../../lib/sdenv-session');
const { readJson, isoShanghai } = require('../../lib/publish');
const { parseList, parseDetail } = require('./parse');
const {
  normalizeArchiveItem,
  mergeListPage,
  applyRetention,
  categoryCounts,
  compareDesc,
  retryReady,
} = require('./archive');

const BASE_URL = 'https://jwc.njust.edu.cn';
const COLUMN_ORDER = ['teacher', 'student', 'news', 'events'];

/** 首页「通知公告」区域的四个公开栏目。 */
const COLUMNS = {
  teacher: { id: '1216', name: '教师通知', path: '/1216/list.htm' },
  student: { id: '1217', name: '学生通知', path: '/1217/list.htm' },
  news: { id: '1218', name: '新闻', path: '/1218/list.htm' },
  events: { id: '1219', name: '学院动态', path: '/1219/list.htm' },
};
const COLUMN_NAMES = Object.fromEntries(
  COLUMN_ORDER.map((key) => [key, COLUMNS[key].name]),
);

const ATTACHMENT_DEFAULTS = {
  mode: 'link',
  maxFilesPerItem: 10,
  maxFileBytes: 20 * 1024 * 1024,
  maxTotalBytes: 512 * 1024 * 1024,
  allowedExtensions: [
    '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
    '.zip', '.rar', '.7z', '.txt', '.csv',
  ],
};

function normalizeColumns(raw) {
  const list = Array.isArray(raw)
    ? raw
    : String(raw || '')
        .split(',')
        .map((item) => item.trim())
        .filter(Boolean);
  const keys = [];
  for (const item of list) {
    if (COLUMNS[item]) {
      keys.push(item);
    } else {
      const hit = Object.keys(COLUMNS).find((key) => COLUMNS[key].id === item);
      if (!hit) {
        throw new Error(`未知栏目：${item}（可用：${Object.keys(COLUMNS).join(', ')}）`);
      }
      keys.push(hit);
    }
  }
  if (keys.length === 0) throw new Error('至少指定一个栏目');
  return [...new Set(keys)];
}

function normalizeMode(raw) {
  const mode = String(raw == null || raw === '' ? 'auto' : raw).toLowerCase();
  if (!['auto', 'full', 'incremental'].includes(mode)) {
    throw new Error('mode 只能是 auto / full / incremental');
  }
  return mode;
}

function normalizePositiveInt(value, name, fallback) {
  const n = Number(value == null ? fallback : value);
  if (!Number.isInteger(n) || n < 1) throw new Error(`${name} 需要正整数`);
  return n;
}

function normalizeRetention(raw) {
  const src = raw && typeof raw === 'object' ? raw : {};
  return {
    maxTotalItems: normalizePositiveInt(src.maxTotalItems, 'retention.maxTotalItems', 2000),
    maxItemsPerCategory: normalizePositiveInt(
      src.maxItemsPerCategory,
      'retention.maxItemsPerCategory',
      1000,
    ),
  };
}

function normalizeAttachments(raw) {
  const src = raw && typeof raw === 'object' ? raw : {};
  const mode = String(src.mode == null ? ATTACHMENT_DEFAULTS.mode : src.mode).toLowerCase();
  if (!['link', 'download'].includes(mode)) {
    throw new Error('attachments.mode 只能是 link / download');
  }
  let allowed = ATTACHMENT_DEFAULTS.allowedExtensions;
  if (Array.isArray(src.allowedExtensions)) {
    allowed = src.allowedExtensions.map((ext) => String(ext).trim().toLowerCase());
    if (allowed.some((ext) => !/^\.[a-z0-9]+$/.test(ext))) {
      throw new Error('attachments.allowedExtensions 需要形如 .pdf 的扩展名');
    }
  }
  return {
    mode,
    maxFilesPerItem: normalizePositiveInt(
      src.maxFilesPerItem,
      'attachments.maxFilesPerItem',
      ATTACHMENT_DEFAULTS.maxFilesPerItem,
    ),
    maxFileBytes: normalizePositiveInt(
      src.maxFileBytes,
      'attachments.maxFileBytes',
      ATTACHMENT_DEFAULTS.maxFileBytes,
    ),
    maxTotalBytes: normalizePositiveInt(
      src.maxTotalBytes,
      'attachments.maxTotalBytes',
      ATTACHMENT_DEFAULTS.maxTotalBytes,
    ),
    allowedExtensions: [...new Set(allowed)],
  };
}

function parseUrl(value) {
  try {
    return new URL(String(value));
  } catch (_) {
    return null;
  }
}

function isRedirectUrl(value) {
  const u = parseUrl(value);
  return Boolean(u && u.hostname === 'jwc.njust.edu.cn' && u.pathname === '/_redirect');
}

function isJwcArticleUrl(value) {
  const u = parseUrl(value);
  return Boolean(
    u && u.hostname === 'jwc.njust.edu.cn' && /\/c\d+a\d+\/page\.htm$/i.test(u.pathname),
  );
}

function isTrustedHost(hostname) {
  return hostname === 'njust.edu.cn' || hostname.endsWith('.njust.edu.cn');
}

function categoryHasMembers(archive, key) {
  for (const item of archive.values()) {
    if (Array.isArray(item.categories) && item.categories.includes(key)) return true;
  }
  return false;
}

/** 跟随一次 302 拿到外站原文地址；被挑战页拦住时先续期再试一次。 */
async function resolveRedirectUrl(fetcher, session, url, logger) {
  for (let attempt = 0; attempt < 2; attempt += 1) {
    let res;
    try {
      res = await fetcher.get(url, {
        cookie: session.cookieHeader(),
        referer: `${BASE_URL}/`,
      });
    } catch (error) {
      logger.warn(`解析跳转失败：${url} -> ${error.message}`);
      return null;
    }
    if ([301, 302, 303, 307, 308].includes(res.status) && res.headers.location) {
      let target;
      try {
        target = new URL(res.headers.location, url);
      } catch (_) {
        return null;
      }
      if (!['http:', 'https:'].includes(target.protocol) || !isTrustedHost(target.hostname)) {
        logger.warn(`跳转目标不在校内域名，忽略：${target.toString()}`);
        return null;
      }
      return target.toString();
    }
    if (res.status === 202 || res.status === 412) {
      try {
        await session.refresh();
      } catch (error) {
        logger.warn(`续期失败：${error.message}`);
        return null;
      }
      continue;
    }
    return null;
  }
  return null;
}

function loadArchive(sourceDir) {
  const archive = new Map();
  const file = path.join(sourceDir, 'items.json');
  const data = readJson(file);
  if (!data || !Array.isArray(data.items)) return archive;
  for (const raw of data.items) {
    if (!raw || (!raw.id && !raw.url)) continue;
    const item = normalizeArchiveItem(raw, COLUMN_NAMES);
    item.id = String(item.id || item.url);
    if (item.id) archive.set(item.id, item);
  }
  return archive;
}

async function crawlCategory({
  key,
  catMode,
  archive,
  session,
  logger,
  nowIso,
  maxPagesPerRun,
}) {
  const col = COLUMNS[key];
  const colUrl = `${BASE_URL}${col.path}`;
  let pageNo = 1;
  let paging = null;
  let pagesFetched = 0;
  let rowsSeen = 0;
  let newItems = 0;
  let newMemberships = 0;

  while (true) {
    if (pageNo > maxPagesPerRun) {
      throw new Error(`[${col.name}] 超过单次最大翻页数 ${maxPagesPerRun}，拒绝不完整抓取`);
    }
    const pageUrl =
      pageNo === 1 ? colUrl : `${BASE_URL}/${col.id}/list${pageNo}.htm`;
    const html = await session.get(pageUrl, { marker: 'newslist', cache: false });
    const parsed = parseList(html, {
      baseUrl: BASE_URL,
      colKey: key,
      columnId: col.id,
    });
    pagesFetched += 1;

    if (parsed.items.length === 0) {
      if (pageNo === 1 && parsed.paging && parsed.paging.total === 0) {
        paging = parsed.paging;
        break;
      }
      throw new Error(`[${col.name}] 第 ${pageNo} 页没有解析到条目，可能改版或被拦截`);
    }

    paging = parsed.paging || {};
    if (!Number.isInteger(paging.total_pages) || paging.total_pages < 1) {
      throw new Error(`[${col.name}] 无法确定总页数，终止以避免不完整抓取`);
    }

    rowsSeen += parsed.items.length;
    const mergedPage = mergeListPage(archive, parsed.items, key, col.name, nowIso);
    newItems += mergedPage.new_items;
    newMemberships += mergedPage.new_memberships;
    logger.info(
      `[${col.name}] 第 ${pageNo}/${paging.total_pages} 页：${parsed.items.length} 条，` +
        `新增 ${mergedPage.new_memberships} 个栏目归属`,
    );

    if (pageNo >= paging.total_pages) break;
    if (catMode === 'incremental' && mergedPage.new_memberships === 0) {
      logger.info(`[${col.name}] 第 ${pageNo} 页没有新增，按增量模式停止翻页`);
      break;
    }
    pageNo += 1;
  }

  return {
    paging: paging || {},
    pages_fetched: pagesFetched,
    rows_seen: rowsSeen,
    new_items: newItems,
    new_memberships: newMemberships,
    crawl_mode: catMode,
  };
}

function existingBytes(dir) {
  let total = 0;
  try {
    for (const name of fs.readdirSync(dir)) {
      try {
        const stat = fs.statSync(path.join(dir, name));
        if (stat.isFile()) total += stat.size;
      } catch (_) {
        // 单个文件统计失败忽略。
      }
    }
  } catch (_) {
    // 目录不存在视为 0。
  }
  return total;
}

function cleanupOrphanFiles(archive, filesDir, logger) {
  const referenced = new Set();
  for (const item of archive.values()) {
    for (const att of item.attachments || []) {
      if (att && typeof att.file === 'string' && att.file && !att.file.includes('/')) {
        referenced.add(att.file);
      }
    }
  }
  let removed = 0;
  let removedBytes = 0;
  let names = [];
  try {
    names = fs.readdirSync(filesDir);
  } catch (_) {
    return { removed, removed_bytes: removedBytes };
  }
  for (const name of names) {
    if (referenced.has(name)) continue;
    try {
      const file = path.join(filesDir, name);
      const stat = fs.statSync(file);
      if (!stat.isFile()) continue;
      fs.unlinkSync(file);
      removed += 1;
      removedBytes += stat.size;
    } catch (_) {
      // 清理失败不影响抓取。
    }
  }
  if (removed > 0) logger.info(`清理未被归档引用的附件文件 ${removed} 个`);
  return { removed, removed_bytes: removedBytes };
}

function cleanupExpiredCache(cacheDir, ttlMs) {
  if (!cacheDir || !(ttlMs > 0)) return;
  let names = [];
  try {
    names = fs.readdirSync(cacheDir);
  } catch (_) {
    return;
  }
  const deadline = Date.now() - ttlMs;
  for (const name of names) {
    const file = path.join(cacheDir, name);
    try {
      const stat = fs.statSync(file);
      if (stat.isFile() && stat.mtimeMs < deadline) fs.unlinkSync(file);
    } catch (_) {
      // 忽略单个过期缓存清理失败。
    }
  }
}

/**
 * 按策略处理附件：
 * - mode=link：只保留元数据与原站链接（默认）；
 * - mode=download：在每篇数量、单文件大小、归档总量限制内下载，按 URL 哈希命名。
 */
async function downloadAttachments(item, { fetcher, config, state, logger }) {
  if (!Array.isArray(item.attachments) || item.attachments.length === 0) return;
  let doneForItem = 0;
  for (const att of item.attachments) {
    if (!att || !att.url) continue;
    if (att.file) continue;
    if (doneForItem >= config.maxFilesPerItem) {
      att.download_status = 'skipped';
      att.download_error = '超过每篇附件数量上限';
      state.skipped += 1;
      continue;
    }
    const target = parseUrl(att.url);
    if (!target || !['http:', 'https:'].includes(target.protocol)) {
      att.download_status = 'skipped';
      att.download_error = '附件地址不合法';
      state.skipped += 1;
      continue;
    }
    const ext = path.extname(target.pathname).toLowerCase();
    if (!config.allowedExtensions.includes(ext)) {
      att.download_status = 'skipped';
      att.download_error = '扩展名不在允许列表';
      state.skipped += 1;
      continue;
    }
    const fileName = `${crypto.createHash('sha1').update(att.url).digest('hex')}${ext}`;
    const dest = path.join(state.filesDir, fileName);
    try {
      const stat = fs.statSync(dest);
      if (stat.isFile()) {
        att.file = fileName;
        att.bytes = stat.size;
        att.download_status = 'ok';
        delete att.download_error;
        doneForItem += 1;
        continue;
      }
    } catch (_) {
      // 文件不存在，继续下载。
    }
    const remaining = config.maxTotalBytes - state.totalBytes;
    if (remaining <= 0) {
      att.download_status = 'skipped';
      att.download_error = '归档附件总量达到上限';
      state.skipped += 1;
      continue;
    }
    const limit = Math.min(config.maxFileBytes, remaining);
    try {
      const res = await fetcher.get(att.url, {
        binary: true,
        timeoutMs: 30000,
        maxBytes: limit,
      });
      if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
      const contentType = String(res.headers['content-type'] || '').toLowerCase();
      if (contentType.startsWith('text/html')) {
        throw new Error('返回的是 HTML 而不是附件（可能被拦截或链接失效）');
      }
      fs.mkdirSync(state.filesDir, { recursive: true });
      const tmp = `${dest}.${process.pid}.${Math.random().toString(36).slice(2)}.tmp`;
      fs.writeFileSync(tmp, res.buffer);
      fs.renameSync(tmp, dest);
      att.file = fileName;
      att.bytes = res.buffer.length;
      att.sha256 = crypto.createHash('sha256').update(res.buffer).digest('hex');
      att.download_status = 'ok';
      delete att.download_error;
      state.totalBytes += res.buffer.length;
      state.downloaded += 1;
      doneForItem += 1;
    } catch (error) {
      att.download_status = 'failed';
      att.download_error = String((error && error.message) || error).slice(0, 200);
      state.failed += 1;
      logger.warn(`附件下载失败：${att.url} -> ${att.download_error}`);
    }
  }
}

module.exports = {
  id: 'jwc-notices',
  name: '教务通知公告',
  description: '南京理工大学本科教务公开通知公告：教师通知、学生通知、新闻与学院动态',
  homepage: `${BASE_URL}/`,
  defaults: {
    columns: ['teacher', 'student', 'news', 'events'],
    mode: 'auto',
    delayMs: 600,
    tokenTtlMs: 45000,
    detailCacheTtlMinutes: 720,
    maxPagesPerRun: 200,
    maxDetailAttempts: 5,
    retention: { maxTotalItems: 2000, maxItemsPerCategory: 1000 },
    attachments: {
      mode: 'link',
      maxFilesPerItem: ATTACHMENT_DEFAULTS.maxFilesPerItem,
      maxFileBytes: ATTACHMENT_DEFAULTS.maxFileBytes,
      maxTotalBytes: ATTACHMENT_DEFAULTS.maxTotalBytes,
      allowedExtensions: ATTACHMENT_DEFAULTS.allowedExtensions,
    },
  },

  async crawl(ctx) {
    const { config, logger, sourceDir } = ctx;
    const colKeys = normalizeColumns(config.columns);
    const mode = normalizeMode(config.mode);
    const delayMs = Number(config.delayMs);
    if (!Number.isFinite(delayMs) || delayMs < 0) throw new Error('delayMs 需要非负数');
    const tokenTtlMs = normalizePositiveInt(config.tokenTtlMs, 'tokenTtlMs', 45000);
    const maxPagesPerRun = normalizePositiveInt(config.maxPagesPerRun, 'maxPagesPerRun', 200);
    const maxDetailAttempts = normalizePositiveInt(
      config.maxDetailAttempts,
      'maxDetailAttempts',
      5,
    );
    const retention = normalizeRetention(config.retention);
    const attachmentConfig = normalizeAttachments(config.attachments);
    const cacheTtlMinutes = Number(config.detailCacheTtlMinutes ?? 720);
    const detailCacheTtlMs =
      Number.isFinite(cacheTtlMinutes) && cacheTtlMinutes > 0
        ? cacheTtlMinutes * 60000
        : 0;

    fs.mkdirSync(sourceDir, { recursive: true });
    const cacheDir = path.join(sourceDir, 'cache');
    cleanupExpiredCache(cacheDir, detailCacheTtlMs);
    const archive = loadArchive(sourceDir);
    const initialCount = archive.size;
    const now = new Date();
    const nowIso = isoShanghai(now);

    const fetcher = new PoliteFetcher({
      delayMs,
      cacheDir,
      cacheTtlMs: detailCacheTtlMs,
      logger,
    });
    const session = new SdenvSession({
      fetcher,
      baseUrl: BASE_URL,
      bootstrapPath: '/1216/list.htm',
      tokenTtlMs,
      looksLikeRealPage: (text) => text.includes('newslist'),
      logger,
    });

    await session.refresh();
    logger.info(
      `归档现有 ${archive.size} 条，模式 ${mode}；开始抓取：` +
        colKeys.map((key) => COLUMNS[key].name).join('、'),
    );

    const groupsInfo = {};
    const categoryStats = {};
    let pagesFetched = 0;
    let rowsSeen = 0;
    let newItems = 0;
    let newMemberships = 0;

    for (const key of colKeys) {
      const catMode =
        mode === 'auto'
          ? categoryHasMembers(archive, key)
            ? 'incremental'
            : 'full'
          : mode;
      const result = await crawlCategory({
        key,
        catMode,
        archive,
        session,
        logger,
        nowIso,
        maxPagesPerRun,
      });
      groupsInfo[key] = result.paging;
      categoryStats[key] = {
        crawl_mode: catMode,
        pages_fetched: result.pages_fetched,
        rows_seen: result.rows_seen,
        new_items: result.new_items,
        new_memberships: result.new_memberships,
      };
      pagesFetched += result.pages_fetched;
      rowsSeen += result.rows_seen;
      newItems += result.new_items;
      newMemberships += result.new_memberships;
    }

    const retentionStats = applyRetention(archive, retention, COLUMN_NAMES);
    if (retentionStats.pruned_items || retentionStats.pruned_memberships) {
      logger.info(
        `归档上限裁剪：删除 ${retentionStats.pruned_items} 条、移除 ${retentionStats.pruned_memberships} 个栏目归属`,
      );
    }

    const filesDir = path.join(sourceDir, 'files');
    const orphanStats = cleanupOrphanFiles(archive, filesDir, logger);

    let redirectsResolved = 0;
    let redirectsFailed = 0;
    const redirectItems = [...archive.values()]
      .filter((item) => isRedirectUrl(item.url))
      .sort(compareDesc);
    for (const item of redirectItems) {
      const original = item.url;
      const finalUrl = await resolveRedirectUrl(fetcher, session, original, logger);
      if (finalUrl) {
        item.url = finalUrl;
        item.extra = {
          ...(item.extra || {}),
          redirect: false,
          redirected_from: item.extra.redirected_from || original,
        };
        redirectsResolved += 1;
        logger.info(`跳转外链已解析：${finalUrl.slice(0, 90)}`);
      } else {
        redirectsFailed += 1;
        logger.warn(`外链未能解析，保留跳转地址：${original}`);
      }
    }

    // 指向学院子站的文章只解析原文地址；需要各自瑞数会话，标记为 external。
    for (const item of archive.values()) {
      if (isJwcArticleUrl(item.url)) continue;
      if (isRedirectUrl(item.url)) continue;
      if (!item.has_detail) item.detail_status = 'external';
    }

    const nowMs = Date.now();
    const pending = [...archive.values()]
      .filter(
        (item) => isJwcArticleUrl(item.url) && retryReady(item, nowMs, maxDetailAttempts),
      )
      .sort(compareDesc);
    const attachmentState = {
      filesDir,
      totalBytes: existingBytes(filesDir),
      downloaded: 0,
      failed: 0,
      skipped: 0,
    };
    let detailsSucceeded = 0;
    let detailsFailed = 0;

    if (pending.length > 0) logger.info(`待补详情 ${pending.length} 条`);
    for (let i = 0; i < pending.length; i += 1) {
      const item = pending[i];
      item.detail_attempts = (Number(item.detail_attempts) || 0) + 1;
      try {
        const html = await session.get(item.url, {
          marker: 'Article_Title',
          cache: true,
          ttlMs: detailCacheTtlMs,
        });
        const detail = parseDetail(html, { baseUrl: BASE_URL });
        if (!item.title && detail.title) item.title = detail.title;
        if (detail.published_at) item.date = detail.published_at;
        item.summary = detail.summary || '';
        item.content_text = detail.content_text || '';
        item.content_html = detail.content_html || '';
        item.meta = detail.meta || {};
        item.attachments = Array.isArray(detail.attachments)
          ? detail.attachments.map((att) => ({ ...att }))
          : [];
        item.has_detail = true;
        item.detail_status = 'ok';
        item.detail_error = '';
        item.detail_fetched_at = isoShanghai(new Date());
        delete item.detail_next_retry_at;
        if (attachmentConfig.mode === 'download') {
          await downloadAttachments(item, {
            fetcher,
            config: attachmentConfig,
            state: attachmentState,
            logger,
          });
        }
        detailsSucceeded += 1;
        logger.info(
          `详情 ${i + 1}/${pending.length}：${String(item.title || '').slice(0, 30)}`,
        );
      } catch (error) {
        detailsFailed += 1;
        item.detail_status = 'failed';
        item.detail_error = String((error && error.message) || error).slice(0, 300);
        const attempts = Math.max(1, Number(item.detail_attempts) || 1);
        const backoffMs = Math.min(
          24 * 3600 * 1000,
          15 * 60 * 1000 * 2 ** Math.max(0, attempts - 1),
        );
        item.detail_next_retry_at = isoShanghai(new Date(Date.now() + backoffMs));
        item.has_detail = Boolean(
          item.content_text || item.content_html || (item.attachments || []).length,
        );
        logger.warn(`详情失败（${i + 1}/${pending.length}）：${item.url} -> ${item.detail_error}`);
      }
    }

    const counts = categoryCounts(archive);
    const groups = COLUMN_ORDER.map((key) => {
      const col = COLUMNS[key];
      const paging = groupsInfo[key] || {};
      return {
        key,
        id: col.id,
        name: col.name,
        url: `${BASE_URL}${col.path}`,
        total: paging.total ?? null,
        per_page: paging.per_page ?? null,
        total_pages: paging.total_pages ?? null,
        fetched: counts[key] || 0,
        new_items: categoryStats[key] ? categoryStats[key].new_items : 0,
      };
    });
    const items = [...archive.values()].sort(compareDesc);
    const pendingRemaining = [...archive.values()].filter(
      (item) => isJwcArticleUrl(item.url) && item.detail_status !== 'ok',
    ).length;

    return {
      items,
      groups,
      allowShrink: retentionStats.pruned_items > 0,
      stats: {
        mode,
        columns: colKeys,
        delay_ms: delayMs,
        initial_archive_items: initialCount,
        final_archive_items: archive.size,
        pages_fetched: pagesFetched,
        rows_seen: rowsSeen,
        new_items: newItems,
        new_memberships: newMemberships,
        retention: retentionStats,
        redirects: { resolved: redirectsResolved, failed: redirectsFailed },
        details: {
          attempted: pending.length,
          succeeded: detailsSucceeded,
          failed: detailsFailed,
          pending_remaining: pendingRemaining,
        },
        attachments: {
          mode: attachmentConfig.mode,
          downloaded: attachmentState.downloaded,
          failed: attachmentState.failed,
          skipped: attachmentState.skipped,
          total_bytes: attachmentState.totalBytes,
          orphans_removed: orphanStats.removed,
        },
        categories: categoryStats,
      },
    };
  },
};
