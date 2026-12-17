# njust-mirrors · 校园公开信息镜像

把学校公开页面抓成**静态 JSON 归档**，再提供一个**只读查询控制台**。抓取是定时批处理，查询是同进程的只读 HTTP 服务；没有数据库、没有管理后台、没有规则引擎。

设计、扩展方式与控制台说明见 [公共信息镜像抓取与查询控制台](../../docs/公共信息镜像抓取与查询控制台.md)，接口细节见 [公共信息镜像接口文档](../../docs/公共信息镜像接口文档.md)。

## 抓取模型

- **四个栏目**：教师通知 `teacher`、学生通知 `student`、新闻 `news`、学院动态 `events`。同一条文章可同时属于多个栏目（`categories` / `extra.columns`），按栏目筛选按成员关系判断。
- **首次全量，后续只新增**：`mode=auto` 时，某栏目归档里没有条目就全量翻完该栏目所有列表页；已有条目则从第 1 页开始，遇到一页没有新增栏目归属就停止翻页。新文章追加进归档，旧文章与旧详情保留。需要回填/全站重扫时可用 `--mode full`。
- **正文保留结构**：详情保存清洗后的 `content_html`（表格、列表、图片、链接都会保留），同时保存便于检索的 `content_text`（表格行输出为「单元格 | 单元格」）。脚本、样式、iframe、事件属性、危险链接会被去掉。
- **附件策略**：默认 `attachments.mode=link`，只记录附件名称/地址，不下载二进制；改为 `download` 时在每篇数量、单文件大小、归档总量限制内下载到 `data/<source>/files/`，并清理被裁剪条目遗留的孤立文件。
- **上限裁剪**：归档默认最多 2000 条、每栏目最多 1000 条；超限时按日期从旧到新移除栏目归属/整条记录，不会无限增长。附件下载另有单文件与总量上限。
- **失败隔离**：任何列表页失败/为空都会中止本轮并保留旧归档；详情失败按 15 分钟起指数退避重试，不影响其他条目；归档/缓存损坏不会被伪装成空数据。

## 目录

```
tools/njust-mirrors/
├─ bin/mirror.js              命令行入口（crawl / serve / sources / status）
├─ lib/
│  ├─ constants.js            与 sdenv 环境一致的 UA
│  ├─ fetcher.js              PoliteFetcher：限速、可选缓存、大小上限
│  ├─ sdenv-session.js        瑞数会话：挑战页 → VM → Cookie → 续期 → 同域重定向
│  ├─ content.js              正文 HTML 清洗、表格/列表/图片转纯文本
│  ├─ publish.js              原子发布、稳定时间、数量保护、失败状态记录
│  ├─ registry.js             自动发现 sources/*/index.js；嵌套配置合并
│  ├─ dataset.js              读取 data/；一致性校验；成员筛选；搜索分页
│  └─ server.js               只读 HTTP、控制台静态资源、本地附件副本
├─ sources/
│  └─ jwc-notices/            教务通知公告插件
│     ├─ index.js             抓取模式、归档合并、上限、重试、附件
│     ├─ archive.js           纯函数：合并、栏目归属、裁剪、待重试判断
│     └─ parse.js             列表页、详情页、附件解析
├─ web/                       控制台（原生 HTML/CSS/JS，无构建）
├─ test/                      node:test 测试与 HTML 夹具
├─ deploy/                    systemd 单元与部署说明
├─ config.example.json
└─ data/                      运行时产物（已 gitignore）
```

## 快速开始

要求 Node.js 20+。

```bash
cd tools/njust-mirrors
npm install --ignore-scripts

node bin/mirror.js crawl jwc-notices   # 首次自动全量；之后自动增量
node bin/mirror.js serve               # 启动只读控制台
# 打开 http://127.0.0.1:8787/
```

首次运行会翻完四个栏目的所有列表页，并为教务处本站的全部文章补抓详情、清洗正文和提取附件；这一轮请求较多、耗时较长，之后每次只翻到「没有新增」为止，并只补抓新条目与之前失败的详情。

## 命令

