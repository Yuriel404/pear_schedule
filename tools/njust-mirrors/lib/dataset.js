'use strict';

const fs = require('fs');
const path = require('path');

class DatasetError extends Error {
  constructor(message) {
    super(message);
    this.name = 'DatasetError';
  }
}

function itemCategories(item) {
  if (Array.isArray(item.categories) && item.categories.length > 0) {
    return item.categories;
  }
  if (item.extra && Array.isArray(item.extra.columns) && item.extra.columns.length > 0) {
    return item.extra.columns;
  }
  return item.group_key ? [item.group_key] : [];
}

function toSummary(item) {
  return {
    id: item.id,
    title: item.title,
    date: item.date || '',
    url: item.url || '',
    group: item.group || '',
    group_key: item.group_key || '',
    categories: itemCategories(item),
    summary: item.summary || '',
    has_detail: Boolean(item.has_detail),
    attachments_count: Array.isArray(item.attachments) ? item.attachments.length : 0,
  };
}

/**
 * 数据读取层：读取 data/<source>/index.json 与 items.json，按 mtime 缓存。
 * 文件损坏、只写了一半或两份文件不一致时抛 DatasetError，不再伪装成空数据。
 */
class DatasetReader {
  constructor({ dataDir, sources }) {
    this.dataDir = dataDir;
    this.sources = sources;
    this._cache = new Map();
  }

  _mtime(file) {
    try {
      return fs.statSync(file).mtimeMs;
    } catch (_) {
      return 0;
    }
  }

  _load(sourceId) {
    const dir = path.join(this.dataDir, sourceId);
    const indexFile = path.join(dir, 'index.json');
    const itemsFile = path.join(dir, 'items.json');
    const im = this._mtime(indexFile);
    const it = this._mtime(itemsFile);
    const cached = this._cache.get(sourceId);
    if (cached && cached.im === im && cached.it === it) return cached;

    if (!im && !it) {
      const empty = { im: 0, it: 0, index: null, items: [] };
      this._cache.set(sourceId, empty);
      return empty;
    }
    if (im && !it) throw new DatasetError(`数据源 ${sourceId} 缺少 items.json`);
    if (!im && it) throw new DatasetError(`数据源 ${sourceId} 缺少 index.json`);

    let index;
    let itemsData;
    try {
      index = JSON.parse(fs.readFileSync(indexFile, 'utf8'));
    } catch (error) {
      throw new DatasetError(`数据源 ${sourceId} 的 index.json 无法解析：${error.message}`);
    }
    try {
      itemsData = JSON.parse(fs.readFileSync(itemsFile, 'utf8'));
    } catch (error) {
      throw new DatasetError(`数据源 ${sourceId} 的 items.json 无法解析：${error.message}`);
    }
    if (!index || typeof index !== 'object') {
      throw new DatasetError(`数据源 ${sourceId} 的 index.json 不是对象`);
    }
    const items = Array.isArray(itemsData.items) ? itemsData.items : [];
    if (index.item_count !== items.length) {
      throw new DatasetError(
        `数据源 ${sourceId} 的索引与条目数量不一致（可能正在更新）`,
      );
    }
    if (
      itemsData.generated_at &&
      index.generated_at &&
      itemsData.generated_at !== index.generated_at
    ) {
      throw new DatasetError(
        `数据源 ${sourceId} 的索引与条目时间不一致（可能正在更新）`,
      );
    }

    const entry = { im, it, index, items };
    this._cache.set(sourceId, entry);
    return entry;
  }

  _sourceInfo(source, entry) {
    return {
      id: source.id,
      name: source.name || source.id,
      description: source.description || '',
      homepage: source.homepage || '',
      generated_at: entry.index ? entry.index.generated_at ?? null : null,
      item_count: entry.index
        ? entry.index.item_count ?? entry.items.length
        : entry.items.length,
      group_count: entry.index
        ? entry.index.group_count ?? (entry.index.groups || []).length
        : 0,
      groups: entry.index && Array.isArray(entry.index.groups) ? entry.index.groups : [],
      stats: (entry.index && entry.index.stats) || {},
      last_run: (entry.index && entry.index.last_run) || null,
      has_data: Boolean(entry.index && entry.items.length),
    };
  }

  listSources() {
    return [...this.sources.values()].map((source) =>
      this._sourceInfo(source, this._load(source.id)),
    );
  }

  getSourceInfo(sourceId) {
    const source = this.sources.get(sourceId);
    if (!source) return null;
    return this._sourceInfo(source, this._load(sourceId));
  }

  queryItems(sourceId, { q = '', group = '', limit = 20, offset = 0, sort = 'date_desc' } = {}) {
    if (!this.sources.has(sourceId)) return null;
    const entry = this._load(sourceId);
    let items = entry.items.slice();

    const groupFilter = String(group || '').trim();
    if (groupFilter) {
      items = items.filter(
        (item) =>
          itemCategories(item).includes(groupFilter) ||
          item.group_key === groupFilter ||
          item.group === groupFilter,
      );
    }

    const query = String(q || '').trim().toLowerCase();
    if (query) {
      const tokens = query.split(/\s+/).filter(Boolean);
      items = items.filter((item) => {
        const metaValues =
          item.meta && typeof item.meta === 'object'
            ? Object.values(item.meta).join(' ')
            : '';
        const attachmentNames = Array.isArray(item.attachments)
          ? item.attachments
              .map((att) => (att && att.name) || '')
              .join(' ')
          : '';
        const haystack = [
          item.title || '',
          item.summary || '',
          item.content_text || '',
          item.group || '',
          metaValues,
          attachmentNames,
        ]
          .join(' ')
          .toLowerCase();
        return tokens.every((token) => haystack.includes(token));
      });
    }

    const byDate = (a, b) => String(a.date || '').localeCompare(String(b.date || ''));
    const byTitle = (a, b) =>
      String(a.title || '').localeCompare(String(b.title || ''), 'zh-Hans-CN');
    if (sort === 'date_asc') {
      items.sort((a, b) => byDate(a, b) || byTitle(a, b));
    } else if (sort === 'title_asc') {
      items.sort((a, b) => byTitle(a, b) || byDate(b, a));
    } else {
      items.sort(
        (a, b) =>
          byDate(b, a) || String(b.id || '').localeCompare(String(a.id || '')),
      );
    }

    const total = items.length;
    let lim = parseInt(limit, 10);
    if (!Number.isFinite(lim) || lim < 1) lim = 20;
    lim = Math.min(lim, 100);
    let off = parseInt(offset, 10);
    if (!Number.isFinite(off) || off < 0) off = 0;

    const page = items.slice(off, off + lim).map(toSummary);
    return {
      source: sourceId,
      total,
      offset: off,
      limit: lim,
      items: page,
      has_more: off + page.length < total,
    };
  }

  getItem(sourceId, itemId) {
    if (!this.sources.has(sourceId)) return null;
    const entry = this._load(sourceId);
    return entry.items.find((item) => String(item.id) === String(itemId)) || null;
  }
}

module.exports = { DatasetReader, DatasetError, toSummary, itemCategories };
