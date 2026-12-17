'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const {
  normalizeArchiveItem,
  mergeListPage,
  applyRetention,
  categoryCounts,
  retryReady,
} = require('../sources/jwc-notices/archive');

function listItem(id, date) {
  return {
    id,
    title: `标题 ${id}`,
    date,
    url: `https://jwc.njust.edu.cn/aa/bb/c1216a${id}/page.htm`,
    column_id: '1216',
    redirect: false,
  };
}

test('归档合并：只追加新条目与栏目归属，不丢失旧条目', () => {
  const archive = new Map();
  let result = mergeListPage(
    archive,
    [listItem('1', '2026-12-01'), listItem('2', '2026-12-02')],
    'teacher',
    '教师通知',
    't0',
  );
  assert.equal(result.new_items, 2);
  assert.equal(result.new_memberships, 2);
  assert.equal(archive.size, 2);
  assert.equal(archive.get('1').detail_status, 'pending');

  result = mergeListPage(
    archive,
    [listItem('2', '2026-12-02'), listItem('1', '2026-12-01')],
    'student',
    '学生通知',
    't1',
  );
  assert.equal(result.new_items, 0);
  assert.equal(result.new_memberships, 2);
  assert.deepEqual(archive.get('1').categories.slice().sort(), ['student', 'teacher']);
  assert.equal(archive.get('1').group_key, 'teacher');

  result = mergeListPage(
    archive,
    [listItem('1', '2026-12-01')],
    'teacher',
    '教师通知',
    't2',
  );
  assert.equal(result.new_memberships, 0);
  assert.equal(archive.size, 2);
});

test('旧数据兼容：extra.columns 恢复为 categories', () => {
  const item = normalizeArchiveItem(
    {
      id: '9',
      title: '跨栏目旧数据',
      group: '教师通知',
      group_key: 'teacher',
      extra: { columns: ['teacher', 'student'] },
      has_detail: true,
      content_text: '正文',
    },
    { teacher: '教师通知', student: '学生通知' },
  );
  assert.deepEqual(item.categories, ['teacher', 'student']);
  assert.deepEqual(item.extra.columns, ['teacher', 'student']);
  assert.equal(item.has_detail, true);
});

test('归档上限：按栏目与总量裁剪，同时更新归属与主栏目', () => {
  const archive = new Map();
  const teacherItems = Array.from({ length: 5 }, (_, i) =>
    listItem(`t${i + 1}`, `2026-01-0${i + 1}`),
  );
  const studentItems = Array.from({ length: 5 }, (_, i) => ({
    ...listItem(`s${i + 1}`, `2026-02-0${i + 1}`),
    column_id: '1217',
  }));
  mergeListPage(archive, teacherItems, 'teacher', '教师通知', 't');
  mergeListPage(archive, studentItems, 'student', '学生通知', 't');

  // 一条同时属于教师与学生栏目的新条目
  const both = listItem('both', '2026-03-01');
  mergeListPage(archive, [both], 'teacher', '教师通知', 't');
  mergeListPage(archive, [both], 'student', '学生通知', 't');
  assert.deepEqual(archive.get('both').categories.slice().sort(), ['student', 'teacher']);

  const stats = applyRetention(
    archive,
    { maxTotalItems: 4, maxItemsPerCategory: 3 },
    { teacher: '教师通知', student: '学生通知' },
  );

  assert.equal(archive.size, 4);
  assert.equal(stats.pruned_memberships, 6);
  assert.equal(stats.pruned_items, 7);
  assert.deepEqual(categoryCounts(archive), { teacher: 2, student: 3 });
  assert.ok(archive.has('both'));
  assert.ok(archive.has('t5'));
  assert.ok(archive.has('s5'));
  assert.ok(!archive.has('t4'));
});

test('详情重试节奏：失败条目按退避时间判断，成功/外站不重试', () => {
  const now = Date.parse('2026-12-17T10:00:00+08:00');
  assert.equal(retryReady({ detail_status: 'pending' }, now), true);
  assert.equal(
    retryReady(
      { detail_status: 'failed', detail_next_retry_at: '2026-12-17T09:59:00+08:00' },
      now,
    ),
    true,
  );
  assert.equal(
    retryReady(
      { detail_status: 'failed', detail_next_retry_at: '2026-12-17T10:30:00+08:00' },
      now,
    ),
    false,
  );
  assert.equal(retryReady({ detail_status: 'ok', detail_next_retry_at: null }, now), false);
  assert.equal(retryReady({ detail_status: 'external' }, now), false);
  assert.equal(
    retryReady({ detail_status: 'failed', detail_attempts: 5 }, now, 5),
    false,
  );
});
