/**
 * 公告发布与内容更新平台 —— 后端 API
 *
 * 平台约定：
 *  - EdgeOne Makers 没有数据库，所有数据以 Blob 键值方式持久化。
 *  - 每个 store 必须用 { consistency: "strong" }，否则会出现「刚写入读不到」的脏读。
 *  - 本文件是框架型（Express）函数，路径 [[default]].js 对应 /api/*，必须 export default app。
 */
import express from "express";
import crypto from "node:crypto";
import { getStore } from "@edgeone/pages-blob";

const app = express();
app.disable("x-powered-by");
app.use(express.json({ limit: "1mb" }));

/* ------------------------------------------------------------------ *
 * 常量与数据模型
 * ------------------------------------------------------------------ */

const STORE_NAME = "announce-platform";
const SESSION_TTL = 12 * 60 * 60 * 1000; // 12 小时
const ROLE_RANK = { viewer: 1, editor: 2, superadmin: 3 };
const DEFAULT_ADMIN = "admin";
const DEFAULT_ADMIN_PASSWORD = "admin@123456";
const SCHEMA = {
  announcements: "announce-platform/announcements@1",
  contents: "announce-platform/contents@1",
  index: "announce-platform/index@1",
};

/**
 * Blob 键位设计（键前缀即表结构）：
 *   users/<username>.json           管理员账号
 *   sessions/<token>.json           登录会话
 *   announcements/<id>.json         公告
 *   contents/<id>.json              内容条目
 *   settings/site.json              站点设置
 *   snapshot/<kind>.json            手动发布的 JSON 快照
 *   meta/status.json                全局变更/发布状态
 */

let _store = null;
function db() {
  if (!_store) _store = getStore({ name: STORE_NAME, consistency: "strong" });
  return _store;
}

/* ------------------------------------------------------------------ *
 * 通用工具
 * ------------------------------------------------------------------ */

const now = () => Date.now();
const uid = () => `${now().toString(36)}${crypto.randomBytes(4).toString("hex")}`;

const str = (v, max = 2000) =>
  v === null || v === undefined ? "" : String(v).slice(0, max);
const arr = (v) => {
  if (Array.isArray(v)) return v.map((x) => String(x).trim()).filter(Boolean);
  if (typeof v === "string" && v.trim())
    return v.split(/[,，\s]+/).map((x) => x.trim()).filter(Boolean);
  return [];
};
const bool = (v) => v === true || v === "true" || v === 1 || v === "1";
const num = (v) => {
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
};

function hashPassword(password, salt) {
  return crypto.scryptSync(String(password), salt, 32).toString("hex");
}
function safeEqual(a, b) {
  const ba = Buffer.from(String(a));
  const bb = Buffer.from(String(b));
  if (ba.length !== bb.length) return false;
  return crypto.timingSafeEqual(ba, bb);
}

const ah = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

/**
 * 判断 If-None-Match 是否命中当前 ETag。
 * 宽容处理：忽略 W/ 弱标记、两侧引号、多值列表与 *。
 */
