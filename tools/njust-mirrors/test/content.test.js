'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { sanitizeContentHtml, htmlToText } = require('../lib/content');

test('清洗正文 HTML：去脚本/事件/危险链接，保留表格结构与图片', () => {
  const raw = `
    <div>
      <script>alert(1)</script><style>.x{color:red}</style>
      <h2 onclick="evil()">安排</h2>
      <p style="color:red">第一段
        <a href="/a/doc.pdf" onmouseover="evil()">附件</a>
        <a href="javascript:alert(1)">坏链</a>
      </p>
      <table border="1">
        <tr><th colspan="2">考场</th></tr>
        <tr><td rowspan="2">I-101</td><td>张三</td></tr>
      </table>
      <img src="/_upload/a.png" onerror="evil()" width="999" />
      <iframe src="https://example.com"></iframe>
    </div>`;

  const safe = sanitizeContentHtml(raw, 'https://jwc.njust.edu.cn/');
  assert.ok(!/script/i.test(safe));
  assert.ok(!/onclick|onerror|onmouseover/i.test(safe));
  assert.ok(!/javascript:/i.test(safe));
  assert.ok(!/<iframe/i.test(safe));
  assert.ok(!/style=/.test(safe));
  assert.match(safe, /https:\/\/jwc\.njust\.edu\.cn\/a\/doc\.pdf/);
  assert.match(safe, /<table/);
  assert.match(safe, /colspan="2"/);
  assert.match(safe, /rowspan="2"/);
  assert.match(safe, /https:\/\/jwc\.njust\.edu\.cn\/_upload\/a\.png/);
  assert.ok(!/width="999"/.test(safe));
});

test('表格转纯文本按行与单元格分隔，列表与图片有可读表示', () => {
  const raw = `
    <p>说明</p>
    <table>
      <tr><th>考场</th><th>教室</th></tr>
      <tr><td>1</td><td>I-101</td></tr>
    </table>
    <ul><li>带身份证</li><li>提前到场</li></ul>
    <p>看图：<img src="https://jwc.njust.edu.cn/_upload/x.png" alt="座位图" /></p>`;

  const safe = sanitizeContentHtml(raw, 'https://jwc.njust.edu.cn/');
  const text = htmlToText(safe);
  assert.match(text, /考场 \| 教室/);
  assert.match(text, /1 \| I-101/);
  assert.match(text, /- 带身份证/);
  assert.match(text, /- 提前到场/);
  assert.match(text, /\[图片：座位图\]/);
});

test('清洗正文 HTML 时只保留安全的 PDF 内嵌占位属性', () => {
  const safe = sanitizeContentHtml(
    '<p><span data-jwc-pdf-url="/_upload/article/files/a.pdf" data-jwc-pdf-title="A" onclick="evil()">占位</span></p>',
    'https://jwc.njust.edu.cn/',
  );
  assert.match(
    safe,
    /<span data-jwc-pdf-url="https:\/\/jwc\.njust\.edu\.cn\/_upload\/article\/files\/a\.pdf" data-jwc-pdf-title="A">/,
  );
  assert.ok(!/onclick/i.test(safe));
  const bad = sanitizeContentHtml(
    '<span data-jwc-pdf-url="javascript:alert(1)" data-jwc-pdf-title="bad"></span>',
    'https://jwc.njust.edu.cn/',
  );
  assert.ok(!/data-jwc-pdf-url|javascript:/i.test(bad));
});
