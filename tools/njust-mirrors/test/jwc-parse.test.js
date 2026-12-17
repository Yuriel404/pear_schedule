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

test('parseDetail 解析纯 PDF 通知：正文保留安全占位，pdfsrc 同时作为附件', () => {
  const detail = parseDetail(fixture('jwc_detail_pdf.html'));
  assert.equal(detail.published_at, '2026-11-30');
  assert.equal(detail.meta['发布部门'], '教务处');
  assert.equal(detail.content_text, '');
  assert.equal(detail.attachments.length, 1);
  assert.match(detail.attachments[0].url, /\.pdf$/);
  assert.match(detail.attachments[0].name, /立项申报工作的通知\.pdf$/);
  assert.match(detail.content_html, /data-jwc-pdf-url="https:\/\/jwc\.njust\.edu\.cn\/_upload\/article\/files\/[^"]+\.pdf"/);
  assert.match(detail.content_html, /data-jwc-pdf-title="[^"]*立项申报工作的通知\.pdf"/);
  assert.ok(!/wp_pdf_player|pdfsrc|iframe|<script/i.test(detail.content_html));
});

test('parseDetail 混合正文保留 PDF 在正文中的原始位置', () => {
  const html = `
    <div class="entry">
      <div class="wp_articlecontent">
        <p>第一段</p>
        <p><span class="wp_pdf_player" sudyplayer="wp_pdf_player" pdfsrc="/_upload/article/files/demo.pdf" sudyfile-attr="{'title':'演示附件.pdf'}"></span></p>
        <p>第二段</p>
      </div>
    </div>
  `;
  const detail = parseDetail(html);
  assert.equal(detail.attachments.length, 1);
  assert.equal(detail.attachments[0].name, '演示附件.pdf');
  const before = detail.content_html.indexOf('第一段');
  const marker = detail.content_html.indexOf('data-jwc-pdf-url');
  const after = detail.content_html.indexOf('第二段');
  assert.ok(before >= 0 && marker > before && after > marker);
  assert.match(detail.content_html, /data-jwc-pdf-url="https:\/\/jwc\.njust\.edu\.cn\/_upload\/article\/files\/demo\.pdf"/);
  assert.match(detail.content_html, /data-jwc-pdf-title="演示附件\.pdf"/);
  assert.ok(!/wp_pdf_player|pdfsrc|iframe|<script/i.test(detail.content_html));
});

test('parseDetail 保留 iframe PDF 播放器的正文位置', () => {
  const html = `
    <div class="wp_articlecontent">
      <p>前文</p>
      <iframe src="/_js/_portletPlugs/swfPlayer/pdfjs/viewer.html?file=%2F_upload%2Farticle%2Ffiles%2Fdemo.pdf"></iframe>
      <p>后文</p>
    </div>
  `;
  const detail = parseDetail(html);
  assert.equal(detail.attachments.length, 1);
  assert.match(detail.attachments[0].url, /demo\.pdf$/);
  assert.match(detail.content_html, /data-jwc-pdf-url="https:\/\/jwc\.njust\.edu\.cn\/_upload\/article\/files\/demo\.pdf"/);
  assert.ok(detail.content_html.indexOf('前文') < detail.content_html.indexOf('data-jwc-pdf-url'));
  assert.ok(detail.content_html.indexOf('data-jwc-pdf-url') < detail.content_html.indexOf('后文'));
  assert.ok(!/<iframe|viewer\.html/i.test(detail.content_html));
});
