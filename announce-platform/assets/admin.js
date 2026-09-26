/* ==========================================================================
   后台管理台
   ========================================================================== */

import {
  api, el, fmtTime, fmtRelative, toast, setToken, getToken, copyText,
  STATUS_TEXT, ROLE_TEXT,
} from "./shared.js";

const TOKEN_KEY = "ap_token";
const RANK = { viewer: 1, editor: 2, superadmin: 3 };

const state = {
  user: null,
  view: "overview",
  settings: null,
  stats: null,
  publish: null,
  announcements: [],
  contents: [],
  users: [],
  query: { announcements: "", contents: "", status: "all" },
  endpoints: null,
};

const can = (min) => state.user && RANK[state.user.role] >= RANK[min];

/* ============================== 启动 ============================== */

(async function init() {
  const saved = localStorage.getItem(TOKEN_KEY);
  if (saved) {
    setToken(saved);
    try {
      const r = await api("/api/auth/me");
      state.user = r.user;
    } catch {
      setToken(null);
      localStorage.removeItem(TOKEN_KEY);
    }
  }
  render();
})();

function render() {
  const app = el("#app");
  app.innerHTML = "";
  if (!state.user) return renderLogin(app);
  renderShell(app);
}

/* ============================== 登录 ============================== */

function renderLogin(app) {
  const form = el("form", { class: "card card-pad login-card stack" }, [
    el("div", { class: "brand" }, [
      el("div", { class: "brand-mark", text: "公" }),
      el("div", { class: "brand-text" }, [
        el("div", { class: "brand-title", text: "后台管理" }),
        el("div", { class: "brand-sub", text: "公告发布与内容更新平台" }),
      ]),
    ]),
    el("div", { class: "field" }, [
      el("label", { text: "账号" }),
      el("input", { class: "input", name: "username", autocomplete: "username", placeholder: "admin", required: "required" }),
    ]),
    el("div", { class: "field" }, [
      el("label", { text: "密码" }),
      el("input", { class: "input", name: "password", type: "password", autocomplete: "current-password", placeholder: "••••••", required: "required" }),
    ]),
    el("button", { class: "btn btn-primary btn-block", type: "submit", text: "登录" }),
    el("div", { class: "note", text: "首次使用：账号 admin / 密码 admin@123456，登录后请立即修改密码。" }),
  ]);

  form.onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(form);
    const btn = form.querySelector("button[type=submit]");
    btn.disabled = true;
    btn.textContent = "登录中…";
    try {
      const r = await api("/api/auth/login", {
        method: "POST",
        body: { username: fd.get("username"), password: fd.get("password") },
      });
      setToken(r.token);
      localStorage.setItem(TOKEN_KEY, r.token);
      state.user = r.user;
      toast("登录成功", "ok");
      if (r.user.mustChangePassword) toast("请尽快修改初始密码", "");
      render();
    } catch (err) {
      toast(err.message || "登录失败", "err");
      btn.disabled = false;
      btn.textContent = "登录";
    }
  };

  app.appendChild(el("div", { class: "login-page" }, [form]));
}

/* ============================== 外壳 ============================== */

const NAV = [
  { id: "overview", icon: "◎", label: "概览" },
  { id: "announcements", icon: "▤", label: "公告管理" },
  { id: "contents", icon: "▥", label: "内容管理" },
  { id: "users", icon: "☺", label: "用户权限", need: "superadmin" },
  { id: "settings", icon: "⚙", label: "站点设置", need: "superadmin" },
  { id: "endpoints", icon: "🔗", label: "数据接口" },
];