function etagMatches(headerValue, etag) {
  if (!headerValue) return false;
  const normalize = (s) => String(s).trim().replace(/^W\//i, "").replace(/^"|"$/g, "");
  const target = normalize(etag);
  return String(headerValue)
    .split(",")
    .some((v) => {
      const cur = v.trim();
      return cur === "*" || normalize(cur) === target;
    });
}

/** 带 ETag / CORS 的 JSON 输出，供外部以链接方式取数 */
function sendJson(req, res, payload, opts = {}) {
  const { maxAge = 0, status = 200, cors = false } = opts;
  const body = JSON.stringify(payload, null, 2);
  const etag = `W/"${crypto.createHash("sha1").update(body).digest("hex").slice(0, 32)}"`;

  if (cors) {
    res.set("Access-Control-Allow-Origin", "*");
    res.set("Access-Control-Allow-Methods", "GET, OPTIONS");
    res.set("Access-Control-Allow-Headers", "Content-Type, If-None-Match");
    res.set("Access-Control-Expose-Headers", "ETag, X-Data-Version");
  }
  res.set("ETag", etag);
  res.set("X-Data-Version", String((payload && payload.version) || ""));
  res.set(
    "Cache-Control",
    maxAge > 0 ? `public, max-age=${maxAge}, s-maxage=${maxAge}` : "no-store, must-revalidate"
  );

  if (etagMatches(req.get("if-none-match"), etag)) return res.status(304).end();
  res.status(status).set("Content-Type", "application/json; charset=utf-8").send(body);
}

/* ------------------------------------------------------------------ *
 * Blob 读写封装
 * ------------------------------------------------------------------ */

async function listAll(prefix) {
  const s = db();
  const { blobs } = await s.list({ prefix });
  const items = await Promise.all(blobs.map((b) => s.get(b.key, { type: "json" })));
  return items.filter(Boolean);
}

async function getJson(key) {
  return db().get(key, { type: "json" });
}
async function putJson(key, value, options) {
  return db().setJSON(key, value, options);
}
async function del(key) {
  return db().delete(key);
}

async function touchStatus(patch = {}) {
  try {
    const prev = (await getJson("meta/status.json")) || {};
    await putJson("meta/status.json", { ...prev, ...patch, lastChangeAt: now() });
  } catch (e) {
    // 状态位只是辅助信息，失败不阻断主流程
  }
}

/* ------------------------------------------------------------------ *
 * 账号与会话
 * ------------------------------------------------------------------ */

let bootstrapReady = false;

/** 首次运行时自动创建超级管理员 */
async function ensureBootstrap() {
  if (bootstrapReady) return;
  const key = `users/${DEFAULT_ADMIN}.json`;
  const existing = await getJson(key);
  if (!existing) {
    const salt = crypto.randomBytes(16).toString("hex");
    await putJson(
      key,
      {
        username: DEFAULT_ADMIN,
        displayName: "超级管理员",
        role: "superadmin",
        salt,
        passHash: hashPassword(DEFAULT_ADMIN_PASSWORD, salt),
        disabled: false,
        mustChangePassword: true,
        createdAt: now(),
        updatedAt: now(),
      },
      { onlyIfNew: true }
    );
  }
  bootstrapReady = true;
}

function readToken(req) {
  const h = req.get("authorization") || "";
  if (h.toLowerCase().startsWith("bearer ")) return h.slice(7).trim();
  const q = req.query.token;
  return typeof q === "string" && q ? q : null;
}

const publicUser = (u) => ({
  username: u.username,
  displayName: u.displayName || u.username,
  role: u.role,
  disabled: !!u.disabled,
  mustChangePassword: !!u.mustChangePassword,
  createdAt: u.createdAt || null,
  updatedAt: u.updatedAt || null,
});

async function resolveUser(req) {
  const token = readToken(req);
  if (!token) return null;
  const sess = await getJson(`sessions/${token}.json`);
  if (!sess) return null;
  if (!sess.expiresAt || sess.expiresAt < now()) {
    await del(`sessions/${token}.json`);
    return null;
  }
  const user = await getJson(`users/${sess.username}.json`);
  if (!user || user.disabled) return null;
  return { ...publicUser(user), token };
}

/** 校验登录态 + 最低角色，失败时已写好响应 */
async function requireAuth(req, res, minRole) {
  await ensureBootstrap();
  const user = await resolveUser(req);
  if (!user) {
    res.status(401).json({ ok: false, error: "unauthorized", message: "请先登录" });
    return null;
  }
  if (minRole && ROLE_RANK[user.role] < ROLE_RANK[minRole]) {
    res.status(403).json({ ok: false, error: "forbidden", message: `需要 ${minRole} 及以上权限` });
    return null;
  }
  return user;
}

/* ------------------------------------------------------------------ *
 * 数据规整与排序
 * ------------------------------------------------------------------ */

const STATUSES = ["draft", "published", "archived"];
const PUBLISHED = "published";

function normalizeAnnouncement(input, prev, user) {
  const t = now();
  const base = prev || {};
  const status = STATUSES.includes(input.status) ? input.status : base.status || PUBLISHED;
  const item = {
    id: base.id || uid(),
    title: str(input.title ?? base.title, 160),
    summary: str(input.summary ?? base.summary, 400),
    body: str(input.body ?? base.body, 40000),
    category: str(input.category ?? base.category, 40) || "通知",
    cover: str(input.cover ?? base.cover, 600),
    tags: arr(input.tags ?? base.tags).slice(0, 8),
    pinned: bool(input.pinned ?? base.pinned),
    status,
    author: base.author || user.username,
    createdAt: base.createdAt || t,
    updatedAt: t,
  };
  let publishedAt = num(input.publishedAt ?? base.publishedAt);
  if (status === PUBLISHED && !publishedAt) publishedAt = t;
  if (status !== PUBLISHED) publishedAt = null;
  item.publishedAt = publishedAt;
  return item;
}

function normalizeContent(input, prev, user) {
  const t = now();
  const base = prev || {};
  const status = STATUSES.includes(input.status) ? input.status : base.status || PUBLISHED;
  const item = {
    id: base.id || uid(),
    title: str(input.title ?? base.title, 160),
    slug: str(input.slug ?? base.slug, 80) || base.slug || "",
    summary: str(input.summary ?? base.summary, 400),
    body: str(input.body ?? base.body, 40000),
    group: str(input.group ?? base.group, 40) || "通用",
    tags: arr(input.tags ?? base.tags).slice(0, 8),
    order: num(input.order ?? base.order) ?? 0,
    status,
    author: base.author || user.username,
    createdAt: base.createdAt || t,
    updatedAt: t,
  };
  let publishedAt = num(input.publishedAt ?? base.publishedAt);
  if (status === PUBLISHED && !publishedAt) publishedAt = t;
  if (status !== PUBLISHED) publishedAt = null;
  item.publishedAt = publishedAt;
  return item;
}

const isPublicItem = (i) => i.status === PUBLISHED;

const byPinnedThenTime = (a, b) => {
  if (!!b.pinned !== !!a.pinned) return (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0);
  return (b.publishedAt || b.createdAt || 0) - (a.publishedAt || a.createdAt || 0);
};
const byOrderThenTime = (a, b) => {
  const oa = num(a.order) ?? 0;
  const ob = num(b.order) ?? 0;
  if (oa !== ob) return oa - ob;
  return (b.updatedAt || b.createdAt || 0) - (a.updatedAt || a.createdAt || 0);
};

const listView = (i) => ({
  id: i.id,
  title: i.title,
  summary: i.summary,
  category: i.category,
  group: i.group,
  slug: i.slug,
  cover: i.cover,
  tags: i.tags,
  pinned: !!i.pinned,
  order: i.order ?? 0,
  status: i.status,
  author: i.author,
  createdAt: i.createdAt,
  updatedAt: i.updatedAt,
  publishedAt: i.publishedAt,
});

function datasetVersion(items) {
  const t = items.reduce((m, i) => Math.max(m, i.updatedAt || i.createdAt || 0), 0);
  return new Date(t || 0).toISOString();
}

/* ------------------------------------------------------------------ *
 * 站点设置
 * ------------------------------------------------------------------ */

const DEFAULT_SETTINGS = {
  name: "公告中心",
  subtitle: "公告发布与内容更新平台",
  description: "由 EdgeOne Makers 托管的公告与内容数据源。",
  footer: "Powered by EdgeOne Makers",
  categories: ["通知", "教务", "活动", "系统"],
  groups: ["通用", "帮助中心", "服务条款", "关于我们"],
  refreshInterval: 60,
  announcementLimit: 50,
};

async function loadSettings() {
  const saved = await getJson("settings/site.json");
  return {
    ...DEFAULT_SETTINGS,
    ...(saved || {}),
    categories: arr((saved && saved.categories) || DEFAULT_SETTINGS.categories),
    groups: arr((saved && saved.groups) || DEFAULT_SETTINGS.groups),
  };
}

/* ------------------------------------------------------------------ *
 * 数据集与快照
 * ------------------------------------------------------------------ */

async function buildDataset(kind, options = {}) {
  const { includeUnpublished = false } = options;
  const prefix = kind === "announcements" ? "announcements/" : "contents/";
  let items = await listAll(prefix);
  if (!includeUnpublished) items = items.filter(isPublicItem);
  items.sort(kind === "announcements" ? byPinnedThenTime : byOrderThenTime);
  return items;
}

async function makeSnapshot(kind) {
  const items = await buildDataset(kind);
  const payload = {
    schema: SCHEMA[kind],
    version: datasetVersion(items),
    generatedAt: new Date().toISOString(),
    source: "snapshot",
    total: items.length,
    items,
  };
  await putJson(`snapshot/${kind}.json`, payload);
  return payload;
}

function absoluteBase(req) {
  const proto = req.get("x-forwarded-proto") || req.protocol || "https";
  const host = req.get("x-forwarded-host") || req.get("host") || "";
  return `${proto}://${host}`;
}

/* ================================================================== *
 * 路由
 * ================================================================== */

app.get(
  "/health",
  ah(async (req, res) => {
    res.json({ ok: true, service: "announce-platform", time: now() });
  })
);

/* ---------------------------- 鉴权 ---------------------------- */

app.post(
  "/auth/login",
  ah(async (req, res) => {
    await ensureBootstrap();
    const { username, password } = req.body || {};
    const key = `users/${str(username, 60).trim()}.json`;
    const user = await getJson(key);
    if (!user || user.disabled) {
      return res.status(401).json({ ok: false, error: "invalid_credentials", message: "账号或密码错误" });
    }
    if (!safeEqual(hashPassword(password, user.salt), user.passHash)) {
      return res.status(401).json({ ok: false, error: "invalid_credentials", message: "账号或密码错误" });
    }
    const token = crypto.randomBytes(24).toString("hex");
    await putJson(`sessions/${token}.json`, {
      token,
      username: user.username,
      role: user.role,
      createdAt: now(),
      expiresAt: now() + SESSION_TTL,
    });
    res.json({ ok: true, token, user: publicUser(user) });
  })
);

app.get(
  "/auth/me",
  ah(async (req, res) => {
    const me = await requireAuth(req, res);
    if (!me) return;
    res.json({ ok: true, user: me });
  })
);

app.post(
  "/auth/logout",
  ah(async (req, res) => {
    const token = readToken(req);
    if (token) await del(`sessions/${token}.json`);
    res.json({ ok: true });
  })
);

app.post(
  "/auth/password",
  ah(async (req, res) => {
    const me = await requireAuth(req, res);
    if (!me) return;
    const { oldPassword, newPassword } = req.body || {};
    if (str(newPassword).length < 6) {
      return res.status(400).json({ ok: false, error: "weak_password", message: "新密码至少 6 位" });
    }
    const key = `users/${me.username}.json`;
    const user = await getJson(key);
    if (!user || !safeEqual(hashPassword(oldPassword, user.salt), user.passHash)) {
      return res.status(400).json({ ok: false, error: "bad_old_password", message: "原密码不正确" });
    }
    const salt = crypto.randomBytes(16).toString("hex");
    await putJson(key, {
      ...user,
      salt,
      passHash: hashPassword(newPassword, salt),
      mustChangePassword: false,
      updatedAt: now(),
    });
    res.json({ ok: true });
  })
);

/* --------------------------- 公告 --------------------------- */

app.get(
  "/announcements",
  ah(async (req, res) => {
    const me = await resolveUser(req);
    const adminScope =
      req.query.scope === "admin" && me && ROLE_RANK[me.role] >= ROLE_RANK.viewer;

    let items = await listAll("announcements/");
    if (adminScope) {
      const st = str(req.query.status, 20);
      if (st && st !== "all") items = items.filter((i) => i.status === st);
    } else {
      items = items.filter(isPublicItem);
    }

    const categories = [...new Set(items.map((i) => i.category).filter(Boolean))].sort();

    const q = str(req.query.q, 100).trim().toLowerCase();
    if (q) {
      items = items.filter((i) =>
        `${i.title} ${i.summary} ${i.body} ${(i.tags || []).join(" ")}`.toLowerCase().includes(q)
      );
    }
    const category = str(req.query.category, 40);
    if (category && category !== "all") items = items.filter((i) => i.category === category);

    items.sort(byPinnedThenTime);

    const total = items.length;
    const pageSize = Math.min(200, Math.max(1, Number(req.query.pageSize) || 50));
    const page = Math.max(1, Number(req.query.page) || 1);
    const all = req.query.all === "1";
    const slice = all ? items : items.slice((page - 1) * pageSize, page * pageSize);

    res.json({
      ok: true,
      total,
      page,
      pageSize,
      categories,
      items: slice.map((i) => (req.query.full === "1" ? i : listView(i))),
    });
  })
);

app.get(
  "/announcements/:id",
  ah(async (req, res) => {
    const me = await resolveUser(req);
    const item = await getJson(`announcements/${str(req.params.id, 80)}.json`);
    const canSeeDraft = me && ROLE_RANK[me.role] >= ROLE_RANK.viewer;
    if (!item || (!isPublicItem(item) && !canSeeDraft)) {
      return res.status(404).json({ ok: false, error: "not_found" });
    }
    res.json({ ok: true, item });
  })
);

app.post(
  "/announcements",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "editor");
    if (!me) return;
    const item = normalizeAnnouncement(req.body || {}, null, me);
    if (!item.title) return res.status(400).json({ ok: false, error: "title_required", message: "标题不能为空" });
    await putJson(`announcements/${item.id}.json`, item);
    await touchStatus({ lastAnnouncementId: item.id });
    res.status(201).json({ ok: true, item });
  })
);