```text
node bin/mirror.js crawl [数据源|all] [选项]     抓取并发布
node bin/mirror.js serve [选项]                 启动只读查询控制台
node bin/mirror.js sources                      列出已注册的数据源
node bin/mirror.js status [数据源|all]          查看归档与最近运行状态
node bin/mirror.js help
```

抓取选项：

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `--mode <auto\|full\|incremental>` | `auto` | auto：栏目无归档时全量、有归档时增量；full：翻完所选栏目全部列表页并补入归档；incremental：强制按新增停止翻页 |
| `--columns <列表>` | 四个栏目 | 栏目，逗号分隔（名称或栏目 ID）。归档保留其他栏目，不会因只抓一栏而丢数据 |
| `--delay-ms <N>` | 600 | 两次请求的最小间隔（毫秒） |
| `--token-ttl <秒>` | 45 | 瑞数 Token 主动续期间隔 |
| `--allow-shrink` | 关 | 允许数据量下降（仅手动确认时使用；上限裁剪会自动放行） |
| `--config <文件>` | `config.json` | 配置文件 |
| `--data <目录>` | `data` | 数据目录 |

控制台选项：`--host`（默认 `127.0.0.1`）、`--port`（默认 `8787`）、`--data`。

退出码：`0` 成功；`1` 抓取失败；`2` 用法错误；`3` 数量保护拒绝覆盖；`4` 已有抓取任务在跑。

### 常见用法

```bash
# 首次全量（等价于 auto 在空归档上的行为）
node bin/mirror.js crawl jwc-notices --mode full

# 日常增量
node bin/mirror.js crawl jwc-notices

# 只更新学生通知（归档里其他栏目不动）
node bin/mirror.js crawl jwc-notices --columns student

# 全站回填缺失文章（只补入，不删除已有归档）
node bin/mirror.js crawl jwc-notices --mode full
```

### 配置

`config.json` 可选；示例见 `config.example.json`。优先级：**插件默认值 < `config.json` 的 `sources.<id>` < 命令行参数**；嵌套对象递归合并。

```json
{
  "sources": {
    "jwc-notices": {
      "columns": ["teacher", "student", "news", "events"],
      "mode": "auto",
      "delayMs": 600,
      "tokenTtlMs": 45000,
      "detailCacheTtlMinutes": 720,
      "maxPagesPerRun": 200,
      "maxDetailAttempts": 5,
      "retention": {
        "maxTotalItems": 2000,
        "maxItemsPerCategory": 1000
      },
      "attachments": {
        "mode": "link",
        "maxFilesPerItem": 10,
        "maxFileBytes": 20971520,
        "maxTotalBytes": 536870912
      }
    }
  }
}
```

- `mode`：`auto` / `full` / `incremental`。
- `maxPagesPerRun`：单栏目一次抓取的安全翻页上限，超过直接报错，不发布半截数据。
- `maxDetailAttempts`：单条详情最多尝试次数（默认 5）；失败按 15 分钟起的指数退避重试，达到上限后不再自动重试。
- `retention.maxTotalItems` / `maxItemsPerCategory`：归档总条数与每栏目条数上限，正整数。
- `attachments.mode`：`link`（默认，只存名称/地址）或 `download`（下载附件）。
- `attachments.allowedExtensions` 可选，默认 `.pdf .doc .docx .xls .xlsx .ppt .pptx .zip .rar .7z .txt .csv`；`maxFilesPerItem`、`maxFileBytes`、`maxTotalBytes` 仅在 `download` 模式生效。

### 失败与状态

```bash
node bin/mirror.js status jwc-notices
```

抓取失败时只更新 `data/<id>/index.json` 的 `last_run`（`status: "error"` + `error`），`items.json` 与旧 `generated_at` 保持不变；下次成功自动恢复 `status: "ok"`。列表页失败直接中止整轮（不发布部分结果）；详情失败记录为 `detail_status: "failed"`、`detail_error`、`detail_next_retry_at`，后续运行按退避重试。

## 数据产物

```
data/<source-id>/
├─ index.json      目录、栏目、统计、最近一次抓取状态（控制台/监控读取）
├─ items.json      完整归档（列表 + 详情 + 正文 HTML + 附件元数据）
├─ files/          下载模式下的附件本地副本（link 模式不存在）
└─ cache/          详情页 HTML 缓存（可随时删除，过期自动清理）
```

