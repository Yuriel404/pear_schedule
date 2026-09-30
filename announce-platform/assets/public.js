/* ==========================================================================
   公开展示页
   数据来源 = 交付给外部的同一份 JSON 链接（/api/data/*.json）
   ========================================================================== */

import { api, el, esc, fmtTime, md, toast, fetchWithTimeout } from "./shared.js";

const ANNOUNCEMENTS_URL = "/api/data/announcements.json";
const CONTENTS_URL = "/api/data/contents.json";

const state = {
  settings: { name: "公告中心", subtitle: "", description: "", footer: "", refreshInterval: 60 },
  announcements: [],
  contents: [],
  filter: { q: "", category: "all" },
  tab: "announcements",
  lastSync: null,
  timer: null,
  countdown: 0,
  loading: false,
  failed: null,
};

/* ------------------------------ 数据 ------------------------------ */

async function bootstrap() {
  const s = await api("/api/settings").catch(() => null);
  if (s && s.settings) state.settings = { ...state.settings, ...s.settings };
  applySettings();
  await refresh(true);
  scheduleRefresh();
}

function applySettings() {
  const s = state.settings;
  document.title = `${s.name}${s.subtitle ? " · " + s.subtitle : ""}`;
  el("#brand-title").textContent = s.name;
  el("#brand-sub").textContent = s.subtitle || "公告与内容数据源";
  el("#hero-title").textContent = s.name;
  el("#hero-desc").textContent = s.description || "";
  el("#footer-text").textContent = s.footer || "";
  el("#announcements-link").href = ANNOUNCEMENTS_URL;
  el("#contents-link").href = CONTENTS_URL;
}

async function refresh(silent) {
  if (state.loading) return;
  state.loading = true;
  if (!silent) el("#refresh-btn").disabled = true;
  try {
    const [a, c] = await Promise.all([
      fetchWithTimeout(ANNOUNCEMENTS_URL, { cache: "no-store" }).then((r) => r.json()),
      fetchWithTimeout(CONTENTS_URL, { cache: "no-store" }).then((r) => r.json()),
    ]);
    state.announcements = Array.isArray(a.items) ? a.items : [];
    state.contents = Array.isArray(c.items) ? c.items : [];
    state.lastSync = new Date();
    state.countdown = state.settings.refreshInterval;
    state.failed = null;
    render();
  } catch (e) {
    // 失败必须让用户看见：静默处理会让页面永远停在「正在同步…」
    state.failed = e.message;
    renderSyncInfo();
    if (!state.lastSync) renderFailure(e.message);
    if (!silent) toast("数据加载失败：" + e.message, "err");
  } finally {
    state.loading = false;
    el("#refresh-btn").disabled = false;
  }
}

function renderFailure(message) {
  const box = el("#announcements");
  box.innerHTML = "";
  box.appendChild(
    el("div", { class: "empty" }, [
      el("div", { class: "empty-icon", text: "⚠" }),
      el("div", { text: "数据加载失败" }),
      el("div", { style: "font-size:13px;margin-top:6px", text: message }),
      el("button", {
        class: "btn btn-sm", style: "margin-top:12px", text: "重试",
        onclick: () => refresh(false),
      }),
    ])
  );
  el("#contents").innerHTML = "";
  el("#contents").appendChild(
    el("div", { class: "empty", text: "内容加载失败，请重试" })
  );
}

function scheduleRefresh() {
  clearInterval(state.timer);
  state.timer = setInterval(() => {
    state.countdown -= 1;
    renderSyncInfo();
    if (state.countdown <= 0) refresh(true);
  }, 1000);

  // 页面重新可见时立即拉一次，保证「回到页面即最新」
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden) refresh(true);
  });
  window.addEventListener("online", () => refresh(true));
}

function renderSyncInfo() {
  const node = el("#sync-info");
  if (state.failed) {
    node.textContent = "数据加载失败 · 点「刷新」重试";
    node.className = "badge badge-draft";
    return;
  }
  const t = state.lastSync ? state.lastSync.toLocaleTimeString("zh-CN", { hour12: false }) : "—";
  node.className = "badge";
  node.textContent = `更新于 ${t} · ${Math.max(0, state.countdown)}s 后自动刷新`;
}

/* ------------------------------ 渲染 ------------------------------ */

function render() {
  renderSyncInfo();
  renderChips();
  renderAnnouncements();
  renderContents();
  el("#count-announcements").textContent = state.announcements.length;
  el("#count-contents").textContent = state.contents.length;
}

function renderChips() {
  const cats = ["all", ...new Set(state.announcements.map((i) => i.category).filter(Boolean))];
  const box = el("#chips");
  box.innerHTML = "";
  cats.forEach((c) => {
    const b = document.createElement("button");
    b.className = "chip" + (state.filter.category === c ? " active" : "");
    b.textContent = c === "all" ? "全部" : c;
    b.onclick = () => {
      state.filter.category = c;
      renderChips();
      renderAnnouncements();
    };
    box.appendChild(b);
  });
}