app.put(
  "/announcements/:id",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "editor");
    if (!me) return;
    const key = `announcements/${str(req.params.id, 80)}.json`;
    const prev = await getJson(key);
    if (!prev) return res.status(404).json({ ok: false, error: "not_found" });
    const item = normalizeAnnouncement(req.body || {}, prev, me);
    if (!item.title) return res.status(400).json({ ok: false, error: "title_required", message: "标题不能为空" });
    await putJson(key, item);
    await touchStatus({ lastAnnouncementId: item.id });
    res.json({ ok: true, item });
  })
);

app.delete(
  "/announcements/:id",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "editor");
    if (!me) return;
    await del(`announcements/${str(req.params.id, 80)}.json`);
    await touchStatus({ lastAnnouncementId: null });
    res.json({ ok: true });
  })
);

/* --------------------------- 内容 --------------------------- */

app.get(
  "/contents",
  ah(async (req, res) => {
    const me = await resolveUser(req);
    const adminScope =
      req.query.scope === "admin" && me && ROLE_RANK[me.role] >= ROLE_RANK.viewer;

    let items = await listAll("contents/");
    if (adminScope) {
      const st = str(req.query.status, 20);
      if (st && st !== "all") items = items.filter((i) => i.status === st);
    } else {
      items = items.filter(isPublicItem);
    }

    const groups = [...new Set(items.map((i) => i.group).filter(Boolean))].sort();

    const q = str(req.query.q, 100).trim().toLowerCase();
    if (q) {
      items = items.filter((i) =>
        `${i.title} ${i.summary} ${i.body} ${i.slug} ${(i.tags || []).join(" ")}`
          .toLowerCase()
          .includes(q)
      );
    }
    const group = str(req.query.group, 40);
    if (group && group !== "all") items = items.filter((i) => i.group === group);

    items.sort(byOrderThenTime);

    const total = items.length;
    const pageSize = Math.min(200, Math.max(1, Number(req.query.pageSize) || 50));
    const page = Math.max(1, Number(req.query.page) || 1);
    const all = req.query.all === "1";
    const slice = all ? items : items.slice((page - 1) * pageSize, page * pageSize);

    res.json({
      ok: true,
      total,
      page,
      pageSize,
      groups,
      items: slice.map((i) => (req.query.full === "1" ? i : listView(i))),
    });
  })
);

