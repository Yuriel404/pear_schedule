/* ==========================================================================
   公共工具：DOM、请求、时间格式化、轻量 Markdown、Toast
   ========================================================================== */

export const el = (sel, attrs = null, children = []) => {
  if (typeof sel === "string" && sel.startsWith("#") && attrs === null) {
    return document.querySelector(sel);
  }
  const node = document.createElement(sel);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k === "class") node.className = v;
    else if (k === "text") node.textContent = v;
    else if (k === "html") node.innerHTML = v;
    else if (k === "style") node.setAttribute("style", v);
    else if (k.startsWith("on") && typeof v === "function") node[k] = v;
    else node.setAttribute(k, v);
  }
  (Array.isArray(children) ? children : [children])
    .filter(Boolean)
    .forEach((c) => node.appendChild(typeof c === "string" ? document.createTextNode(c) : c));
  return node;
};

export const $ = (sel, root = document) => root.querySelector(sel);
export const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

export const esc = (s) =>
  String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");

export function fmtTime(ts) {
  if (!ts) return "—";
  const d = new Date(Number(ts));
  if (Number.isNaN(d.getTime())) return "—";
  const pad = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export function fmtRelative(ts) {
  if (!ts) return "—";
  const diff = Date.now() - Number(ts);
  if (diff < 60_000) return "刚刚";
  if (diff < 3_600_000) return `${Math.floor(diff / 60_000)} 分钟前`;
  if (diff < 86_400_000) return `${Math.floor(diff / 3_600_000)} 小时前`;
  if (diff < 30 * 86_400_000) return `${Math.floor(diff / 86_400_000)} 天前`;
  return fmtTime(ts);
}

/* --------------------------- 请求封装 --------------------------- */

let authToken = null;
export const setToken = (t) => { authToken = t; };
export const getToken = () => authToken;

/** 带超时的 fetch：避免网络/存储异常时请求永久挂起，界面卡在「保存中…」 */
export async function fetchWithTimeout(url, options = {}, timeout = 20000) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeout);
  try {
    return await fetch(url, { ...options, signal: ctrl.signal });
  } catch (e) {
    if (e.name === "AbortError") throw new Error(`请求超时（${timeout / 1000}s），请稍后重试`);
    throw new Error("网络异常：" + e.message);
  } finally {
    clearTimeout(timer);
  }
}

export async function api(path, { method = "GET", body, silent = false, timeout = 20000 } = {}) {
  const headers = {};
  if (body !== undefined) headers["Content-Type"] = "application/json";
  if (authToken) headers["Authorization"] = "Bearer " + authToken;

  let res;
  try {
    res = await fetchWithTimeout(
      path,
      {
        method,
        headers,
        body: body === undefined ? undefined : JSON.stringify(body),
      },
      timeout
    );
  } catch (e) {
    if (!silent) throw e;
    return { ok: false, error: e.message, status: 0 };
  }

  let data = null;
  try {
    data = await res.json();
  } catch {
    data = null;
  }

  if (!res.ok) {
    const err = new Error((data && (data.message || data.error)) || `HTTP ${res.status}`);
    err.status = res.status;
    err.data = data;
    if (!silent) throw err;
    return { ok: false, error: err.message, status: res.status };
  }
  return data;
}

/* --------------------------- Toast --------------------------- */

let toastBox = null;
export function toast(msg, kind = "") {
  if (!toastBox) {
    toastBox = el("div", { class: "toasts" });
    document.body.appendChild(toastBox);
  }
  const node = el("div", { class: "toast " + kind, text: msg });
  toastBox.appendChild(node);
  setTimeout(() => {
    node.style.transition = "opacity .25s, transform .25s";
    node.style.opacity = "0";
    node.style.transform = "translateY(6px)";
    setTimeout(() => node.remove(), 260);
  }, 2400);
}

/* --------------------------- 轻量 Markdown --------------------------- */
/* 先转义再渲染，避免 XSS；只支持常用的少量语法 */

export function md(src) {
  if (!src) return "";
  let s = esc(src).replace(/\r\n/g, "\n");

  // 代码块
  const blocks = [];
  s = s.replace(/```([\s\S]*?)```/g, (_, code) => {
    blocks.push(`<pre><code>${code.replace(/^\n+|\n+$/g, "")}</code></pre>`);
    return `\u0000CODE${blocks.length - 1}\u0000`;
  });

  // 行内代码
  s = s.replace(/`([^`\n]+)`/g, "<code>$1</code>");
  // 图片 / 链接
  s = s.replace(/!\[([^\]]*)\]\((https?:[^)\s]+)\)/g, '<img src="$2" alt="$1">');
  s = s.replace(/\[([^\]]+)\]\((https?:[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');
  // 粗体 / 斜体
  s = s.replace(/\*\*([^*\n]+)\*\*/g, "<strong>$1</strong>");
  s = s.replace(/(^|[^*])\*([^*\n]+)\*/g, "$1<em>$2</em>");

  const lines = s.split("\n");
  const out = [];
  let list = null;

  const closeList = () => {
    if (list) { out.push(`</${list}>`); list = null; }
  };

  for (const raw of lines) {
    const line = raw.trimEnd();

    if (/^\u0000CODE\d+\u0000$/.test(line.trim())) {
      closeList();
      out.push(line.trim());
      continue;
    }
    if (!line.trim()) { closeList(); continue; }

    const h = line.match(/^(#{1,4})\s+(.*)$/);
    if (h) {
      closeList();
      const lv = Math.min(h[1].length + 1, 4);
      out.push(`<h${lv}>${h[2]}</h${lv}>`);
      continue;
    }
    if (/^(---|\*\*\*|___)\s*$/.test(line)) { closeList(); out.push("<hr>"); continue; }

    const quote = line.match(/^>\s?(.*)$/);
    if (quote) { closeList(); out.push(`<blockquote>${quote[1]}</blockquote>`); continue; }

    const ul = line.match(/^[-*+]\s+(.*)$/);
    if (ul) {
      if (list !== "ul") { closeList(); out.push("<ul>"); list = "ul"; }
      out.push(`<li>${ul[1]}</li>`);
      continue;
    }
    const ol = line.match(/^\d+[.)]\s+(.*)$/);
    if (ol) {
      if (list !== "ol") { closeList(); out.push("<ol>"); list = "ol"; }
      out.push(`<li>${ol[1]}</li>`);
      continue;
    }

    closeList();
    out.push(`<p>${line}</p>`);
  }
  closeList();

  let html = out.join("\n");
  html = html.replace(/\u0000CODE(\d+)\u0000/g, (_, i) => blocks[Number(i)]);
  return html;
}

/* --------------------------- 其他 --------------------------- */

export async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    const ok = document.execCommand("copy");
    ta.remove();
    return ok;
  }
}

export const STATUS_TEXT = { published: "已发布", draft: "草稿", archived: "已归档" };
export const ROLE_TEXT = { superadmin: "超级管理员", editor: "编辑", viewer: "只读" };
