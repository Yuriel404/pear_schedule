'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const {
  publishSuccess,
  recordFailure,
  GuardError,
  readJson,
} = require('../lib/publish');

const source = {
  id: 'demo',
  name: '演示通知',
  description: '用于测试的数据源',
  homepage: 'https://example.edu.cn/',
};

function makeTempDir() {
  const dir = path.join(
    __dirname,
    `.tmp-${process.pid}-${Date.now()}-${Math.random().toString(36).slice(2)}`,
  );
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

function removeDir(dir) {
  fs.rmSync(dir, { recursive: true, force: true });
}

test('首次发布写入 items/index；相同内容再次发布沿用 generated_at', () => {
  const dir = makeTempDir();
  try {
    const items = [{ id: '1', title: 'A', date: '2026-12-01' }];
    const run1 = {
      started_at: '2026-12-17T10:00:00+08:00',
      finished_at: '2026-12-17T10:00:10+08:00',
      duration_ms: 10000,
    };
    const first = publishSuccess({
      sourceDir: dir,
      source,
      items,
      groups: [{ key: 'x', name: 'X' }],
      stats: { pages_fetched: 1 },
      run: run1,
    });
    assert.equal(first.changed, true);
    assert.equal(first.item_count, 1);
    assert.equal(first.generated_at, run1.finished_at);

    const itemsFile = readJson(path.join(dir, 'items.json'));
    assert.equal(itemsFile.schema_version, 1);
    assert.equal(itemsFile.items.length, 1);

    let index = readJson(path.join(dir, 'index.json'));
    assert.equal(index.generated_at, run1.finished_at);
    assert.equal(index.item_count, 1);
    assert.equal(index.last_run.status, 'ok');
    assert.equal(index.last_run.changed, true);

    const second = publishSuccess({
      sourceDir: dir,
      source,
      items: [{ id: '1', title: 'A', date: '2026-12-01' }],
      groups: [],
      run: {
        ...run1,
        finished_at: '2026-12-17T11:00:10+08:00',
      },
    });
    assert.equal(second.changed, false);
    assert.equal(second.generated_at, run1.finished_at);

    index = readJson(path.join(dir, 'index.json'));
    assert.equal(index.generated_at, run1.finished_at);
    assert.equal(index.last_run.finished_at, '2026-12-17T11:00:10+08:00');
    assert.equal(index.last_run.changed, false);
  } finally {
    removeDir(dir);
  }
});

test('拒绝空列表与数量下降；allowShrink 可显式放开', () => {
  const dir = makeTempDir();
  try {
    const run = { finished_at: '2026-12-17T10:00:00+08:00' };
    publishSuccess({
      sourceDir: dir,
      source,
      items: [{ id: '1' }, { id: '2' }],
      run,
    });

    assert.throws(
      () => publishSuccess({ sourceDir: dir, source, items: [], run }),
      (error) => {
        assert.ok(error instanceof GuardError);
        assert.equal(error.code, 'EMPTY_GUARD');
        assert.equal(error.exitCode, 3);
        return true;
      },
    );
    assert.throws(
      () => publishSuccess({ sourceDir: dir, source, items: [{ id: '1' }], run }),
      (error) => error instanceof GuardError && error.code === 'SHRINK_GUARD',
    );
    assert.equal(readJson(path.join(dir, 'items.json')).items.length, 2);

    const published = publishSuccess({
      sourceDir: dir,
      source,
      items: [{ id: '1' }],
      run,
      allowShrink: true,
    });
    assert.equal(published.item_count, 1);
    assert.equal(readJson(path.join(dir, 'items.json')).items.length, 1);
    assert.equal(readJson(path.join(dir, 'index.json')).item_count, 1);
  } finally {
    removeDir(dir);
  }
});

test('recordFailure 保留旧数据，只把 last_run 标为 error', () => {
  const dir = makeTempDir();
  try {
    publishSuccess({
      sourceDir: dir,
      source,
      items: [{ id: '1' }],
      run: { finished_at: '2026-12-17T10:00:00+08:00' },
    });
    const index = recordFailure({
      sourceDir: dir,
      source,
      error: new Error('boom'),
      run: {
        started_at: '2026-12-17T12:00:00+08:00',
        finished_at: '2026-12-17T12:00:01+08:00',
        duration_ms: 1000,
      },
    });
    assert.equal(index.last_run.status, 'error');
    assert.equal(index.last_run.error, 'boom');
    assert.equal(index.generated_at, '2026-12-17T10:00:00+08:00');
    assert.equal(index.item_count, 1);
    assert.equal(readJson(path.join(dir, 'items.json')).items.length, 1);
    assert.equal(readJson(path.join(dir, 'index.json')).last_run.status, 'error');
  } finally {
    removeDir(dir);
  }
});