`index.json` 主要字段：

```json
{
  "schema_version": 1,
  "source": { "id": "jwc-notices", "name": "教务通知公告", "description": "…", "homepage": "…" },
  "generated_at": "2026-12-17T16:54:55+08:00",
  "item_count": 352,
  "group_count": 4,
  "groups": [
    { "key": "teacher", "id": "1216", "name": "教师通知", "url": "…",
      "total": 192, "per_page": 12, "total_pages": 16, "fetched": 192, "new_items": 0 }
  ],
  "stats": {
    "mode": "auto",
    "columns": ["teacher", "student", "news", "events"],
    "delay_ms": 600,
    "initial_archive_items": 352, "final_archive_items": 352,
    "pages_fetched": 4, "rows_seen": 42,
    "new_items": 0, "new_memberships": 0,
    "retention": { "pruned_items": 0, "pruned_memberships": 0, "total": 352 },
    "redirects": { "resolved": 0, "failed": 1 },
    "details": { "attempted": 0, "succeeded": 0, "failed": 0, "pending_remaining": 3 },
    "attachments": {
      "mode": "link", "downloaded": 0, "failed": 0, "skipped": 0,
      "total_bytes": 0, "orphans_removed": 0
    }
  },
  "last_run": { "status": "ok", "started_at": "…", "finished_at": "…",
                "duration_ms": 5437, "trigger": "cli", "changed": false, "item_count": 352 }
}
```

`items.json` 的条目是统一结构：

| 字段 | 说明 |
| --- | --- |
| `id` | 数据源内稳定的条目 ID（教务通知为文章 ID；外链跳转为 articleId） |
| `title` / `date` / `url` | 标题、日期（`YYYY-MM-DD`）、原文链接（学院动态已解析为学院子站地址） |
| `group` / `group_key` | 主栏目展示名 / 筛选键 |
| `categories` | 所属栏目列表；同一条文章可属于多个栏目 |
| `summary` | 摘要（可能为空） |
| `content_text` | 正文纯文本（表格按行与单元格分隔，仅详情抓取后存在） |
| `content_html` | 清洗后的正文 HTML（保留表格、图片、列表） |
| `meta` | 发布信息键值（发布部门、发布者、作者、审核人、编辑等） |
| `attachments` | `[{ name, url, file?, bytes?, sha256?, download_status?, download_error? }]` |
| `has_detail` | 是否已有可用详情（正文 / 附件 / 发布信息） |
| `detail_status` | `pending` / `ok` / `failed` / `external` |
| `detail_attempts` / `detail_error` / `detail_next_retry_at` | 详情重试状态 |
| `first_seen_at` | 首次收录时间（后续不刷新） |
| `extra` | 数据源补充字段：`columns`、`column_id`、`published_at`、`redirected_from` |

`generated_at` 只在内容变化时更新；内容没变时沿用旧值。`index.json` 的 `last_run` 每次都会更新。栏目 `fetched` 是成员计数（一条文章属于两个栏目时两边都计），因此各栏目之和可能大于 `item_count`。

## 只读查询接口

完整请求参数、响应字段、错误码与示例见 [接口文档](../../docs/公共信息镜像接口文档.md)。

| 方法与路径 | 说明 |
| --- | --- |
| `GET /healthz` | 进程存活、各数据源条数、最近状态 |
| `GET /api/sources` | 数据源列表与当前摘要 |
| `GET /api/sources/:id` | 单个数据源的 `index.json` 内容 |
| `GET /api/sources/:id/items?q=&group=&limit=20&offset=0&sort=date_desc` | 查询条目；`group` 按 `categories` 成员筛选 |
| `GET /api/sources/:id/items/:itemId` | 单条完整数据（含正文 HTML、发布信息、附件） |
| `GET /api/sources/:id/files/:name` | 已下载附件的本地副本（仅 download 模式且文件存在） |

所有接口只读；非 GET 返回 405。数据文件损坏或不一致时返回 500 JSON，不再伪装成空数据。数据文件更新后服务按 mtime 自动重载，无需重启。

## 控制台

