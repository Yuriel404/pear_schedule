#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');

const { loadSources, mergeSourceConfig } = require('../lib/registry');
const {
  publishSuccess,
  recordFailure,
  GuardError,
  isoShanghai,
  readJson,
} = require('../lib/publish');
const { createMirrorServer } = require('../lib/server');

const ROOT = path.resolve(__dirname, '..');

class UsageError extends Error {
  constructor(message) {
    super(message);
    this.name = 'UsageError';
    this.exitCode = 2;
  }
}

function localTime(date = new Date()) {
  const shifted = new Date(date.getTime() + 8 * 3600 * 1000);
  return shifted.toISOString().slice(0, 19).replace('T', ' ');
}

function makeLogger(prefix = '') {
  const write = (stream, level, message) => {
    stream.write(`[${localTime()}] ${level} ${prefix}${message}\n`);
  };
  return {
    info: (message) => write(process.stdout, 'INFO ', message),
    warn: (message) => write(process.stderr, 'WARN ', message),
    error: (message) => write(process.stderr, 'ERROR', message),
  };
}

function parseOptions(argv, { booleans = [] } = {}) {
  const options = { _: [] };
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token === '--') {
      options._.push(...argv.slice(i + 1));
      break;
    }
    if (token === '-h' || token === '--help') {
      options.help = true;
      continue;
    }
    if (token.startsWith('--')) {
      const eq = token.indexOf('=');
      if (eq > 0) {
        options[token.slice(2, eq)] = token.slice(eq + 1);
        continue;
      }
      const key = token.slice(2);
      if (booleans.includes(key)) {
        options[key] = true;
        continue;
      }
      if (i + 1 >= argv.length) throw new UsageError(`参数 --${key} 缺少取值`);
      options[key] = argv[++i];
      continue;
    }
    options._.push(token);
  }
  return options;
}

function assertOnlyOptions(options, allowed) {
  for (const key of Object.keys(options)) {
    if (key === '_' || key === 'help') continue;
    if (!allowed.includes(key)) throw new UsageError(`未知参数 --${key}`);
  }
}

function loadConfigFile(file) {
  if (!fs.existsSync(file)) return { sources: {} };
  try {
    const value = JSON.parse(fs.readFileSync(file, 'utf8'));
    return value && typeof value === 'object' ? value : { sources: {} };
  } catch (error) {
    throw new UsageError(`配置文件 ${file} 不是合法 JSON：${error.message}`);
  }
}

function acquireLock(lockFile, staleMs = 2 * 3600 * 1000) {
  fs.mkdirSync(path.dirname(lockFile), { recursive: true });
  const tryCreate = () => {
    const fd = fs.openSync(lockFile, 'wx');
    fs.writeSync(fd, JSON.stringify({ pid: process.pid, started_at: isoShanghai(new Date()) }));
    fs.closeSync(fd);
  };
  try {
    tryCreate();
  } catch (error) {
    if (error.code !== 'EEXIST') throw error;
    let stat = null;
    try {
      stat = fs.statSync(lockFile);
    } catch (_) {
      stat = null;
    }
    if (stat && Date.now() - stat.mtimeMs > staleMs) {
      try {
        fs.unlinkSync(lockFile);
      } catch (_) {
        // 另一个进程可能刚好清理了。
      }
      return acquireLock(lockFile, staleMs);
    }
    const locked = new Error('已有抓取任务在执行，跳过本次');
    locked.code = 'LOCKED';
    locked.exitCode = 4;
    throw locked;
  }
  return () => {
    try {
      fs.unlinkSync(lockFile);
    } catch (_) {
      // 锁已被清理时忽略。
    }
  };
}

const HELP = `njust-mirrors 公共信息镜像

用法：
  node bin/mirror.js crawl [数据源|all] [选项]     抓取并发布
  node bin/mirror.js serve [选项]                 启动只读查询控制台
  node bin/mirror.js sources                      列出已注册的数据源
  node bin/mirror.js status [数据源|all]          查看已发布数据的状态
  node bin/mirror.js help

抓取选项：
  --mode <模式>         auto（首次全量、之后增量）/ full / incremental
  --columns <列表>      栏目，逗号分隔（数据源支持时生效）
  --delay-ms <N>        覆盖两次请求之间的最小间隔
  --token-ttl <秒>      覆盖瑞数 Token 主动续期间隔
  --allow-shrink        允许新条数少于旧快照（默认拒绝覆盖）
  --config <文件>       覆盖配置，默认项目根目录 config.json
  --data <目录>         数据目录，默认项目根目录 data

控制台选项：
  --host <地址>         监听地址，默认 127.0.0.1
  --port <端口>         监听端口，默认 8787
  --data <目录>         数据目录，默认项目根目录 data

退出码：0 成功；1 抓取失败；2 用法错误；3 数量保护拒绝覆盖；4 已有抓取任务在跑。
`;

