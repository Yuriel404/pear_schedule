'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const { loadSources } = require('../lib/registry');
const { publishSuccess } = require('../lib/publish');
const { createMirrorServer } = require('../lib/server');

const source = {
  id: 'demo',
  name: '演示通知',
  description: '演示数据源',
  homepage: 'https://example.edu.cn/',
};

test('registry 自动发现 jwc-notices 数据源', () => {
  const sources = loadSources(path.join(__dirname, '..', 'sources'));
  const jwc = sources.get('jwc-notices');
  assert.ok(jwc, '应能找到 jwc-notices 插件');
  assert.equal(typeof jwc.crawl, 'function');
  assert.equal(jwc.name, '教务通知公告');
  assert.deepEqual(jwc.defaults.columns, ['teacher', 'student', 'news', 'events']);
});

test('只读查询服务：来源列表、筛选、搜索、分页、详情与静态页', async () => {
  const dir = path.join(
    __dirname,
    `.tmp-server-${process.pid}-${Date.now()}-${Math.random().toString(36).slice(2)}`,
  );
  const dataDir = path.join(dir, 'data');
  const sourceDir = path.join(dataDir, 'demo');
  fs.mkdirSync(sourceDir, { recursive: true });

  const items = [
    {
      id: '1',
      title: '关于考试安排的通知',
      date: '2026-12-16',
      url: 'https://example.edu.cn/1.htm',
      group: '学生通知',
      group_key: 'student',
      summary: '考试摘要',
      content_text: '正文包含 考场 安排',
      meta: { 发布部门: '教务处' },
      attachments: [{ name: 'a.pdf', url: 'https://example.edu.cn/a.pdf' }],
      has_detail: true,
    },
    {
      id: '2',
      title: '教师教学培训',
      date: '2026-12-10',
      url: 'https://example.edu.cn/2.htm',
      group: '教师通知',
      group_key: 'teacher',
      summary: '培训摘要',
      content_text: '',
      meta: {},
      attachments: [],
      has_detail: false,
    },
  ];
  publishSuccess({
    sourceDir,
    source,
    items,
    groups: [
      { key: 'student', name: '学生通知', fetched: 1, total: 1, total_pages: 1 },
      { key: 'teacher', name: '教师通知', fetched: 1, total: 1, total_pages: 1 },
    ],
    run: {
      started_at: '2026-12-17T10:00:00+08:00',
      finished_at: '2026-12-17T10:00:10+08:00',
      duration_ms: 10000,
    },
  });

  const server = createMirrorServer({
    dataDir,
    webDir: path.join(__dirname, '..', 'web'),
    sources: new Map([['demo', source]]),
    logger: null,
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;

  try {
    let res = await fetch(`${base}/healthz`);
    let json = await res.json();
    assert.equal(res.status, 200);
    assert.equal(json.ok, true);
    assert.equal(json.sources[0].id, 'demo');

    res = await fetch(`${base}/api/sources`);
    json = await res.json();
    assert.equal(json.sources.length, 1);
    assert.equal(json.sources[0].name, '演示通知');
    assert.equal(json.sources[0].item_count, 2);

    res = await fetch(`${base}/api/sources/demo/items?limit=1&offset=0`);
    json = await res.json();
    assert.equal(json.total, 2);
    assert.equal(json.items.length, 1);
    assert.equal(json.items[0].id, '1');
    assert.equal(json.has_more, true);

    res = await fetch(`${base}/api/sources/demo/items?group=teacher`);
    json = await res.json();
    assert.equal(json.total, 1);
    assert.equal(json.items[0].id, '2');

    res = await fetch(
      `${base}/api/sources/demo/items?q=${encodeURIComponent('考场')}`,
    );
    json = await res.json();
    assert.equal(json.total, 1);
    assert.equal(json.items[0].id, '1');

    res = await fetch(`${base}/api/sources/demo/items/1`);
    json = await res.json();
    assert.equal(json.item.content_text, '正文包含 考场 安排');
    assert.equal(json.item.attachments[0].name, 'a.pdf');

    res = await fetch(`${base}/api/sources/nope`);
    assert.equal(res.status, 404);

    res = await fetch(`${base}/api/sources/demo/items`, { method: 'POST' });
    assert.equal(res.status, 405);

    res = await fetch(`${base}/`);
    const html = await res.text();
    assert.equal(res.status, 200);
    assert.match(html, /公开信息查询台/);
    assert.match(
      res.headers.get('content-security-policy') || '',
      /default-src 'self'/,
    );
    assert.equal(res.headers.get('x-frame-options'), 'DENY');
    assert.equal(res.headers.get('referrer-policy'), 'no-referrer');

    res = await fetch(`${base}/assets/app.js`);
    assert.equal(res.status, 200);
    assert.match(res.headers.get('content-type') || '', /javascript/);
  } finally {
    await new Promise((resolve) => {
      server.close(() => resolve());
      if (typeof server.closeAllConnections === 'function') server.closeAllConnections();
    });
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('配置合并递归保留嵌套默认值', () => {
  const { mergeSourceConfig } = require('../lib/registry');
  const source = {
    id: 'x',
    defaults: {
      retention: { maxTotalItems: 2000, maxItemsPerCategory: 1000 },
      attachments: { mode: 'link', maxFileBytes: 20 },
    },
  };
  const merged = mergeSourceConfig(source, {
    sources: { x: { retention: { maxTotalItems: 500 } } },
  });
  assert.equal(merged.retention.maxTotalItems, 500);
  assert.equal(merged.retention.maxItemsPerCategory, 1000);
  assert.equal(merged.attachments.mode, 'link');
  assert.equal(merged.attachments.maxFileBytes, 20);
});

test('按 categories 成员筛选；本地附件可访问；数据损坏返回 500', async () => {
  const dir = path.join(
    __dirname,
    `.tmp-server2-${process.pid}-${Date.now()}-${Math.random().toString(36).slice(2)}`,
  );
  const dataDir = path.join(dir, 'data');
  const sourceDir = path.join(dataDir, 'demo');
  const filesDir = path.join(sourceDir, 'files');
  fs.mkdirSync(filesDir, { recursive: true });
  fs.writeFileSync(path.join(filesDir, 'abc123.txt'), 'hello', 'utf8');

  publishSuccess({
    sourceDir,
    source,
    items: [
      {
        id: '1',
        title: '跨栏目文章',
        date: '2026-12-16',
        group: '教师通知',
        group_key: 'teacher',
        categories: ['teacher', 'student'],
        has_detail: true,
        attachments: [{ name: 'a.txt', url: 'https://example.edu.cn/a.txt', file: 'abc123.txt' }],
      },
      {
        id: '2',
        title: '新闻文章',
        date: '2026-12-15',
        group: '新闻',
        group_key: 'news',
        categories: ['news'],
        has_detail: false,
        attachments: [],
      },
    ],
    groups: [
      { key: 'teacher', name: '教师通知', fetched: 1 },
      { key: 'student', name: '学生通知', fetched: 1 },
      { key: 'news', name: '新闻', fetched: 1 },
    ],
    run: { finished_at: '2026-12-17T10:00:00+08:00' },
  });

  const server = createMirrorServer({
    dataDir,
    webDir: path.join(__dirname, '..', 'web'),
    sources: new Map([['demo', source]]),
    logger: null,
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;

  try {
    let res = await fetch(`${base}/api/sources/demo/items?group=student`);
    let json = await res.json();
    assert.equal(json.total, 1);
    assert.equal(json.items[0].id, '1');
    assert.deepEqual(json.items[0].categories, ['teacher', 'student']);

    res = await fetch(`${base}/api/sources/demo/items?group=news`);
    json = await res.json();
    assert.equal(json.total, 1);
    assert.equal(json.items[0].id, '2');

    res = await fetch(`${base}/api/sources/demo/files/abc123.txt`);
    assert.equal(res.status, 200);
    assert.equal(await res.text(), 'hello');
    assert.match(res.headers.get('content-type') || '', /text\/plain/);

    res = await fetch(`${base}/api/sources/demo/files/..%2Fsecret.txt`);
    assert.equal(res.status, 404);

    // 损坏 items.json：接口不得再伪装成空数据
    fs.writeFileSync(path.join(sourceDir, 'items.json'), '{broken', 'utf8');
    res = await fetch(`${base}/api/sources`);
    json = await res.json();
    assert.equal(res.status, 500);
    assert.match(json.error, /数据读取失败/);
  } finally {
    await new Promise((resolve) => {
      server.close(() => resolve());
      if (typeof server.closeAllConnections === 'function') server.closeAllConnections();
    });
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
