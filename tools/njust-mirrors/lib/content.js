'use strict';

const cheerio = require('cheerio');

// 正文允许保留的标签；脚本、样式、表单、iframe 等整段丢弃。
const ALLOWED_TAGS = new Set([
  'p', 'br', 'div', 'span', 'strong', 'b', 'em', 'i', 'u', 's', 'del',
  'sub', 'sup', 'mark', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
  'ul', 'ol', 'li', 'blockquote', 'pre', 'code', 'hr',
  'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td', 'caption',
  'colgroup', 'col', 'a', 'img', 'figure', 'figcaption', 'section',
  'article',
]);

const DROP_TAGS = new Set([
  'script', 'style', 'noscript', 'iframe', 'object', 'embed', 'form',
  'input', 'button', 'textarea', 'select', 'option', 'link', 'meta',
  'base', 'template',
]);

const BLOCK_TAGS = new Set([
  'p', 'div', 'section', 'article', 'blockquote', 'pre', 'h1', 'h2', 'h3',
  'h4', 'h5', 'h6', 'ul', 'ol', 'table', 'figure', 'figcaption', 'hr',
]);

function resolveUrl(raw, baseUrl, allowMailto = false) {
  const value = String(raw || '').trim();
  if (!value) return null;
  if (allowMailto && /^mailto:/i.test(value)) return value;
  try {
    const u = new URL(value, baseUrl || undefined);
    if (u.protocol === 'http:' || u.protocol === 'https:') return u.toString();
  } catch (_) {
    // 解析失败按无链接处理。
  }
  return null;
}

function sanitizeChildren($, node, baseUrl) {
  const children = $(node).contents().toArray();
  for (const child of children) {
    if (child.type === 'text') continue;
    if (child.type !== 'tag') {
      $(child).remove();
      continue;
    }
    const tag = String(child.name || '').toLowerCase();
    if (DROP_TAGS.has(tag)) {
      $(child).remove();
      continue;
    }
    if (!ALLOWED_TAGS.has(tag)) {
      // 未知标签保留文字，去掉标签本身。
      sanitizeChildren($, child, baseUrl);
      $(child).replaceWith($(child).contents());
      continue;
    }

    const attribs = child.attribs || {};
    for (const name of Object.keys(attribs)) {
      const lower = name.toLowerCase();
      let keep = false;
      if (lower === 'title') keep = true;
      if (tag === 'a' && lower === 'href') keep = true;
      if (tag === 'img' && (lower === 'src' || lower === 'alt')) keep = true;
      if (
        (tag === 'td' || tag === 'th') &&
        ['colspan', 'rowspan', 'headers', 'scope'].includes(lower)
      ) {
        keep = true;
      }
      if ((tag === 'col' || tag === 'colgroup') && lower === 'span') keep = true;
      if (tag === 'ol' && lower === 'start') keep = true;
      if (
        tag === 'span' &&
        (lower === 'data-jwc-pdf-url' || lower === 'data-jwc-pdf-title')
      ) {
        keep = true;
      }
      if (!keep) delete attribs[name];
    }

    if (tag === 'span') {
      const rawPdfUrl = attribs['data-jwc-pdf-url'];
      if (rawPdfUrl) {
        const resolvedPdf = resolveUrl(rawPdfUrl, baseUrl, false);
        if (resolvedPdf) {
          attribs['data-jwc-pdf-url'] = resolvedPdf;
          if (!attribs['data-jwc-pdf-title']) {
            attribs['data-jwc-pdf-title'] = '';
          }
        } else {
          delete attribs['data-jwc-pdf-url'];
          delete attribs['data-jwc-pdf-title'];
        }
      } else {
        delete attribs['data-jwc-pdf-title'];
      }
    }

    if (tag === 'a') {
      const resolved = resolveUrl(attribs.href, baseUrl, true);
      if (resolved) {
        attribs.href = resolved;
        if (/^https?:/i.test(resolved)) {
          attribs.target = '_blank';
          attribs.rel = 'noopener noreferrer';
        }
      } else {
        delete attribs.href;
      }
    }
    if (tag === 'img') {
      const src = resolveUrl(attribs.src, baseUrl, false);
      if (!src) {
        $(child).remove();
        continue;
      }
      attribs.src = src;
      if (!attribs.alt) attribs.alt = '';
      attribs.loading = 'lazy';
      attribs.referrerpolicy = 'no-referrer';
    }

    sanitizeChildren($, child, baseUrl);
  }
}

/**
 * 清理正文 HTML：去掉脚本、样式、iframe、表单、事件属性与不安全的 URL；
 * 相对链接/图片补成绝对地址；表格的 colspan/rowspan 等结构属性保留。
 */
function sanitizeContentHtml(html, baseUrl) {
  const $ = cheerio.load(
    `<div id="__safe_root__">${String(html == null ? '' : html)}</div>`,
  );
  const root = $('#__safe_root__').get(0);
  if (!root) return '';
  sanitizeChildren($, root, baseUrl);
  return $('#__safe_root__').html() || '';
}

/**
 * 正文转纯文本：
 * - 表格每行输出「单元格 | 单元格」，不是把单元格粘成一串；
 * - 段落/标题/列表换行，li 以 "- " 开头，img 以 [图片：alt] 占位。
 */
function htmlToText(html) {
  const $ = cheerio.load(
    `<div id="__text_root__">${String(html == null ? '' : html)}</div>`,
  );
  const root = $('#__text_root__').get(0);
  if (!root) return '';

  const collapseInline = (s) =>
    s.replace(/\u00a0/g, ' ').replace(/[ \t\r\f\v]+/g, ' ');

  const childrenText = (node) => {
    let out = '';
    for (const child of node.children || []) out += render(child);
    return out;
  };

  const render = (node) => {
    if (node.type === 'text') return collapseInline(node.data || '');
    if (node.type !== 'tag') return '';
    const tag = String(node.name || '').toLowerCase();
    if (tag === 'br' || tag === 'hr') return '\n';
    if (tag === 'img') {
      const alt = node.attribs && node.attribs.alt ? String(node.attribs.alt).trim() : '';
      return alt ? `[图片：${alt}]` : '';
    }
    if (tag === 'td' || tag === 'th') {
      const inner = childrenText(node)
        .replace(/[ \t]*\n+[ \t]*/g, ' ')
        .trim();
      return inner ? `${inner} | ` : '| ';
    }
    if (tag === 'tr') {
      const inner = childrenText(node).replace(/[ \t]*\|[ \t]*$/, '').trimEnd();
      return inner ? `${inner}\n` : '';
    }
    if (tag === 'li') {
      const inner = childrenText(node).trim().replace(/\n+/g, ' ');
      return inner ? `- ${inner}\n` : '';
    }
    if (BLOCK_TAGS.has(tag)) {
      return `\n${childrenText(node)}\n`;
    }
    return childrenText(node);
  };

  let text = render(root);
  text = text.replace(/\u00a0/g, ' ');
  text = text
    .split('\n')
    .map((line) =>
      line
        .replace(/[ \t]+/g, ' ')
        .replace(/^[ \t]+/, '')
        .replace(/[ \t]+$/, ''),
    )
    .join('\n');
  text = text.replace(/\n{3,}/g, '\n\n').trim();
  return text;
}

module.exports = { sanitizeContentHtml, htmlToText, resolveUrl };
