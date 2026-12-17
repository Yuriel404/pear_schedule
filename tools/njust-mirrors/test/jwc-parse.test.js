'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const { parseList, parseDetail } = require('../sources/jwc-notices/parse');

const fixture = (name) => fs.readFileSync(path.join(__dirname, 'fixtures', name), 'utf8');

test('parseList 解析教务教师通知列表', () => {
  const html = fixture('jwc_list_teacher.html');
  const { items, paging } = parseList(html, { colKey: 'teacher', columnId: '1216' });
  assert.equal(items.length, 12);
  assert.deepEqual(paging, { total: 192, per_page: 12, total_pages: 16 });

  const first = items[0];
  assert.equal(first.id, '376422');
  assert.equal(first.column_id, '1216');
  assert.equal(first.column, 'teacher');
  assert.deepEqual(first.columns, ['teacher']);
  assert.equal(first.date, '2026-12-09');
  assert.match(first.title, /X·Space/);
  assert.equal(first.url, 'https://jwc.njust.edu.cn/be/66/c1216a376422/page.htm');
  assert.ok(items.every((item) => item.url.startsWith('https://jwc.njust.edu.cn/')));
});

test('parseList 解析新闻列表', () => {
  const { items, paging } = parseList(fixture('jwc_list_news.html'), {
    colKey: 'news',
    columnId: '1218',
  });
  assert.equal(items.length, 12);
  assert.deepEqual(paging, { total: 68, per_page: 12, total_pages: 6 });
  assert.equal(items[0].id, '376009');
  assert.equal(items[0].date, '2026-12-02');
  assert.equal(items[0].url, 'https://jwc.njust.edu.cn/bc/c9/c1218a376009/page.htm');
});

test('parseList 支持学院动态的 /_redirect 外链', () => {
  const { items, paging } = parseList(fixture('jwc_list_events.html'), {
    colKey: 'events',
    columnId: '1219',
  });
  assert.equal(items.length, 6);
  assert.deepEqual(paging, { total: 6, per_page: 12, total_pages: 1 });
  const first = items[0];
  assert.equal(first.id, '295658');
  assert.equal(first.column_id, '1219');
  assert.equal(first.date, '2022-05-19');
  assert.equal(first.redirect, true);
  assert.match(first.title, /外国语学院/);
  assert.equal(
    first.url,
    'https://jwc.njust.edu.cn/_redirect?siteId=45&columnId=1219&articleId=295658',
  );
});

test('parseList 对普通 HTML 或挑战页不产生条目', () => {
  const result = parseList('<html><body><p>not a list</p></body></html>');
  assert.equal(result.items.length, 0);
  assert.equal(result.paging.total, null);
  assert.equal(result.paging.total_pages, null);
});

test('parseDetail 解析普通通知：发布信息、正文与 docx 附件', () => {
  const detail = parseDetail(fixture('jwc_detail_space.html'));
  assert.match(detail.title, /X·Space/);
  assert.equal(detail.published_at, '2026-12-09');
  assert.equal(detail.meta['发布者'], '孔雯');
  assert.equal(detail.meta['作者'], '孔雯');
  assert.equal(detail.meta['审核人'], '汤永兴');
  assert.equal(detail.meta['编辑'], '陈幸');
  assert.ok(!('浏览次数' in detail.meta), '浏览次数是页面脚本占位值，不应收录');
  assert.ok(detail.content_text.length > 500);
  assert.ok(detail.content_text.includes('考核'));
  assert.equal(detail.attachments.length, 1);
  assert.match(detail.attachments[0].name, /\.docx$/);
  assert.match(
    detail.attachments[0].url,
    /^https:\/\/jwc\.njust\.edu\.cn\/_upload\/article\/files\//,
  );
});

test('parseDetail 解析考试通知：发布部门与 xls 附件', () => {
  const detail = parseDetail(fixture('jwc_detail_exam.html'));
  assert.equal(detail.published_at, '2026-12-16');
  assert.equal(detail.meta['发布部门'], '教务处');
  assert.equal(detail.meta['发布者'], '吕正军');
  assert.equal(detail.attachments.length, 1);
  assert.match(detail.attachments[0].name, /\.xls$/);
  assert.ok(detail.content_text.includes('考试'));
});

test('parseDetail 解析纯 PDF 通知：pdfsrc 作为附件，正文为空属正常', () => {
  const detail = parseDetail(fixture('jwc_detail_pdf.html'));
  assert.equal(detail.published_at, '2026-11-30');
  assert.equal(detail.meta['发布部门'], '教务处');
  assert.equal(detail.content_text, '');
  assert.equal(detail.attachments.length, 1);
  assert.match(detail.attachments[0].url, /\.pdf$/);
  assert.match(detail.attachments[0].name, /立项申报工作的通知\.pdf$/);
});