function renderShell(app) {
  const nav = el("nav", { class: "side" });
  NAV.filter((n) => !n.need || can(n.need)).forEach((n) => {
    nav.appendChild(
      el("button", {
        class: "nav-item" + (state.view === n.id ? " active" : ""),
        onclick: () => { state.view = n.id; render(); },
      }, [
        el("span", { class: "nav-icon", text: n.icon }),
        el("span", { text: n.label }),
      ])
    );
  });
  nav.appendChild(
    el("div", { class: "side-foot" }, [
      el("button", { class: "nav-item", onclick: logout }, [
        el("span", { class: "nav-icon", text: "⏻" }),
        el("span", { text: "退出登录" }),
      ]),
    ])
  );

  const body = el("div", { class: "main-body" });
  const main = el("div", { class: "main" }, [body]);

  const shell = el("div", { class: "shell" }, [nav, main]);
  app.appendChild(shell);

  renderView(body, main);
}

async function logout() {
  try { await api("/api/auth/logout", { method: "POST" }); } catch {}
  setToken(null);
  localStorage.removeItem(TOKEN_KEY);
  state.user = null;
  toast("已退出登录", "ok");
  render();
}

/* ============================== 视图分发 ============================== */

async function renderView(body, main) {
  body.innerHTML = "";
  body.appendChild(el("div", { class: "skeleton" }));

  try {
    switch (state.view) {
      case "overview": await viewOverview(body, main); break;
      case "announcements": await viewAnnouncements(body, main); break;
      case "contents": await viewContents(body, main); break;
      case "users": await viewUsers(body, main); break;
      case "settings": await viewSettings(body, main); break;
      case "endpoints": await viewEndpoints(body, main); break;
    }
  } catch (e) {
    body.innerHTML = "";
    body.appendChild(el("div", { class: "note note-danger", text: "加载失败：" + e.message }));
  }
}

function head(main, title, desc, actions = []) {
  const bar = el("div", { class: "main-head" }, [
    el("div", {}, [
      el("h2", { text: title, style: "font-size:17px" }),
      desc ? el("div", { style: "font-size:12.5px;color:var(--text-mute)", text: desc }) : null,
    ]),
    el("div", { class: "row wrap-flex" }, [
      ...actions,
      el("span", { class: "badge badge-brand", text: `${state.user.displayName} · ${ROLE_TEXT[state.user.role]}` }),
    ]),
  ]);
  const old = main.querySelector(".main-head");
  if (old) old.remove();
  main.insertBefore(bar, main.firstChild);
}

/* ============================== 概览 ============================== */

async function viewOverview(body, main) {
  head(main, "概览", "数据实时状态与快捷操作");
  const [stats, pub] = await Promise.all([api("/api/stats"), api("/api/publish")]);
  state.stats = stats.stats;
  state.publish = pub.publish;

  const s = state.stats;
  body.appendChild(
    el("div", { class: "stat-grid" }, [
      stat(s.announcements.total, "公告总数"),
      stat(s.announcements.byStatus.published || 0, "已发布公告"),
      stat(s.contents.total, "内容条目"),
      stat(s.users.total, "管理员账号"),
    ])
  );

  body.appendChild(
    el("div", { class: "card" }, [
      el("div", { class: "card-head" }, [
        el("h3", { text: "发布状态" }),
        can("editor")
          ? el("button", { class: "btn btn-primary btn-sm", text: "重新生成 JSON 快照", onclick: doPublish })
          : el("span", { class: "badge", text: "只读账号" }),
      ]),
      el("div", { class: "card-pad stack" }, [
        el("div", { class: "row wrap-flex", style: "gap:18px" }, [
          kv("最近数据变更", fmtRelative(s.lastChangeAt)),
          kv("最近发布版本", state.publish.publishVersion ? fmtTime(state.publish.publishVersion) : "尚未发布"),
          kv(
            "快照公告数",
            state.publish.snapshots.announcements ? state.publish.snapshots.announcements.total : "—"
          ),
          kv(
            "快照内容数",
            state.publish.snapshots.contents ? state.publish.snapshots.contents.total : "—"
          ),
        ]),
        el("div", { class: "note", text: "「实时链接」读取当前数据；「快照链接」读取最近一次发布的固定版本，适合对外长期分发。" }),
      ]),
    ])
  );

  body.appendChild(
    el("div", { class: "card" }, [
      el("div", { class: "card-head" }, [el("h3", { text: "最近公告" })]),
      el("div", { class: "card-pad list" }, [
        ...(await api("/api/announcements?scope=admin&status=all&pageSize=5")).items.map((i) =>
          el("div", { class: "row-between" }, [
            el("div", { class: "grow" }, [
              el("div", { class: "tbl-title", text: i.title }),
              el("div", { class: "tbl-sub", text: `${i.category} · ${fmtTime(i.updatedAt)}` }),
            ]),
            statusBadge(i.status),
          ])
        ),
      ]),
    ])
  );
}

