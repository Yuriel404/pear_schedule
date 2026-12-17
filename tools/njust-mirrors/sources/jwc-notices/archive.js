'use strict';

/**
 * 归档数据操作：列表条目合并、栏目归属、上限裁剪与待补详情筛选。
 * 这些函数不访问网络，便于单独测试。
 */

function categoriesOf(raw) {
  let cats = [];
  if (Array.isArray(raw.categories)) cats = raw.categories.slice();
  else if (raw.extra && Array.isArray(raw.extra.columns)) cats = raw.extra.columns.slice();
  else if (raw.group_key) cats = [raw.group_key];
  if (raw.group_key && !cats.includes(raw.group_key)) cats.unshift(raw.group_key);
  return [...new Set(cats.filter((c) => typeof c === 'string' && c))];
}

function normalizeArchiveItem(raw, colNames = {}) {
  const item = { ...raw };
  item.categories = categoriesOf(raw);
  item.extra = {
    ...(raw.extra && typeof raw.extra === 'object' ? raw.extra : {}),
    columns: item.categories.slice(),
  };
  item.meta =
    raw.meta && typeof raw.meta === 'object' && !Array.isArray(raw.meta) ? raw.meta : {};
  item.attachments = Array.isArray(raw.attachments) ? raw.attachments : [];
  item.content_text = typeof raw.content_text === 'string' ? raw.content_text : '';
  item.content_html = typeof raw.content_html === 'string' ? raw.content_html : '';
  item.summary = typeof raw.summary === 'string' ? raw.summary : '';
  item.has_detail = Boolean(raw.has_detail);
  if (!item.group_key) item.group_key = item.categories[0] || '';
  if (item.group_key && colNames[item.group_key] && !item.group) {
    item.group = colNames[item.group_key];
  }
  return item;
}

function compareDesc(a, b) {
  const da = String(a.date || '');
  const db = String(b.date || '');
  if (da !== db) return db.localeCompare(da);
  return String(b.id || '').localeCompare(String(a.id || ''));
}

function listItemToArchiveItem(listItem, colKey, colName, nowIso) {
  const extra = {
    columns: [colKey],
    column_id: listItem.column_id || null,
    published_at: null,
  };
  if (listItem.redirect) extra.redirect = true;
  return {
    id: String(listItem.id || listItem.url),
    title: listItem.title || '',
    date: listItem.date || '',
    url: listItem.url || '',
    group: colName,
    group_key: colKey,
    categories: [colKey],
    summary: '',
    content_text: '',
    content_html: '',
    meta: {},
    attachments: [],
    has_detail: false,
    detail_status: 'pending',
    detail_attempts: 0,
    first_seen_at: nowIso,
    extra,
  };
}

/**
 * 把一页列表合并进归档。
 * 返回本页新增的条目数与新增的「栏目归属」数；后者用于增量模式判断
 * 是否还需要继续翻到下一页。
 */
function mergeListPage(archive, pageItems, colKey, colName, nowIso) {
  let newItems = 0;
  let newMemberships = 0;
  for (const listItem of pageItems) {
    const key = String(listItem.id || listItem.url);
    if (!key) continue;
    let item = archive.get(key);
    if (!item) {
      item = listItemToArchiveItem(listItem, colKey, colName, nowIso);
      archive.set(key, item);
      newItems += 1;
      newMemberships += 1;
      continue;
    }
    if (!Array.isArray(item.categories)) item.categories = [];
    if (!item.categories.includes(colKey)) {
      item.categories.push(colKey);
      item.extra = { ...(item.extra || {}), columns: item.categories.slice() };
      newMemberships += 1;
    }
  }
  return { new_items: newItems, new_memberships: newMemberships };
}

/**
 * 按上限裁剪归档：
 * 1) 每个栏目按日期从新到旧保留 maxItemsPerCategory 条，超出的移除该栏目归属；
 *    条目没有任何归属时整条删除；
 * 2) 剩余条目按日期从新到旧保留最多 maxTotalItems 条。
 */
function applyRetention(archive, { maxTotalItems, maxItemsPerCategory }, colNames = {}) {
  let prunedItems = 0;
  let prunedMemberships = 0;

  if (maxItemsPerCategory > 0) {
    const cats = new Set();
    for (const item of archive.values()) {
      for (const cat of item.categories || []) cats.add(cat);
    }
    for (const cat of cats) {
      const members = [...archive.values()]
        .filter((item) => item.categories.includes(cat))
        .sort(compareDesc);
      const overflow = members.slice(maxItemsPerCategory);
      for (const item of overflow) {
        if (!item.categories.includes(cat)) continue;
        item.categories = item.categories.filter((c) => c !== cat);
        item.extra = { ...(item.extra || {}), columns: item.categories.slice() };
        prunedMemberships += 1;
        if (item.categories.length === 0) {
          archive.delete(String(item.id));
          prunedItems += 1;
        } else if (!item.categories.includes(item.group_key)) {
          item.group_key = item.categories[0];
          item.group = colNames[item.group_key] || item.group || item.group_key;
        }
      }
    }
  }

  if (maxTotalItems > 0) {
    const sorted = [...archive.values()].sort(compareDesc);
    for (const item of sorted.slice(maxTotalItems)) {
      archive.delete(String(item.id));
      prunedItems += 1;
    }
  }

  return {
    pruned_items: prunedItems,
    pruned_memberships: prunedMemberships,
    total: archive.size,
  };
}

function categoryCounts(archive) {
  const counts = {};
  for (const item of archive.values()) {
    for (const cat of item.categories || []) {
      counts[cat] = (counts[cat] || 0) + 1;
    }
  }
  return counts;
}

function retryReady(item, nowMs, maxAttempts = 5) {
  if (item.detail_status === 'ok' || item.detail_status === 'external') return false;
  if ((Number(item.detail_attempts) || 0) >= maxAttempts) return false;
  if (!item.detail_next_retry_at) return true;
  const next = Date.parse(item.detail_next_retry_at);
  return Number.isNaN(next) || next <= nowMs;
}

module.exports = {
  categoriesOf,
  normalizeArchiveItem,
  compareDesc,
  listItemToArchiveItem,
  mergeListPage,
  applyRetention,
  categoryCounts,
  retryReady,
};