async function cmdCrawl(argv) {
  const opts = parseOptions(argv, { booleans: ['allow-shrink'] });
  assertOnlyOptions(opts, [
    'config',
    'data',
    'mode',
    'columns',
    'delay-ms',
    'token-ttl',
    'allow-shrink',
  ]);
  if (opts.help) {
    process.stdout.write(HELP);
    return 0;
  }

  const sources = loadSources(path.join(ROOT, 'sources'));
  const target = opts._[0] || 'all';
  if (target !== 'all' && !sources.has(target)) {
    throw new UsageError(`未知数据源：${target}（可用：all, ${[...sources.keys()].join(', ')}）`);
  }
  const ids = target === 'all' ? [...sources.keys()] : [target];
  if (ids.length === 0) throw new UsageError('没有已注册的数据源');

  const configFile = path.resolve(opts.config || path.join(ROOT, 'config.json'));
  const fileConfig = loadConfigFile(configFile);
  const dataDir = path.resolve(opts.data || path.join(ROOT, 'data'));

  const overrides = {};
  if (opts.mode !== undefined) overrides.mode = opts.mode;
  if (opts.columns !== undefined) overrides.columns = opts.columns;
  if (opts['delay-ms'] !== undefined) overrides.delayMs = Number(opts['delay-ms']);
  if (opts['token-ttl'] !== undefined) {
    overrides.tokenTtlMs = Number(opts['token-ttl']) * 1000;
  }

  const logger = makeLogger();
  let exitCode = 0;

  for (const id of ids) {
    const source = sources.get(id);
    const config = mergeSourceConfig(source, fileConfig, overrides);
    const sourceDir = path.join(dataDir, id);
    fs.mkdirSync(sourceDir, { recursive: true });

    let releaseLock;
    try {
      releaseLock = acquireLock(path.join(sourceDir, '.crawl.lock'));
    } catch (error) {
      logger.warn(`[${id}] ${error.message}`);
      if (error.exitCode && exitCode === 0) exitCode = error.exitCode;
      continue;
    }

    const started = new Date();
    logger.info(`[${id}] 开始抓取（${source.name}）`);
    try {
      const ctx = {
        config,
        logger: {
          info: (message) => logger.info(`[${id}] ${message}`),
          warn: (message) => logger.warn(`[${id}] ${message}`),
          error: (message) => logger.error(`[${id}] ${message}`),
        },
        dataDir,
        sourceDir,
        cacheDir: path.join(sourceDir, 'cache'),
      };
      const result = await source.crawl(ctx);
      if (!result || !Array.isArray(result.items)) {
        throw new Error('source.crawl 必须返回 { items: [...], groups: [...], stats: {...} }');
      }
      const finished = new Date();
      const run = {
        started_at: isoShanghai(started),
        finished_at: isoShanghai(finished),
        duration_ms: finished.getTime() - started.getTime(),
        trigger: 'cli',
      };
      const published = publishSuccess({
        sourceDir,
        source,
        items: result.items,
        groups: result.groups || [],
        stats: result.stats || {},
        run,
        allowShrink: Boolean(opts['allow-shrink']) || result.allowShrink === true,
      });
      logger.info(
        `[${id}] 发布完成：${published.item_count} 条，` +
          `${published.changed ? '数据有更新' : '数据未变化（沿用原快照时间）'}，` +
          `耗时 ${(run.duration_ms / 1000).toFixed(1)}s`,
      );
      logger.info(`[${id}] 产物目录：${sourceDir}`);
    } catch (error) {
      const finished = new Date();
      const run = {
        started_at: isoShanghai(started),
        finished_at: isoShanghai(finished),
        duration_ms: finished.getTime() - started.getTime(),
        trigger: 'cli',
      };
      try {
        recordFailure({ sourceDir, source, error, run });
      } catch (recordError) {
        logger.warn(`[${id}] 写入失败状态时出错：${recordError.message}`);
      }
      logger.error(`[${id}] 抓取失败：${error.message}`);
      const code = error instanceof GuardError ? 3 : error.exitCode || 1;
      if (exitCode === 0) exitCode = code;
    } finally {
      releaseLock();
    }
  }
  return exitCode;
}