const stat = (n, label) =>
  el("div", { class: "stat" }, [
    el("div", { class: "stat-num", text: String(n) }),
    el("div", { class: "stat-label", text: label }),
  ]);

const kv = (k, v) =>
  el("div", {}, [
    el("div", { style: "font-size:12px;color:var(--text-mute)", text: k }),
    el("div", { style: "font-weight:600;font-size:14px", text: String(v ?? "—") }),
  ]);

const statusBadge = (s) =>
  el("span", { class: `badge badge-${s}`, text: STATUS_TEXT[s] || s });

/* ============================== 公告 ============================== */

async function viewAnnouncements(body, main) {
  const actions = [];
  if (can("editor")) {
    actions.push(el("button", { class: "btn btn-primary btn-sm", text: "+ 新建公告", onclick: () => editAnnouncement(null) }));
  }
  head(main, "公告管理", "支持草稿 / 发布 / 归档与置顶", actions);

  const toolbar = el("div", { class: "card card-pad row wrap-flex" }, [
    el("div", { class: "search" }, [
      el("input", {
        class: "input", placeholder: "搜索标题、摘要或标签…", value: state.query.announcements,
        oninput: (e) => { state.query.announcements = e.target.value; load(); },
      }),
    ]),
    el("select", {
      class: "select", style: "max-width:150px",
      onchange: (e) => { state.query.status = e.target.value; load(); },
    }, ["all", "published", "draft", "archived"].map((v) =>
      el("option", { value: v, selected: state.query.status === v ? "selected" : null, text: v === "all" ? "全部状态" : STATUS_TEXT[v] })
    )),
  ]);
  toolbar.appendChild(el("span", { class: "badge", text: "共 0 条" }));

  const wrap = el("div", { class: "card" }, [el("div", { class: "table-wrap" }, [tableEl()])]);
  body.appendChild(toolbar);
  body.appendChild(wrap);

  async function load() {
    const params = new URLSearchParams({ scope: "admin", status: state.query.status, all: "1" });
    if (state.query.announcements) params.set("q", state.query.announcements);
    const r = await api("/api/announcements?" + params);
    state.announcements = r.items;
    toolbar.lastChild.textContent = `共 ${r.total} 条`;
    renderTable(r.items);
  }

  function renderTable(items) {
    const tbody = wrap.querySelector("tbody");
    tbody.innerHTML = "";
    if (!items.length) {
      tbody.appendChild(el("tr", {}, [el("td", { colspan: "5" }, [el("div", { class: "empty", text: "暂无公告" })])]));
      return;
    }
    items.forEach((i) => {
      tbody.appendChild(
        el("tr", {}, [
          el("td", {}, [
            el("div", { class: "row wrap-flex", style: "gap:6px" }, [
              i.pinned ? el("span", { class: "badge badge-pin", text: "置顶" }) : null,
              el("span", { class: "tbl-title", text: i.title }),
            ]),
            el("div", { class: "tbl-sub", text: i.summary || "（无摘要）" }),
          ]),
          el("td", {}, [el("span", { class: "badge badge-brand", text: i.category || "通知" })]),
          el("td", {}, [statusBadge(i.status)]),
          el("td", {}, [el("div", { class: "tbl-sub", text: fmtTime(i.updatedAt) }), el("div", { class: "tbl-sub", text: "by " + i.author })]),
          el("td", {}, [
            el("div", { class: "tbl-actions" }, can("editor") ? [
              el("button", { class: "btn btn-sm", text: "编辑", onclick: () => editAnnouncement(i) }),
              el("button", { class: "btn btn-sm btn-ghost", text: "预览", onclick: () => window.open("/#/a/" + i.id, "_blank") }),
              el("button", { class: "btn btn-sm btn-danger", text: "删除", onclick: () => removeItem("announcements", i.id, i.title, load) }),
            ] : [el("span", { class: "badge", text: "只读" })]),
          ]),
        ])
      );
    });
  }

  await load();
}

