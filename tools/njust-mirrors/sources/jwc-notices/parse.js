'use strict';

const cheerio = require('cheerio');

const { sanitizeContentHtml, htmlToText } = require('../../lib/content');

const BASE_URL = 'https://jwc.njust.edu.cn';
const DATE_RE = /\d{4}-\d{2}-\d{2}/;
const ART_RE = /\/c(\d+)a(\d+)\/page\.htm/;
const ATTACH_EXTS = [
  '.doc', '.docx', '.pdf', '.xls', '.xlsx', '.ppt', '.pptx',
  '.zip', '.rar', '.7z', '.txt', '.jpg', '.jpeg', '.png',
];

function cleanText(raw) {
  return String(raw == null ? '' : raw)
    .replace(/\u00a0/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function cleanMultiline(raw) {
  return String(raw == null ? '' : raw)
    .replace(/\u00a0/g, ' ')
    .replace(/[ \t\r\f\v]+/g, ' ')
    .replace(/\n\s*\n+/g, '\n')
    .trim();
}

function parseMeta(metaText) {
  // 原始 HTML 的字段之间是换行/缩进，先压成单行，避免懒匹配被换行截断。
  const normalized = String(metaText || '').replace(/\s+/g, ' ').trim();
  // 「浏览次数」参与切分但后续丢弃：它由页面脚本后填，纯 HTTP 只拿到占位值。
  const labels = ['发布部门', '发布者', '发布时间', '作者', '审核人', '编辑', '浏览次数'];
  const pattern = new RegExp(
    `(${labels.join('|')})\\s*[：:]\\s*(.*?)(?=(?:${labels.join('|')})\\s*[：:]|$)`,
    'g',
  );
  const result = {};
  for (const match of normalized.matchAll(pattern)) {
    if (match[1] === '浏览次数') continue;
    const value = cleanText(match[2]);
    if (value) result[match[1]] = value;
  }
  return result;
}

function parsePaging($) {
  const info = { total: null, per_page: null, total_pages: null };
  const box = $('.wp_paging').first();
  if (!box.length) return info;
  const totalText = box.find('.all_count em').first().text().trim();
  if (/^\d+$/.test(totalText)) info.total = parseInt(totalText, 10);
  const perText = box.find('.per_page em').first().text().trim();
  if (/^\d+$/.test(perText)) info.per_page = parseInt(perText, 10);
  const match = box.text().match(/页码\s*\d+\s*\/\s*(\d+)/);
  if (match) {
    info.total_pages = parseInt(match[1], 10);
  } else if (info.total && info.per_page) {
    info.total_pages = Math.ceil(info.total / info.per_page);
  }
  return info;
}

/**
 * 解析列表页。
 * @param {string} html
 * @param {{baseUrl?: string, colKey?: string, columnId?: string}} [options]
 */
function parseList(html, { baseUrl = BASE_URL, colKey = null, columnId = null } = {}) {
  const $ = cheerio.load(html);
  const paging = parsePaging($);
  const scoped = $('#wp_news_w3 table#newslist').first();
  const table = scoped.length ? scoped : $('table#newslist').first();
  const items = [];
  table.find('tr').each((_, tr) => {
    const row = $(tr);
    const anchor = row.find('td.llink a[href]').first().length
      ? row.find('td.llink a[href]').first()
      : row.find('a[href]').first();
    if (!anchor.length) return;
    const href = anchor.attr('href') || '';
    if (!href) return;
    const rowText = row.text().replace(/\s+/g, ' ');
    const dm = rowText.match(DATE_RE);
    if (!dm) return;

    let url;
    try {
      url = new URL(href, `${baseUrl}/`).toString();
    } catch (_) {
      return;
    }
    let id = null;
    let colId = columnId;
    let redirect = false;
    const am = url.match(ART_RE);
    if (am) {
      id = am[2];
      colId = am[1];
    } else {
      // 学院动态等栏目用 /_redirect?siteId=45&columnId=1219&articleId=... 跳转外站。
      let target;
      try {
        target = new URL(url);
      } catch (_) {
        return;
      }
      const isRedirect =
        target.pathname === '/_redirect' || target.pathname.endsWith('/_redirect');
      if (!isRedirect) return;
      id = target.searchParams.get('articleId') || null;
      colId = target.searchParams.get('columnId') || columnId;
      redirect = true;
    }

    items.push({
      id,
      column_id: colId,
      column: colKey,
      columns: colKey ? [colKey] : [],
      title: cleanText(anchor.attr('title') || anchor.text()),
      url,
      date: dm[0],
      redirect,
    });
  });
  return { items, paging };
}

function contentToText(html) {
  return htmlToText(sanitizeContentHtml(html, `${BASE_URL}/`));
}

function pdfNameFromUrl(rawUrl) {
  try {
    const pathname = new URL(rawUrl).pathname;
    const last = pathname.split('/').pop() || '';
    return cleanText(decodeURIComponent(last));
  } catch (_) {
    return '';
  }
}

function looksLikePdfUrl(rawUrl) {
  try {
    return new URL(rawUrl).pathname.toLowerCase().endsWith('.pdf');
  } catch (_) {
    return false;
  }
}

function makePdfMarker($, rawUrl, rawTitle, baseUrl) {
  let url;
  try {
    url = new URL(rawUrl, `${baseUrl}/`).toString();
  } catch (_) {
    return null;
  }
  if (!/^https?:/i.test(url)) return null;
  const title = cleanText(rawTitle) || pdfNameFromUrl(url);
  return $('<span></span>')
    .attr('data-jwc-pdf-url', url)
    .attr('data-jwc-pdf-title', title);
}

/**
 * 解析详情页。
 * @param {string} html
 * @param {{baseUrl?: string}} [options]
 */
function parseDetail(html, { baseUrl = BASE_URL } = {}) {
  const $ = cheerio.load(html);
  const title =
    cleanText($('.Article_Title').first().text()) ||
    cleanText($('h1.atitle').first().text());
  const dateSource =
    $('.Article_PublishDate').first().text() || $('.posttime').first().text() || '';
  const dm = dateSource.match(DATE_RE);
  const meta = parseMeta(cleanText($('.postmeta').first().text()));
  const summary = cleanText($('meta[name="description"]').attr('content') || '');

  const contentEl = $('.wp_articlecontent').first();
  let contentRoot = contentEl;
  if (!contentEl.length || (!contentEl.text().trim() && !(contentEl.html() || '').trim())) {
    // 纯 PDF 通知的正文占位在 .Article_Content（大写 C）里。
    const alt = $('.Article_Content').first();
    if (alt.length) contentRoot = alt;
  }

  // 先按原始内容识别附件（含 PDF 播放器），再为正文生成安全的 PDF 占位标记。
  const attachments = [];
  const seen = new Set();
  const pushAttachment = (rawHref, rawName) => {
    const href = String(rawHref || '').trim();
    if (!href || href.startsWith('javascript:')) return;
    let absUrl;
    try {
      absUrl = new URL(href, `${baseUrl}/`).toString();
    } catch (_) {
      return;
    }
    if (!/^https?:/i.test(absUrl)) return;
    let pathname = '';
    try {
      pathname = new URL(absUrl).pathname;
    } catch (_) {
      return;
    }
    const lower = pathname.toLowerCase();
    const isFile =
      absUrl.includes('/_upload/article/files/') ||
      ATTACH_EXTS.some((ext) => lower.endsWith(ext));
    if (!isFile || seen.has(absUrl)) return;
    seen.add(absUrl);
    let name = cleanText(rawName);
    if (!name) {
      try {
        name = decodeURIComponent(pathname.split('/').pop() || '');
      } catch (_) {
        name = pathname.split('/').pop() || '';
      }
    }
    attachments.push({ name, url: absUrl });
  };

  $('.wp_articlecontent, .Article_Content').find('a[href]').each((_, a) => {
    pushAttachment($(a).attr('href'), $(a).text());
  });
  // 正文是 PDF 播放器（sudyplayer 的 span）时，地址在 pdfsrc 属性里。
  $('.wp_pdf_player[pdfsrc], [sudyplayer="wp_pdf_player"][pdfsrc]').each((_, el) => {
    const holder = $(el);
    const label = holder.attr('sudyfile-attr') || '';
    const nameMatch = label.match(/['"]title['"]\s*:\s*['"]([^'"]*)['"]/);
    pushAttachment(holder.attr('pdfsrc'), nameMatch ? nameMatch[1] : '');
  });
  // 兼容 iframe 播放器：地址在 file 参数里。
  $('iframe[src]').each((_, frame) => {
    const src = $(frame).attr('src') || '';
    try {
      const frameUrl = new URL(src, `${baseUrl}/`);
      const fileParam = frameUrl.searchParams.get('file');
      if (fileParam) {
        pushAttachment(fileParam, '');
      } else if (frameUrl.pathname.includes('/_upload/article/files/')) {
        pushAttachment(src, '');
      }
    } catch (_) {
      // 忽略坏地址。
    }
  });

  // 将正文里的 PDF 播放器替换为可被 App 识别的安全占位符；保留其在正文中的
  // 原始顺序，但不保留源站脚本、iframe 或 pdf.js。
  contentRoot
    .find('.wp_pdf_player[pdfsrc], [sudyplayer="wp_pdf_player"][pdfsrc]')
    .each((_, el) => {
      const holder = $(el);
      const label = holder.attr('sudyfile-attr') || '';
      const nameMatch = label.match(/['"]title['"]\s*:\s*['"]([^'"]*)['"]/);
      const marker = makePdfMarker(
        $,
        holder.attr('pdfsrc'),
        nameMatch ? nameMatch[1] : '',
        baseUrl,
      );
      if (marker) holder.replaceWith(marker);
    });
  contentRoot.find('iframe[src]').each((_, frame) => {
    const holder = $(frame);
    const src = holder.attr('src') || '';
    try {
      const frameUrl = new URL(src, `${baseUrl}/`);
      const fileParam = frameUrl.searchParams.get('file');
      const rawPdf = fileParam || frameUrl.href;
      const absPdf = fileParam
        ? new URL(fileParam, `${baseUrl}/`).toString()
        : frameUrl.toString();
      if (!looksLikePdfUrl(absPdf)) return;
      const marker = makePdfMarker(
        $,
        rawPdf,
        holder.attr('title') || pdfNameFromUrl(absPdf),
        baseUrl,
      );
      if (marker) holder.replaceWith(marker);
    } catch (_) {
      // 忽略坏地址。
    }
  });

  // 保留表格/列表/图片结构与安全 PDF 占位；链接、图片地址补成绝对地址并去掉危险标签。
  const contentRaw = contentRoot.length ? contentRoot.html() || '' : '';
  const contentHtml = sanitizeContentHtml(contentRaw, `${baseUrl}/`);
  const contentText = htmlToText(contentHtml);

  return {
    title: title || null,
    published_at: dm ? dm[0] : null,
    meta,
    summary,
    content_text: contentText,
    content_html: contentHtml,
    attachments,
  };
}

module.exports = {
  BASE_URL,
  parseList,
  parseDetail,
  parseMeta,
  parsePaging,
  cleanText,
  cleanMultiline,
  contentToText,
};