function cmdServe(argv) {
  const opts = parseOptions(argv);
  assertOnlyOptions(opts, ['host', 'port', 'data']);
  if (opts.help) {
    process.stdout.write(HELP);
    return Promise.resolve(0);
  }

  const host = opts.host || '127.0.0.1';
  const port = Number(opts.port || 8787);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new UsageError('--port 需要 1 到 65535 的整数');
  }
  const dataDir = path.resolve(opts.data || path.join(ROOT, 'data'));
  const sources = loadSources(path.join(ROOT, 'sources'));
  const logger = makeLogger();

  const server = createMirrorServer({
    dataDir,
    webDir: path.join(ROOT, 'web'),
    sources,
    logger,
  });

  return new Promise((resolve) => {
    let closing = false;
    const shutdown = (signal) => {
      if (closing) return;
      closing = true;
      logger.info(`收到 ${signal}，停止服务`);
      server.close(() => resolve(0));
      setTimeout(() => resolve(0), 2000).unref();
    };
    process.once('SIGINT', () => shutdown('SIGINT'));
    process.once('SIGTERM', () => shutdown('SIGTERM'));

    server.on('error', (error) => {
      logger.error(`服务启动失败：${error.message}`);
      resolve(1);
    });
    server.listen(port, host, () => {
      const addr = server.address();
      const actualPort = addr && typeof addr === 'object' ? addr.port : port;
      logger.info(`只读控制台：http://${host}:${actualPort}/`);
      logger.info(`数据接口：  http://${host}:${actualPort}/api/sources`);
      logger.info('按 Ctrl+C 停止');
    });
  });
}

function cmdSources(argv) {
  const opts = parseOptions(argv);
  assertOnlyOptions(opts, []);
  const sources = loadSources(path.join(ROOT, 'sources'));
  if (sources.size === 0) {
    process.stdout.write('没有已注册的数据源\n');
    return 0;
  }
  for (const source of sources.values()) {
    process.stdout.write(`${source.id}\t${source.name}\t${source.description || ''}\n`);
    process.stdout.write(`  默认配置：${JSON.stringify(source.defaults || {})}\n`);
    if (source.homepage) process.stdout.write(`  官网：${source.homepage}\n`);
  }
  return 0;
}

function formatStatus(source, dataDir) {
  const indexFile = path.join(dataDir, source.id, 'index.json');
  const lines = [`[${source.id}] ${source.name}`];
  let index = null;
  try {
    index = readJson(indexFile);
  } catch (error) {
    lines.push(`  状态文件读取失败：${error.message}`);
    return lines;
  }
  if (!index) {
    lines.push('  尚未抓取（没有 index.json）');
    return lines;
  }
  lines.push(
    `  数据快照：${index.generated_at || '-'}，${index.item_count ?? 0} 条，` +
      `${index.group_count ?? 0} 个栏目`,
  );
  for (const group of index.groups || []) {
    lines.push(
      `    - ${group.name || group.key}：已抓 ${group.fetched ?? '-'}` +
        (group.total != null ? ` / 共 ${group.total} 条` : '') +
        (group.total_pages != null ? `，${group.total_pages} 页` : ''),
    );
  }
  const run = index.last_run;
  if (run) {
    lines.push(
      `  最近一次：${run.status}，${run.started_at || '-'} ~ ${run.finished_at || '-'}，` +
        `耗时 ${(Number(run.duration_ms) / 1000).toFixed(1)}s` +
        (run.trigger ? `，触发 ${run.trigger}` : ''),
    );
    if (run.changed !== undefined) lines.push(`  数据变化：${run.changed ? '是' : '否'}`);
    if (run.error) lines.push(`  错误：${run.error}`);
  }
  return lines;
}

function cmdStatus(argv) {
  const opts = parseOptions(argv);
  assertOnlyOptions(opts, ['data']);
  const sources = loadSources(path.join(ROOT, 'sources'));
  const dataDir = path.resolve(opts.data || path.join(ROOT, 'data'));
  const target = opts._[0] || 'all';
  if (target !== 'all' && !sources.has(target)) {
    throw new UsageError(`未知数据源：${target}`);
  }
  const ids = target === 'all' ? [...sources.keys()] : [target];
  for (const id of ids) {
    process.stdout.write(`${formatStatus(sources.get(id), dataDir).join('\n')}\n`);
  }
  return 0;
}

async function main() {
  const [command, ...rest] = process.argv.slice(2);
  switch (command) {
    case 'crawl':
      return cmdCrawl(rest);
    case 'serve':
      return cmdServe(rest);
    case 'sources':
      return cmdSources(rest);
    case 'status':
      return cmdStatus(rest);
    case 'help':
    case '-h':
    case '--help':
    case undefined:
      process.stdout.write(HELP);
      return command === undefined ? 2 : 0;
    default:
      process.stderr.write(`未知命令：${command}\n\n${HELP}`);
      return 2;
  }
}

main().then(
  (code) => process.exit(code || 0),
  (error) => {
    process.stderr.write(`${error && error.message ? error.message : error}\n`);
    if (error instanceof UsageError) process.stderr.write('\n用 `node bin/mirror.js help` 查看用法。\n');
    process.exit((error && error.exitCode) || 1);
  },
);