function filteredAnnouncements() {
  const q = state.filter.q.trim().toLowerCase();
  return state.announcements.filter((i) => {
    if (state.filter.category !== "all" && i.category !== state.filter.category) return false;
    if (!q) return true;
    return `${i.title} ${i.summary} ${i.body || ""} ${(i.tags || []).join(" ")}`
      .toLowerCase()
      .includes(q);
  });
}

function renderAnnouncements() {
  const box = el("#announcements");
  const items = filteredAnnouncements();

  if (!items.length) {
    box.innerHTML = `<div class="empty"><div class="empty-icon">📭</div><div>没有匹配的公告</div></div>`;
    return;
  }

  box.innerHTML = "";
  items.forEach((item) => {
    box.appendChild(
      el("article", { class: "item" + (item.pinned ? " is-pinned" : "") }, [
        el("div", { class: "row wrap-flex", style: "gap:8px" }, [
          item.pinned ? el("span", { class: "badge badge-pin", text: "置顶" }) : null,
          el("span", { class: "badge badge-brand", text: item.category || "通知" }),
          el("h3", { class: "item-title grow", text: item.title }),
        ]),
        item.summary ? el("p", { class: "item-summary", text: item.summary }) : null,
        el("div", { class: "item-meta" }, [
          el("span", { text: fmtTime(item.publishedAt || item.createdAt) }),
          el("span", { text: "·" }),
          el("span", { text: item.author || "admin" }),
          ...(item.tags || []).slice(0, 3).map((t) =>
            el("span", { class: "badge", text: "#" + t })
          ),
        ]),
      ])
    );
    box.lastChild.onclick = () => openDetail("announcement", item);
  });
}

function renderContents() {
  const box = el("#contents");
  const items = [...state.contents].sort((a, b) => (a.order ?? 0) - (b.order ?? 0));

  if (!items.length) {
    box.innerHTML = `<div class="empty"><div class="empty-icon">📄</div><div>暂无内容条目</div></div>`;
    return;
  }

  box.innerHTML = "";
  items.forEach((item) => {
    const card = el("article", { class: "item" }, [
      el("div", { class: "row wrap-flex", style: "gap:8px" }, [
        el("span", { class: "badge badge-brand", text: item.group || "通用" }),
        el("h3", { class: "item-title grow", text: item.title }),
      ]),
      item.summary ? el("p", { class: "item-summary", text: item.summary }) : null,
      el("div", { class: "item-meta" }, [
        el("span", { text: item.slug ? "/" + item.slug : "" }),
        el("span", { text: fmtTime(item.updatedAt || item.createdAt) }),
      ]),
    ]);
    card.onclick = () => openDetail("content", item);
    box.appendChild(card);
  });
}

/* ------------------------------ 详情 ------------------------------ */

function openDetail(kind, item) {
  const isAnnouncement = kind === "announcement";
  const overlay = el("div", { class: "overlay" });
  const sheet = el("div", { class: "sheet" });

  sheet.appendChild(
    el("div", { class: "sheet-head" }, [
      el("div", { class: "grow" }, [
        el("div", { class: "row wrap-flex", style: "gap:8px;margin-bottom:6px" }, [
          item.pinned && isAnnouncement ? el("span", { class: "badge badge-pin", text: "置顶" }) : null,
          el("span", { class: "badge badge-brand", text: isAnnouncement ? item.category || "通知" : item.group || "通用" }),
        ]),
        el("h3", { text: item.title }),
        el("div", { class: "item-meta" }, [
          el("span", { text: fmtTime(item.publishedAt || item.updatedAt || item.createdAt) }),
          el("span", { text: "·" }),
          el("span", { text: item.author || "admin" }),
        ]),
      ]),
      el("button", { class: "btn btn-ghost btn-sm", text: "✕", onclick: close }),
    ])
  );

  const body = el("div", { class: "sheet-body" });
  const article = el("div", { class: "article" });
  article.innerHTML = md(item.body || item.summary || "（暂无正文）");

  if (item.cover) {
    const img = el("img", { src: item.cover, alt: item.title, style: "margin-bottom:14px" });
    body.appendChild(img);
  }
  body.appendChild(article);
  if ((item.tags || []).length) {
    body.appendChild(
      el("div", { class: "row wrap-flex", style: "margin-top:18px;gap:7px" },
        item.tags.map((t) => el("span", { class: "badge", text: "#" + t })))
    );
  }
  sheet.appendChild(body);
  overlay.appendChild(sheet);

  function close() {
    overlay.remove();
    history.replaceState(null, "", location.pathname);
  }
  overlay.onclick = (e) => { if (e.target === overlay) close(); };
  document.addEventListener("keydown", function onKey(e) {
    if (e.key === "Escape") { close(); document.removeEventListener("keydown", onKey); }
  });

  document.body.appendChild(overlay);
  body.scrollTop = 0;
}

/* ------------------------------ 启动 ------------------------------ */

el("#refresh-btn").onclick = () => refresh(false).then(() => toast("已刷新", "ok"));
el("#search").oninput = (e) => {
  state.filter.q = e.target.value;
  renderAnnouncements();
};

bootstrap().catch((e) => toast("初始化失败：" + e.message, "err"));