async function editAnnouncement(item) {
  if (!state.settings) state.settings = (await api("/api/settings")).settings;
  const isNew = !item;
  const data = item || { title: "", summary: "", body: "", category: state.settings.categories[0] || "通知", cover: "", tags: [], pinned: false, status: "draft" };

  const f = {
    title: input("标题", data.title, "text", "请输入公告标题"),
    category: select("分类", state.settings.categories, data.category),
    status: select("状态", ["draft", "published", "archived"], data.status, STATUS_TEXT),
    tags: input("标签（逗号分隔）", (data.tags || []).join(", ")),
    cover: input("封面图链接（可选）", data.cover, "url"),
    summary: textarea("摘要", data.summary, 3),
    body: textarea("正文（支持 Markdown）", data.body, 12),
  };
  const pinned = el("input", { type: "checkbox", checked: data.pinned ? "checked" : null });

  const modal = openModal(isNew ? "新建公告" : "编辑公告", [
    f.title, el("div", { class: "field-row" }, [f.category, f.status]),
    el("label", { class: "switch" }, [pinned, el("span", { text: "置顶显示" })]),
    f.tags, f.cover, f.summary, f.body,
  ], async () => {
    const payload = {
      title: val(f.title), category: val(f.category), status: val(f.status),
      tags: val(f.tags), cover: val(f.cover), summary: val(f.summary), body: val(f.body),
      pinned: pinned.checked,
    };
    if (!payload.title.trim()) return toast("标题不能为空", "err"), false;
    await api("/api/announcements" + (isNew ? "" : "/" + data.id), {
      method: isNew ? "POST" : "PUT", body: payload,
    });
    toast(isNew ? "已创建" : "已保存", "ok");
    modal.close();
    state.view = "announcements";
    render();
    return true;
  });
}

/* ============================== 内容 ============================== */

async function viewContents(body, main) {
  const actions = [];
  if (can("editor")) {
    actions.push(el("button", { class: "btn btn-primary btn-sm", text: "+ 新建内容", onclick: () => editContent(null) }));
  }
  head(main, "内容管理", "用于帮助文档、服务条款等可被 JSON 链接读取的内容", actions);

  const toolbar = el("div", { class: "card card-pad row wrap-flex" }, [
    el("div", { class: "search" }, [
      el("input", {
        class: "input", placeholder: "搜索标题、slug 或正文…", value: state.query.contents,
        oninput: (e) => { state.query.contents = e.target.value; load(); },
      }),
    ]),
    el("span", { class: "badge", text: "共 0 条" }),
  ]);
  const wrap = el("div", { class: "card" }, [el("div", { class: "table-wrap" }, [tableEl()])]);
  body.appendChild(toolbar);
  body.appendChild(wrap);

  async function load() {
    const params = new URLSearchParams({ scope: "admin", status: "all", all: "1" });
    if (state.query.contents) params.set("q", state.query.contents);
    const r = await api("/api/contents?" + params);
    state.contents = r.items;
    toolbar.lastChild.textContent = `共 ${r.total} 条`;
    renderTable(r.items);
  }

  function renderTable(items) {
    const tbody = wrap.querySelector("tbody");
    tbody.innerHTML = "";
    if (!items.length) {
      tbody.appendChild(el("tr", {}, [el("td", { colspan: "5" }, [el("div", { class: "empty", text: "暂无内容" })])]));
      return;
    }
    items.forEach((i) => {
      tbody.appendChild(
        el("tr", {}, [
          el("td", {}, [
            el("div", { class: "tbl-title", text: i.title }),
            el("div", { class: "tbl-sub", text: i.summary || "（无摘要）" }),
          ]),
          el("td", {}, [el("span", { class: "badge badge-brand", text: i.group || "通用" })]),
          el("td", {}, [el("span", { class: "badge", text: i.slug || "—" })]),
          el("td", {}, [statusBadge(i.status), el("div", { class: "tbl-sub", text: fmtTime(i.updatedAt) })]),
          el("td", {}, [
            el("div", { class: "tbl-actions" }, can("editor") ? [
              el("button", { class: "btn btn-sm", text: "编辑", onclick: () => editContent(i) }),
              el("button", { class: "btn btn-sm btn-danger", text: "删除", onclick: () => removeItem("contents", i.id, i.title, load) }),
            ] : [el("span", { class: "badge", text: "只读" })]),
          ]),
        ])
      );
    });
  }

  await load();
}