`web/` 是原生单页静态资源，由 `serve` 直接托管：

- 左侧：数据源列表 + 发布状态（最近检查、数据快照、收录条数、耗时、本次变化、错误）。
- 主区：标题与简介、搜索框、四栏目筛选、排序、结果列表、加载更多。
- 详情弹窗：发布时间、发布信息、摘要、清洗后的富文本正文（表格可横向滚动、图片自适应）、附件、「打开原文」。
- 附件若已下载（元数据里有 `file`），链接指向本地副本；否则打开原站地址。

## 扩展新数据源

在 `sources/` 新建目录（目录名即 `id`），放置 `index.js`：

```js
'use strict';

module.exports = {
  id: 'my-source',
  name: '我的数据源',
  description: '一句话说明',
  homepage: 'https://example.edu.cn/',
  defaults: {},
  async crawl(ctx) {
    // ctx = { config, logger, dataDir, sourceDir, cacheDir }
    // 抓取/解析逻辑写在插件里；返回统一字段的 items
    return {
      items: [
        {
          id: '1', title: '示例', date: '2026-12-17',
          url: 'https://example.edu.cn/1', group: '公告', group_key: 'notice',
          categories: ['notice'], summary: '', content_text: '', content_html: '',
          meta: {}, attachments: [], has_detail: false,
        },
      ],
      groups: [{ key: 'notice', name: '公告', fetched: 1 }],
      stats: {},
    };
  },
};
```

需要瑞数防护的源可以用 `PoliteFetcher` + `SdenvSession`（见 `lib/sdenv-session.js`）；详情 HTML 可以复用 `lib/content.js` 的清洗与纯文本转换。归档合并、增量、上限、附件下载逻辑放在插件里，由插件自行决定策略。控制台与 API 只依赖统一字段，新源无需改前端。

更完整的插件契约见 [`lib/registry.js`](lib/registry.js) 与设计文档。

## 测试

```bash
npm test
```

当前 20 个测试：

- `test/jwc-parse.test.js`：教师通知、新闻、学院动态（`/_redirect` 外链）列表解析；普通通知、考试通知、纯 PDF 通知详情；
- `test/content.test.js`：正文 HTML 清洗（脚本/事件/危险链接/iframe 去除、相对地址补全、表格结构保留）与表格/列表/图片纯文本转换；
- `test/archive.test.js`：归档追加与栏目成员合并、旧数据兼容、上限裁剪、详情重试退避判断；
- `test/publish.test.js`：首次/重复发布时间戳稳定、空列表与条数下降保护、`allowShrink`、失败保留旧数据；
- `test/server.test.js`：插件自动发现、`/healthz`、来源/搜索/栏目/分页/详情、分类成员筛选、本地附件、错误返回、配置递归合并。

夹具来自真实抓取的公开页面，网页改版时先更新夹具再改解析。

## 部署

systemd 单元与 nginx 示例见 [`deploy/README.md`](deploy/README.md)：

- `mirror-crawl.timer`：每天 00:15、06:15，以及 07:15～21:15 每两小时抓一次（带随机延迟），首次自动全量、后续增量；
- `mirror-web.service`：只监听 `127.0.0.1:8787` 的只读控制台；
- 对外暴露时由 nginx / VPN / Basic Auth 负责访问控制。

## 已知边界

- 控制台与接口**没有登录与写操作**，默认只绑本机；对外访问请放在反向代理、VPN 或 Basic Auth 之后。
- 没有网页上触发抓取或改配置的入口；改参数改配置文件或命令行，重启用 systemd 服务。
- 「学院动态」条目指向各学院子站，子站使用各自不同的防护配置；只解析出原文地址、不抓外站详情（`detail_status: "external"`、`has_detail: false`）。教务处本站文章都会补详情。
- 归档是“首次发现时”的快照：源站修改或删除已收录文章时不会自动同步；需要回填/重扫用 `--mode full`，它只补入缺失项与待补详情，不清除旧归档。
- 默认 `attachments.mode=link`，不下载文件；需要离线副本时改为 `download` 并设置上限。
- 瑞数挑战依赖 sdenv 与 Node 环境；站点 VM 升级时可能需要同步更新依赖或会话逻辑。