app.get(
  "/contents/:id",
  ah(async (req, res) => {
    const me = await resolveUser(req);
    const raw = str(req.params.id, 80);
    let item = await getJson(`contents/${raw}.json`);
    if (!item) {
      // 支持用 slug 取内容
      const all = await listAll("contents/");
      item = all.find((i) => i.slug && i.slug === raw) || null;
    }
    const canSeeDraft = me && ROLE_RANK[me.role] >= ROLE_RANK.viewer;
    if (!item || (!isPublicItem(item) && !canSeeDraft)) {
      return res.status(404).json({ ok: false, error: "not_found" });
    }
    res.json({ ok: true, item });
  })
);

app.post(
  "/contents",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "editor");
    if (!me) return;
    const item = normalizeContent(req.body || {}, null, me);
    if (!item.title) return res.status(400).json({ ok: false, error: "title_required", message: "标题不能为空" });
    await putJson(`contents/${item.id}.json`, item);
    await touchStatus({ lastContentId: item.id });
    res.status(201).json({ ok: true, item });
  })
);

app.put(
  "/contents/:id",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "editor");
    if (!me) return;
    const key = `contents/${str(req.params.id, 80)}.json`;
    const prev = await getJson(key);
    if (!prev) return res.status(404).json({ ok: false, error: "not_found" });
    const item = normalizeContent(req.body || {}, prev, me);
    if (!item.title) return res.status(400).json({ ok: false, error: "title_required", message: "标题不能为空" });
    await putJson(key, item);
    await touchStatus({ lastContentId: item.id });
    res.json({ ok: true, item });
  })
);