async function editContent(item) {
  if (!state.settings) state.settings = (await api("/api/settings")).settings;
  const isNew = !item;
  const data = item || { title: "", slug: "", summary: "", body: "", group: state.settings.groups[0] || "通用", tags: [], order: 0, status: "draft" };

  const f = {
    title: input("标题", data.title),
    slug: input("Slug（英文短标识，用于按 slug 取数）", data.slug),
    group: select("分组", state.settings.groups, data.group),
    status: select("状态", ["draft", "published", "archived"], data.status, STATUS_TEXT),
    order: input("排序值（越小越前）", String(data.order ?? 0), "number"),
    tags: input("标签（逗号分隔）", (data.tags || []).join(", ")),
    summary: textarea("摘要", data.summary, 3),
    body: textarea("正文（支持 Markdown）", data.body, 12),
  };

  const modal = openModal(isNew ? "新建内容" : "编辑内容", [
    f.title, el("div", { class: "field-row" }, [f.slug, f.group]),
    el("div", { class: "field-row" }, [f.status, f.order]),
    f.tags, f.summary, f.body,
  ], async () => {
    const payload = {
      title: val(f.title), slug: val(f.slug), group: val(f.group), status: val(f.status),
      order: Number(val(f.order)) || 0, tags: val(f.tags), summary: val(f.summary), body: val(f.body),
    };
    if (!payload.title.trim()) return toast("标题不能为空", "err"), false;
    await api("/api/contents" + (isNew ? "" : "/" + data.id), {
      method: isNew ? "POST" : "PUT", body: payload,
    });
    toast(isNew ? "已创建" : "已保存", "ok");
    modal.close();
    state.view = "contents";
    render();
    return true;
  });
}

/* ============================== 用户 ============================== */

async function viewUsers(body, main) {
  head(main, "用户权限", "超级管理员 / 编辑 / 只读 三级权限", [
    el("button", { class: "btn btn-primary btn-sm", text: "+ 新建账号", onclick: () => editUser(null) }),
  ]);

  const list = await api("/api/users");
  const table = tableEl(["账号", "角色", "状态", "最近更新", "操作"]);
  body.appendChild(el("div", { class: "card" }, [el("div", { class: "table-wrap" }, [table])]));

  const tbody = table.querySelector("tbody");
  list.items.forEach((u) => {
    tbody.appendChild(
      el("tr", {}, [
        el("td", {}, [
          el("div", { class: "tbl-title", text: u.displayName }),
          el("div", { class: "tbl-sub", text: "@" + u.username }),
        ]),
        el("td", {}, [el("span", { class: "badge badge-brand", text: ROLE_TEXT[u.role] || u.role })]),
        el("td", {}, [
          el("span", { class: `badge ${u.disabled ? "badge-archived" : "badge-published"}`, text: u.disabled ? "已停用" : "正常" }),
          u.mustChangePassword ? el("span", { class: "badge badge-draft", text: "待改密" }) : null,
        ]),
        el("td", {}, [el("div", { class: "tbl-sub", text: fmtTime(u.updatedAt) })]),
        el("td", {}, [
          el("div", { class: "tbl-actions" }, [
            el("button", { class: "btn btn-sm", text: "编辑", onclick: () => editUser(u) }),
            u.username === state.user.username
              ? null
              : el("button", { class: "btn btn-sm btn-danger", text: "删除", onclick: () => removeUser(u) }),
          ]),
        ]),
      ])
    );
  });
}

