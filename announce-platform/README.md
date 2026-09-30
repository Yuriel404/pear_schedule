# 公告发布与内容更新平台

基于 **EdgeOne Makers**（腾讯云边缘安全加速平台）的公告 / 内容管理系统。
后台负责编辑，前沿负责展示，**数据以 JSON 链接的形式对外交付**，可直接被任意前端、App 或第三方系统消费。

---

## 功能

| 模块 | 能力 |
| --- | --- |
| 管理员登录 | 账号密码登录、会话 Token（12 小时）、强制首次改密 |
| 权限控制 | `superadmin`（全部）/ `editor`（公告·内容 CRUD）/ `viewer`（只读）三级 |
| 公告管理 | 新建 / 编辑 / 删除、草稿·发布·归档三态、置顶、分类、标签、封面、摘要 |
| 内容管理 | 同公告，附加 `slug` 短标识与 `order` 排序，用于帮助文档 / 服务条款等 |
| 用户管理 | 新建账号、改角色、停用、重置密码；自动失效被改角色的会话 |
| 站点设置 | 站点名称、描述、页脚、分类字典、自动刷新间隔 |
| JSON 交付 | 实时链接 + 快照链接 + manifest，带 CORS 与 ETag |
| 发布 / 刷新 | 一键生成快照固定版本；实时链接永远返回最新数据 |
| 前端展示 | 移动端优先、亮暗色自适应、搜索、分类筛选、Markdown 正文、自动轮询刷新 |

---

## 目录结构

```
announce-platform/
├── index.html                       # 公开展示页
├── admin.html                       # 后台管理台
├── assets/
│   ├── style.css                    # 设计系统（含暗色）
│   ├── shared.js                    # DOM / 请求 / 时间 / Markdown / Toast
│   ├── public.js                    # 公开展示页逻辑
│   └── admin.js                     # 后台管理逻辑
├── cloud-functions/
│   └── api/
│       └── [[default]].js           # Express 应用，承载全部 /api/* 路由
├── package.json
└── README.md
```

> 平台没有数据库，所有数据以 **Blob** 持久化。`[[default]].js` 是平台约定的框架型函数文件名，
> 必须 `export default app`，且不能调用 `app.listen()`。

---

## 数据模型（Blob 键前缀即表结构）

存储空间：`announce-platform`，创建方式 `getStore({ name, consistency: "strong" })`（强一致，避免写入后读不到）。

| 键 | 内容 |
| --- | --- |
| `users/<username>.json` | 管理员账号：角色、scrypt 加盐口令摘要、启用状态 |
| `sessions/<token>.json` | 登录会话：所属账号、过期时间 |
| `announcements/<id>.json` | 公告：标题、摘要、正文、分类、标签、置顶、状态、时间戳 |
| `contents/<id>.json` | 内容条目：附加 `slug`、`group`、`order` |
| `settings/site.json` | 站点设置 |
| `snapshot/<kind>.json` | 手动发布的固定版本快照 |
| `meta/status.json` | 最近变更时间、发布版本号 |

设计说明：采用「一条记录一个文件」而非单个大 JSON，避免多人同时写入互相覆盖；
读取时用 `list({ prefix })` 列出再逐个 `get`。

---

## API 一览

基地址 `/api`。

### 鉴权

| 方法 | 路径 | 权限 | 说明 |
| --- | --- | --- | --- |
| POST | `/auth/login` | 公开 | 登录，返回 Bearer Token |
| GET | `/auth/me` | 登录 | 当前用户 |
| POST | `/auth/logout` | 登录 | 注销并删除会话 |
| POST | `/auth/password` | 登录 | 修改自己的密码 |

握手方式：`Authorization: Bearer <token>`，也支持 `?token=<token>`（方便带鉴权访问链接）。

### 公告 / 内容

| 方法 | 路径 | 权限 |
| --- | --- | --- |
| GET | `/announcements?scope=admin&status=&q=&category=&all=1` | 公开（`scope=admin` 需登录） |
| GET | `/announcements/:id` | 公开（草稿需登录） |
| POST | `/announcements` | editor |
| PUT | `/announcements/:id` | editor |
| DELETE | `/announcements/:id` | editor |
| — | `/contents` 同上，另支持按 `slug` 取单条 | — |

### 用户 / 设置 / 统计

| 方法 | 路径 | 权限 |
| --- | --- | --- |
| GET / POST | `/users` | superadmin |
| PUT / DELETE | `/users/:username` | superadmin |
| GET | `/settings` | 公开 |
| PUT | `/settings` | superadmin |
| GET | `/stats` | viewer |
| GET / POST | `/publish` | GET 需登录；POST 需 editor |

### JSON 数据交付