app.delete(
  "/contents/:id",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "editor");
    if (!me) return;
    await del(`contents/${str(req.params.id, 80)}.json`);
    await touchStatus({ lastContentId: null });
    res.json({ ok: true });
  })
);

/* --------------------------- 用户 --------------------------- */

app.get(
  "/users",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "superadmin");
    if (!me) return;
    const users = (await listAll("users/")).map(publicUser);
    users.sort((a, b) => (a.createdAt || 0) - (b.createdAt || 0));
    res.json({ ok: true, items: users, roles: Object.keys(ROLE_RANK) });
  })
);

app.post(
  "/users",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "superadmin");
    if (!me) return;
    const username = str(req.body && req.body.username, 60).trim();
    const password = str(req.body && req.body.password, 100);
    const role = ROLE_RANK[req.body && req.body.role] ? req.body.role : "editor";
    if (!/^[a-zA-Z0-9_-]{3,60}$/.test(username)) {
      return res.status(400).json({ ok: false, error: "bad_username", message: "账号需为 3-60 位字母/数字/_/-" });
    }
    if (password.length < 6) {
      return res.status(400).json({ ok: false, error: "weak_password", message: "密码至少 6 位" });
    }
    const key = `users/${username}.json`;
    if (await getJson(key)) {
      return res.status(409).json({ ok: false, error: "exists", message: "账号已存在" });
    }
    const salt = crypto.randomBytes(16).toString("hex");
    await putJson(
      key,
      {
        username,
        displayName: str(req.body.displayName, 60) || username,
        role,
        salt,
        passHash: hashPassword(password, salt),
        disabled: false,
        mustChangePassword: true,
        createdAt: now(),
        updatedAt: now(),
      },
      { onlyIfNew: true }
    );
    res.status(201).json({ ok: true });
  })
);