function editUser(user) {
  const isNew = !user;
  const data = user || { username: "", displayName: "", role: "editor", password: "" };

  const f = {
    username: input("账号", data.username, "text", "3-60 位字母/数字/_/-"),
    displayName: input("显示名称", data.displayName),
    role: select("角色", ["viewer", "editor", "superadmin"], data.role, ROLE_TEXT),
    password: input(isNew ? "初始密码" : "重置密码（留空则不修改）", "", "password"),
  };
  if (!isNew) f.username.__input.disabled = true;

  const disabled = el("input", { type: "checkbox", checked: data.disabled ? "checked" : null });

  const modal = openModal(isNew ? "新建账号" : "编辑账号", [
    f.username, f.displayName, f.role, f.password,
    el("label", { class: "switch" }, [disabled, el("span", { text: "停用该账号" })]),
    el("div", { class: "note", text: "编辑者可以管理公告与内容；只读账号可登录后台查看但无法修改。" }),
  ], async () => {
    const payload = {
      displayName: val(f.displayName),
      role: val(f.role),
      disabled: disabled.checked,
    };
    if (val(f.password)) payload.password = val(f.password);

    if (isNew) {
      const username = val(f.username).trim();
      if (!/^[a-zA-Z0-9_-]{3,60}$/.test(username)) return toast("账号格式不正确", "err"), false;
      if (!val(f.password)) return toast("请设置初始密码", "err"), false;
      await api("/api/users", { method: "POST", body: { ...payload, username } });
    } else {
      await api("/api/users/" + encodeURIComponent(data.username), { method: "PUT", body: payload });
    }
    toast("已保存", "ok");
    modal.close();
    state.view = "users";
    render();
    return true;
  });
}

async function removeUser(u) {
  if (!confirm(`确认删除账号 @${u.username}？该操作不可撤销。`)) return;
  try {
    await api("/api/users/" + encodeURIComponent(u.username), { method: "DELETE" });
    toast("已删除", "ok");
    state.view = "users";
    render();
  } catch (e) {
    toast(e.message, "err");
  }
}

/* ============================== 设置 ============================== */

async function viewSettings(body, main) {
  head(main, "站点设置", "影响公开页展示与数据接口的默认行为");
  const s = (await api("/api/settings")).settings;
  state.settings = s;

  const f = {
    name: input("站点名称", s.name),
    subtitle: input("副标题", s.subtitle),
    description: input("站点描述", s.description),
    footer: input("页脚文案", s.footer),
    categories: input("公告分类（逗号分隔）", (s.categories || []).join(", ")),
    groups: input("内容分组（逗号分隔）", (s.groups || []).join(", ")),
    refreshInterval: input("公开页自动刷新间隔（秒，10-3600）", String(s.refreshInterval), "number"),
    announcementLimit: input("公告返回条数上限", String(s.announcementLimit), "number"),
  };

  body.appendChild(
    el("div", { class: "card" }, [
      el("div", { class: "card-head" }, [el("h3", { text: "基础信息" })]),
      el("div", { class: "card-pad stack" }, [
        f.name, f.subtitle, f.description, f.footer,
      ]),
    ])
  );
  body.appendChild(
    el("div", { class: "card" }, [
      el("div", { class: "card-head" }, [el("h3", { text: "分类与刷新" })]),
      el("div", { class: "card-pad stack" }, [f.categories, f.groups, f.refreshInterval, f.announcementLimit]),
    ])
  );
  body.appendChild(
    el("div", { class: "row" }, [
      el("button", { class: "btn btn-primary", text: "保存设置", onclick: save }),
    ])
  );

  async function save() {
    try {
      await api("/api/settings", {
        method: "PUT",
        body: {
          name: val(f.name), subtitle: val(f.subtitle), description: val(f.description), footer: val(f.footer),
          categories: val(f.categories), groups: val(f.groups),
          refreshInterval: Number(val(f.refreshInterval)) || 60,
          announcementLimit: Number(val(f.announcementLimit)) || 50,
        },
      });
      toast("设置已保存", "ok");
      state.user = (await api("/api/auth/me")).user;
    } catch (e) {
      toast(e.message, "err");
    }
  }
}

