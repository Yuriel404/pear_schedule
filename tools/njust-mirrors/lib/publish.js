'use strict';

const fs = require('fs');
const path = require('path');

const SCHEMA_VERSION = 1;

/** 数量保护失败：命令行用退出码 3 区分“抓取本身成功但拒绝覆盖”。 */
class GuardError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'GuardError';
    this.code = code;
    this.exitCode = 3;
  }
}

function isoShanghai(date = new Date()) {
  const shifted = new Date(date.getTime() + 8 * 3600 * 1000);
  return `${shifted.toISOString().slice(0, 19)}+08:00`;
}

function readJson(file) {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch (error) {
    if (error && error.code === 'ENOENT') return null;
    throw new Error(`读取 ${file} 失败：${error.message}`);
  }
}

function atomicWrite(file, text) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.${process.pid}.${Math.random().toString(36).slice(2)}.tmp`;
  try {
    fs.writeFileSync(tmp, text, 'utf8');
    fs.renameSync(tmp, file);
  } catch (error) {
    try {
      fs.unlinkSync(tmp);
    } catch (_) {
      // 清理临时文件失败忽略。
    }
    throw error;
  }
}

function writeJsonAtomic(file, value) {
  atomicWrite(file, `${JSON.stringify(value, null, 2)}\n`);
}

function sourceMeta(source) {
  return {
    id: source.id,
    name: source.name || source.id,
    description: source.description || '',
    homepage: source.homepage || '',
  };
}

/**
 * 成功发布一轮抓取结果。
 *
 * 数据文件 items.json 仅在内容变化时重写，并沿用旧的 generated_at；
 * index.json 每次都更新，记录最后检查时间与摘要。调用前要求 items 非空；
 * 当条数少于旧快照时默认拒绝覆盖（GuardError / 退出码 3），确认无误可传
 * allowShrink=true。
 */
function publishSuccess({
  sourceDir,
  source,
  items,
  groups = [],
  stats = {},
  run = {},
  allowShrink = false,
}) {
  if (!Array.isArray(items)) throw new Error('source.crawl 返回的 items 不是数组');

  const itemsFile = path.join(sourceDir, 'items.json');
  const indexFile = path.join(sourceDir, 'index.json');
  let oldItems = null;
  let oldIndex = null;
  try {
    oldItems = readJson(itemsFile);
  } catch (_) {
    oldItems = null;
  }
  try {
    oldIndex = readJson(indexFile);
  } catch (_) {
    oldIndex = null;
  }

  if (items.length === 0) {
    throw new GuardError('EMPTY_GUARD', '本次没有抓取到任何条目，拒绝覆盖已有数据');
  }
  const oldCount =
    oldItems && Array.isArray(oldItems.items) ? oldItems.items.length : 0;
  if (oldCount > 0 && items.length < oldCount && !allowShrink) {
    throw new GuardError(
      'SHRINK_GUARD',
      `本次只抓到 ${items.length} 条，少于已有的 ${oldCount} 条，拒绝覆盖` +
        '（确认无误可加 --allow-shrink）',
    );
  }

  const serialized = JSON.stringify(items);
  const oldSerialized =
    oldItems && Array.isArray(oldItems.items) ? JSON.stringify(oldItems.items) : null;
  const changed = serialized !== oldSerialized;
  const now = isoShanghai(new Date());
  const generatedAt = changed
    ? run.finished_at || now
    : oldItems?.generated_at || oldIndex?.generated_at || now;

  if (changed) {
    writeJsonAtomic(itemsFile, {
      schema_version: SCHEMA_VERSION,
      source: source.id,
      generated_at: generatedAt,
      items,
    });
  }

  const index = {
    schema_version: SCHEMA_VERSION,
    source: sourceMeta(source),
    generated_at: generatedAt,
    item_count: items.length,
    group_count: Array.isArray(groups) ? groups.length : 0,
    groups: Array.isArray(groups) ? groups : [],
    stats: stats && typeof stats === 'object' ? stats : {},
    last_run: {
      status: 'ok',
      started_at: run.started_at || null,
      finished_at: run.finished_at || now,
      duration_ms: run.duration_ms ?? null,
      trigger: run.trigger || 'cli',
      changed,
      item_count: items.length,
    },
  };
  writeJsonAtomic(indexFile, index);
  return {
    changed,
    generated_at: generatedAt,
    item_count: items.length,
    index,
    sourceDir,
  };
}

/**
 * 抓取失败时只改 index.json 的 last_run，保留旧数据与旧 generated_at。
 * 这样控制台既能显示“最近一次检查失败”，又不会把已发布的好数据抹掉。
 */
function recordFailure({ sourceDir, source, error, run = {} }) {
  const indexFile = path.join(sourceDir, 'index.json');
  let old = null;
  try {
    old = readJson(indexFile);
  } catch (_) {
    old = null;
  }
  const now = isoShanghai(new Date());
  const index =
    old && typeof old === 'object'
      ? { ...old, source: old.source || sourceMeta(source) }
      : {
          schema_version: SCHEMA_VERSION,
          source: sourceMeta(source),
          generated_at: null,
          item_count: 0,
          group_count: 0,
          groups: [],
          stats: {},
        };
  index.last_run = {
    status: 'error',
    started_at: run.started_at || null,
    finished_at: run.finished_at || now,
    duration_ms: run.duration_ms ?? null,
    trigger: run.trigger || 'cli',
    error: String((error && error.message) || error).slice(0, 800),
  };
  writeJsonAtomic(indexFile, index);
  return index;
}

module.exports = {
  SCHEMA_VERSION,
  GuardError,
  isoShanghai,
  publishSuccess,
  recordFailure,
  readJson,
  writeJsonAtomic,
  atomicWrite,
};