app.put(
  "/users/:username",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "superadmin");
    if (!me) return;
    const username = str(req.params.username, 60);
    const key = `users/${username}.json`;
    const user = await getJson(key);
    if (!user) return res.status(404).json({ ok: false, error: "not_found" });

    const body = req.body || {};
    const next = { ...user, updatedAt: now() };

    if (body.displayName !== undefined) next.displayName = str(body.displayName, 60) || username;
    if (body.role !== undefined && ROLE_RANK[body.role]) next.role = body.role;
    if (body.disabled !== undefined) next.disabled = bool(body.disabled);

    // 防止把最后一个超管降级/停用
    if (username === me.username && (next.role !== "superadmin" || next.disabled)) {
      return res.status(400).json({ ok: false, error: "cannot_lock_self", message: "不能停用或降级当前登录账号" });
    }

    if (body.password) {
      if (String(body.password).length < 6) {
        return res.status(400).json({ ok: false, error: "weak_password", message: "密码至少 6 位" });
      }
      const salt = crypto.randomBytes(16).toString("hex");
      next.salt = salt;
      next.passHash = hashPassword(body.password, salt);
      next.mustChangePassword = true;
    }

    await putJson(key, next);

    // 角色变更或被停用后，立即失效该账号的会话
    if (next.disabled || next.role !== user.role) {
      const sessions = await listAll("sessions/");
      await Promise.all(
        sessions.filter((s) => s.username === username).map((s) => del(`sessions/${s.token}.json`))
      );
    }
    res.json({ ok: true });
  })
);