| 链接 | 缓存策略 | 用途 |
| --- | --- | --- |
| `/api/data/announcements.json` | `no-store` | 实时公告数据，永远最新 |
| `/api/data/contents.json` | `no-store` | 实时内容数据 |
| `/api/data/announcements.json?source=snapshot` | `max-age=300` | 最近一次发布的固定版本，适合长期对外分发 |
| `/api/data/contents.json?source=snapshot` | `max-age=300` | 同上 |
| `/api/data/index.json` | `no-store` | manifest：两条链接、版本号、条目数、绝对地址 |

所有 JSON 接口统一具备：

- `Access-Control-Allow-Origin: *` —— 任意站点可跨域直接 `fetch`
- `ETag` + `If-None-Match` —— 数据未变更返回 `304`，不浪费流量
- `X-Data-Version` —— 响应头携带数据版本（取自最大 `updatedAt`）

响应体结构：

```json
{
  "schema": "announce-platform/announcements@1",
  "version": "2026-09-24T13:30:00.000Z",
  "generatedAt": "2026-09-24T13:31:02.145Z",
  "source": "live",
  "total": 3,
  "items": [
    {
      "id": "mdx8k2ab1f3c",
      "title": "关于国庆假期调课的通知",
      "summary": "…",
      "body": "支持 **Markdown** 的正文",
      "category": "通知",
      "tags": ["调课"],
      "pinned": true,
      "status": "published",
      "author": "admin",
      "createdAt": 1758712345678,
      "updatedAt": 1758712345678,
      "publishedAt": 1758712345678
    }
  ]
}
```

### 实时生效 vs 按需刷新

| 诉求 | 做法 |
| --- | --- |
| 数据改完立刻生效 | 用**实时链接**，响应头为 `Cache-Control: no-store` |
| 展示页自动更新 | 公开页按 `refreshInterval`（默认 60s）轮询，并在页面重新可见 / 网络恢复时立即拉取 |
| 对外固定版本 | 后台点「生成 / 刷新快照」，快照链接返回该版本，缓存 5 分钟 |
| 降低带宽 | 客户端保存 `ETag`，下次带 `If-None-Match`，未变更得 `304` |

---

## 接入示例

```javascript
// 任意前端 / Node 脚本
const res = await fetch("https://<你的域名>/api/data/announcements.json");
const { version, total, items } = await res.json();
console.log(version, total, items);

// 增量更新：命中 304 说明数据没变
let etag = null;
async function pull() {
  const r = await fetch(url, { headers: etag ? { "If-None-Match": etag } : {} });
  if (r.status === 304) return null;
  etag = r.headers.get("ETag");
  return r.json();
}
```

---

## 本地预览

> 项目使用 Blob，本地预览需要先登录并关联项目。

```bash
npm install
npm install -g edgeone@latest

# 1) 登录（浏览器，选择 China 或 Global 站点）
edgeone login --site china

# 2) 启动本地预览（必须带 -n，否则会卡在交互式项目选择菜单）
PAGES_SOURCE=skills edgeone makers dev -n announce-platform
```

打开 `http://127.0.0.1:8088/` 查看公开展示页，`http://127.0.0.1:8088/admin.html` 进入后台。

**默认账号：`admin` / `admin@123456`** —— 首次登录会被标记为待改密，请立即修改。

---

## 部署

```bash
$env:PAGES_SOURCE = 'skills'          # PowerShell
edgeone makers deploy -n announce-platform --json
```

- 首次部署会自动创建 `edgeone.json` 并关联项目
- 部署输出最后一行为 JSON，`url` 字段即访问地址（含 `?eo_token=...` 参数，**必须完整保留**，去掉会 401）
- 重新部署即可让静态资源更新；数据本身存在 Blob 中，不受重新部署影响

---

## 安全说明

1. **务必修改初始密码**：默认口令是公开的，首次登录后立即在后台改掉。
2. 口令使用 `scrypt` 加盐哈希存储，比较时用 `crypto.timingSafeEqual`，不存在明文密码。
3. 会话 Token 为 24 字节随机值，有效期 12 小时；账号被停用或降级时，其全部会话立即失效。
4. 权限校验全部在 **Cloud Function 内部**完成（`requireAuth`）。本项目**没有** `middleware.js`：边缘中间件运行在 V8 中、无法访问 Blob，做不了鉴权；而本地 `edgeone makers dev` 实测也不会让中间件拦截请求，因此没有任何逻辑依赖它。
5. 请勿创建名为 `admin/`、`api/` 之类与路由同名的**目录**（除非确有必要）：`edgeone makers dev` 不做目录索引，请求该路径时会把目录当文件读取并抛出 `EISDIR` 导致 dev server 退出。
5. 公开 JSON 链接只输出 `status = published` 的条目，草稿与归档不会外泄。
6. 后台页面已声明 `noindex, nofollow`；如需更强防护，建议在 EdgeOne 控制台为 `/admin.html` 配置访问策略（如 IP 白名单或基础认证）。
7. 不要删除系统唯一一个可用的超级管理员，接口层已做拦截。