/* ============================== 数据接口 ============================== */

async function viewEndpoints(body, main) {
  head(main, "数据接口", "把 JSON 链接接入任意前端或第三方系统", [
    can("editor")
      ? el("button", { class: "btn btn-primary btn-sm", text: "生成 / 刷新快照", onclick: doPublish })
      : null,
  ]);

  const [pub, stats] = await Promise.all([api("/api/publish"), api("/api/stats")]);
  state.publish = pub.publish;
  state.stats = stats.stats;

  const origin = location.origin;
  const links = [
    ["公告 JSON（实时）", `${origin}/api/data/announcements.json`, "始终返回当前最新数据，禁止缓存（no-store）"],
    ["内容 JSON（实时）", `${origin}/api/data/contents.json`, "同上，适合需要即时生效的场景"],
    ["公告 JSON（快照）", `${origin}/api/data/announcements.json?source=snapshot`, "返回最近一次「生成快照」的固定版本，缓存 5 分钟，适合对外长期分发"],
    ["内容 JSON（快照）", `${origin}/api/data/contents.json?source=snapshot`, "同上"],
    ["数据清单/manifest", `${origin}/api/data/index.json`, "包含两条数据的链接、版本号与条目数，可做健康检查"],
  ];

  body.appendChild(
    el("div", { class: "note", text: "所有 JSON 接口都带 Access-Control-Allow-Origin: *，可被任意站点跨域直接 fetch；同时返回 ETag，支持 If-None-Match 条件请求，未变更时会得到 304，不消耗流量。" })
  );

  links.forEach(([title, url, desc]) => {
    body.appendChild(
      el("div", { class: "card card-pad stack" }, [
        el("div", { class: "row-between wrap-flex" }, [
          el("h3", { text: title, style: "font-size:14.5px" }),
          el("div", { class: "row" }, [
            el("a", { class: "btn btn-sm", href: url, target: "_blank", rel: "noopener", text: "打开" }),
            el("button", { class: "btn btn-sm", text: "复制", onclick: () => copyText(url).then((ok) => toast(ok ? "链接已复制" : "复制失败", ok ? "ok" : "err")) }),
          ]),
        ]),
        el("div", { class: "code-box" }, [el("span", { text: url })]),
        el("div", { class: "tbl-sub", text: desc }),
      ])
    );
  });

  body.appendChild(
    el("div", { class: "card" }, [
      el("div", { class: "card-head" }, [el("h3", { text: "接入示例" })]),
      el("div", { class: "card-pad" }, [
        el("div", { class: "code-box", style: "display:block;white-space:pre-wrap" }, [
          el("span", {
            text:
              `// 浏览器 / 任意前端\n` +
              `const res = await fetch("${origin}/api/data/announcements.json");\n` +
              `const { version, items } = await res.json();\n\n` +
              `// 只取增量（未变更返回 304）\n` +
              `fetch(url, { headers: { "If-None-Match": lastEtag } });\n\n` +
              `// 缓存与刷新策略\n` +
              `// 实时链接：Cache-Control: no-store，每次请求都是最新数据\n` +
              `// 快照链接：Cache-Control: max-age=300，可在后台点「生成快照」手动刷新`,
          }),
        ]),
      ]),
    ])
  );

  body.appendChild(
    el("div", { class: "card" }, [
      el("div", { class: "card-head" }, [el("h3", { text: "当前分布" })]),
      el("div", { class: "card-pad row wrap-flex", style: "gap:18px" }, [
        kv("公告总数", state.stats.announcements.total),
        kv("已发布", state.stats.announcements.byStatus.published || 0),
        kv("草稿", state.stats.announcements.byStatus.draft || 0),
        kv("内容条目", state.stats.contents.total),
        kv("最近变更", fmtRelative(state.stats.lastChangeAt)),
        kv("最近发布", state.publish.publishVersion ? fmtRelative(state.publish.publishVersion) : "尚未发布"),
      ]),
    ])
  );
}