app.delete(
  "/users/:username",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "superadmin");
    if (!me) return;
    const username = str(req.params.username, 60);
    if (username === me.username) {
      return res.status(400).json({ ok: false, error: "cannot_delete_self", message: "不能删除当前登录账号" });
    }
    const all = (await listAll("users/")).filter((u) => u.role === "superadmin" && !u.disabled);
    const target = await getJson(`users/${username}.json`);
    if (target && target.role === "superadmin" && all.length <= 1) {
      return res.status(400).json({ ok: false, error: "last_superadmin", message: "至少保留一个超级管理员" });
    }
    await del(`users/${username}.json`);
    const sessions = await listAll("sessions/");
    await Promise.all(
      sessions.filter((s) => s.username === username).map((s) => del(`sessions/${s.token}.json`))
    );
    res.json({ ok: true });
  })
);

/* --------------------------- 设置 --------------------------- */

app.get(
  "/settings",
  ah(async (req, res) => {
    res.json({ ok: true, settings: await loadSettings() });
  })
);

app.put(
  "/settings",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "superadmin");
    if (!me) return;
    const prev = await loadSettings();
    const body = req.body || {};
    const next = {
      ...prev,
      name: str(body.name ?? prev.name, 60),
      subtitle: str(body.subtitle ?? prev.subtitle, 120),
      description: str(body.description ?? prev.description, 300),
      footer: str(body.footer ?? prev.footer, 120),
      categories: arr(body.categories ?? prev.categories).slice(0, 20),
      groups: arr(body.groups ?? prev.groups).slice(0, 20),
      refreshInterval: Math.min(3600, Math.max(10, Number(body.refreshInterval ?? prev.refreshInterval) || 60)),
      announcementLimit: Math.min(500, Math.max(1, Number(body.announcementLimit ?? prev.announcementLimit) || 50)),
    };
    await putJson("settings/site.json", next);
    res.json({ ok: true, settings: next });
  })
);

/* --------------------------- 概览 --------------------------- */

app.get(
  "/stats",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "viewer");
    if (!me) return;
    const [announcements, contents, users, status] = await Promise.all([
      listAll("announcements/"),
      listAll("contents/"),
      listAll("users/"),
      getJson("meta/status.json"),
    ]);
    const countBy = (list, key) =>
      list.reduce((acc, i) => ({ ...acc, [i[key]]: (acc[i[key]] || 0) + 1 }), {});
    res.json({
      ok: true,
      stats: {
        announcements: {
          total: announcements.length,
          byStatus: countBy(announcements, "status"),
        },
        contents: {
          total: contents.length,
          byStatus: countBy(contents, "status"),
        },
        users: { total: users.length, byRole: countBy(users, "role") },
        lastChangeAt: (status && status.lastChangeAt) || null,
      },
    });
  })
);

/* --------------------- JSON 数据交付接口 --------------------- */

app.options("/data/*", (req, res) => {
  res
    .set("Access-Control-Allow-Origin", "*")
    .set("Access-Control-Allow-Methods", "GET, OPTIONS")
    .set("Access-Control-Allow-Headers", "Content-Type, If-None-Match")
    .set("Access-Control-Max-Age", "86400")
    .status(204)
    .end();
});

function datasetRoute(kind) {
  app.get(
    `/data/${kind}.json`,
    ah(async (req, res) => {
      const source = req.query.source === "snapshot" ? "snapshot" : "live";
      const freeze = req.query.freeze === "1";
      let payload;

      if (source === "snapshot") {
        payload = await getJson(`snapshot/${kind}.json`);
        if (!payload) payload = await makeSnapshot(kind); // 快照缺失时自动补一份
      } else {
        // 实时响应体必须完全确定：不写入 Date.now() 之类每次都会变化的值，
        // 否则 ETag 每次都不同，304 增量协商永远不会命中。
        const items = await buildDataset(kind);
        payload = {
          schema: SCHEMA[kind],
          version: datasetVersion(items),
          source: freeze ? "snapshot" : "live",
          total: items.length,
          items,
        };
      }

      sendJson(req, res, payload, { maxAge: source === "snapshot" ? 300 : 0, cors: true });
    })
  );
}

