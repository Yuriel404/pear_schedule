'use strict';

const fs = require('fs');
const path = require('path');

/**
 * 自动发现 sources/ 下的数据源：每个目录一个 index.js，导出
 * { id, name, description, homepage, defaults, crawl(ctx) }。
 * 目录名必须等于 id，便于定位数据目录与日志。
 */
function loadSources(sourcesDir) {
  const map = new Map();
  const entries = fs
    .readdirSync(sourcesDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith('_'))
    .sort((a, b) => a.name.localeCompare(b.name));

  for (const entry of entries) {
    const file = path.join(sourcesDir, entry.name, 'index.js');
    if (!fs.existsSync(file)) continue;
    const mod = require(file);
    if (!mod || typeof mod !== 'object') {
      throw new Error(`数据源 ${entry.name} 没有导出对象`);
    }
    if (typeof mod.id !== 'string' || !mod.id) {
      throw new Error(`数据源 ${entry.name} 缺少 id`);
    }
    if (!/^[a-z0-9][a-z0-9-]*$/.test(mod.id)) {
      throw new Error(`数据源 id 非法：${mod.id}（只允许小写字母、数字、连字符）`);
    }
    if (mod.id !== entry.name) {
      throw new Error(`数据源 id 必须与目录名一致：${mod.id} != ${entry.name}`);
    }
    if (typeof mod.crawl !== 'function') {
      throw new Error(`数据源 ${mod.id} 没有 crawl(ctx) 方法`);
    }
    if (map.has(mod.id)) throw new Error(`数据源 id 重复：${mod.id}`);
    if (!mod.name) mod.name = mod.id;
    map.set(mod.id, mod);
  }
  return map;
}

function isPlainObject(value) {
  return Boolean(value) && typeof value === 'object' && !Array.isArray(value);
}

function deepMerge(base, override) {
  const out = { ...(base || {}) };
  for (const [key, value] of Object.entries(override || {})) {
    out[key] =
      isPlainObject(value) && isPlainObject(out[key])
        ? deepMerge(out[key], value)
        : value;
  }
  return out;
}

/** 合并数据源默认配置、配置文件里的覆盖值与命令行覆盖值（对象递归合并）。 */
function mergeSourceConfig(source, fileConfig, overrides = {}) {
  const fromFile = (fileConfig && fileConfig.sources && fileConfig.sources[source.id]) || {};
  const cleanOverrides = {};
  for (const [key, value] of Object.entries(overrides || {})) {
    if (value !== undefined) cleanOverrides[key] = value;
  }
  return deepMerge(deepMerge(source.defaults || {}, fromFile), cleanOverrides);
}

module.exports = { loadSources, mergeSourceConfig, deepMerge };