/* ============================== 动作 ============================== */

async function doPublish() {
  try {
    const r = await api("/api/publish", { method: "POST" });
    toast(`快照已生成 · 公告 ${r.snapshots.announcements.total} 条 / 内容 ${r.snapshots.contents.total} 条`, "ok");
    state.view = "endpoints";
    render();
  } catch (e) {
    toast(e.message, "err");
  }
}

async function removeItem(kind, id, title, reload) {
  if (!confirm(`确认删除「${title}」？该操作不可撤销。`)) return;
  try {
    await api(`/api/${kind}/${id}`, { method: "DELETE" });
    toast("已删除", "ok");
    if (reload) reload();
  } catch (e) {
    toast(e.message, "err");
  }
}

/* ============================== 表单 / 弹窗 ============================== */

/** 统一取值：字段容器取其内部控件，裸控件直接取值 */
const val = (field) => (field && field.__input ? field.__input.value : field.value);

/** 返回 .field 容器（含 label），内部控件挂在 __input 上 */
function input(label, value = "", type = "text", placeholder = "") {
  const node = el("input", { class: "input", type, value: value ?? "", placeholder });
  const field = el("div", { class: "field" }, [el("label", { text: label }), node]);
  field.__input = node;
  return field;
}

function textarea(label, value = "", rows = 6) {
  const node = el("textarea", { class: "textarea", rows: String(rows) });
  node.value = value ?? "";
  const field = el("div", { class: "field" }, [el("label", { text: label }), node]);
  field.__input = node;
  return field;
}

function select(label, options, value, labels = null) {
  const node = el("select", { class: "select" }, (options || []).map((o) =>
    el("option", { value: o, selected: o === value ? "selected" : null, text: labels ? labels[o] || o : o })
  ));
  const field = el("div", { class: "field" }, [el("label", { text: label }), node]);
  field.__input = node;
  return field;
}

function tableEl(headers = ["标题", "分类", "状态", "更新", "操作"]) {
  return el("table", { class: "tbl" }, [
    el("thead", {}, [el("tr", {}, headers.map((h) => el("th", { text: h })))]),
    el("tbody", {}),
  ]);
}

/** 统一弹窗：fields 为字段节点数组；onSubmit 返回 false 表示校验失败不关闭 */
function openModal(title, fields, onSubmit) {
  const body = el("div", { class: "modal-body" });
  fields.filter(Boolean).forEach((f) => body.appendChild(f));

  const submit = el("button", { class: "btn btn-primary", text: "保存" });
  const modal = el("div", { class: "modal" }, [
    el("div", { class: "modal-head" }, [
      el("h3", { text: title }),
      el("button", { class: "btn btn-ghost btn-sm", text: "✕", onclick: () => close() }),
    ]),
    body,
    el("div", { class: "modal-foot" }, [
      el("button", { class: "btn", text: "取消", onclick: () => close() }),
      submit,
    ]),
  ]);
  const overlay = el("div", { class: "modal-overlay" }, [modal]);

  function close() {
    overlay.remove();
    document.removeEventListener("keydown", onKey);
  }
  function onKey(e) { if (e.key === "Escape") close(); }

  overlay.onclick = (e) => { if (e.target === overlay) close(); };
  submit.onclick = async () => {
    submit.disabled = true;
    const old = submit.textContent;
    submit.textContent = "保存中…";
    try {
      const r = await onSubmit();
      if (r === false) { submit.disabled = false; submit.textContent = old; }
    } catch (e) {
      toast(e.message, "err");
      submit.disabled = false;
      submit.textContent = old;
    }
  };

  document.addEventListener("keydown", onKey);
  document.body.appendChild(overlay);
  modal.querySelector("input, textarea, select")?.focus();
  return { close, overlay };
}