datasetRoute("announcements");
datasetRoute("contents");

app.get(
  "/data/index.json",
  ah(async (req, res) => {
    const base = absoluteBase(req);
    const [announcements, contents, settings, status] = await Promise.all([
      buildDataset("announcements"),
      buildDataset("contents"),
      loadSettings(),
      getJson("meta/status.json"),
    ]);
    const version = datasetVersion([...announcements, ...contents]);

    const payload = {
      schema: SCHEMA.index,
      version,
      site: {
        name: settings.name,
        subtitle: settings.subtitle,
        description: settings.description,
        refreshInterval: settings.refreshInterval,
      },
      counts: { announcements: announcements.length, contents: contents.length },
      lastChangeAt: (status && status.lastChangeAt) || null,
      publishVersion: (status && status.publishVersion) || null,
      publishedAt: (status && status.publishedAt) || null,
      files: {
        announcements: "/api/data/announcements.json",
        contents: "/api/data/contents.json",
      },
      absolute: {
        announcements: `${base}/api/data/announcements.json`,
        contents: `${base}/api/data/contents.json`,
        snapshotAnnouncements: `${base}/api/data/announcements.json?source=snapshot`,
        snapshotContents: `${base}/api/data/contents.json?source=snapshot`,
      },
    };
    sendJson(req, res, payload, { maxAge: 0, cors: true });
  })
);

/* --------------------------- 发布 --------------------------- */

app.get(
  "/publish",
  ah(async (req, res) => {
    const [a, c, status] = await Promise.all([
      getJson("snapshot/announcements.json"),
      getJson("snapshot/contents.json"),
      getJson("meta/status.json"),
    ]);
    res.json({
      ok: true,
      publish: {
        publishVersion: (status && status.publishVersion) || null,
        publishedAt: (status && status.publishedAt) || null,
        lastChangeAt: (status && status.lastChangeAt) || null,
        snapshots: {
          announcements: a ? { version: a.version, generatedAt: a.generatedAt, total: a.total } : null,
          contents: c ? { version: c.version, generatedAt: c.generatedAt, total: c.total } : null,
        },
      },
    });
  })
);

app.post(
  "/publish",
  ah(async (req, res) => {
    const me = await requireAuth(req, res, "editor");
    if (!me) return;
    const [a, c] = await Promise.all([makeSnapshot("announcements"), makeSnapshot("contents")]);
    const publishVersion = now();
    await touchStatus({ publishVersion, publishedAt: publishVersion, publishedBy: me.username });

    const base = absoluteBase(req);
    res.json({
      ok: true,
      publishVersion,
      publishedAt: new Date(publishVersion).toISOString(),
      snapshots: {
        announcements: { version: a.version, total: a.total },
        contents: { version: c.version, total: c.total },
      },
      links: {
        liveAnnouncements: `${base}/api/data/announcements.json`,
        liveContents: `${base}/api/data/contents.json`,
        snapshotAnnouncements: `${base}/api/data/announcements.json?source=snapshot`,
        snapshotContents: `${base}/api/data/contents.json?source=snapshot`,
        manifest: `${base}/api/data/index.json`,
      },
    });
  })
);

/* ------------------------------------------------------------------ *
 * 兜底
 * ------------------------------------------------------------------ */

app.use((req, res) => {
  res.status(404).json({ ok: false, error: "not_found", path: req.path });
});

app.use((err, req, res, next) => {
  if (err && err.type === "entity.parse.failed") {
    return res.status(400).json({ ok: false, error: "bad_json", message: "请求体不是合法的 JSON" });
  }
  console.error("[api][error]", (err && err.stack) || err);
  if (!res.headersSent) {
    res.status(500).json({ ok: false, error: "internal_error", message: String((err && err.message) || err) });
  }
});

export default app;
