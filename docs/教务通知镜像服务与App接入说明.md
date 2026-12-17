# 教务通知镜像服务与 App 接入说明

记录时间：2026-12-17

本文记录当前选择的**读取 API 架构**（不改为纯静态分片），包括服务端实现、接口规约、App 接入方式、优缺点与安全设计。部署说明另见 [`tools/njust-mirrors/deploy/README.md`](../tools/njust-mirrors/deploy/README.md)，完整接口字段见 [`公共信息镜像接口文档.md`](公共信息镜像接口文档.md)。

## 0. 当前服务器部署实况（快照时间：2026-12-17 19:51 CST）

本文件同时部署在服务器 `/www/wwwroot/jwc-info.njust.store/MAINTAINERS.md`（`root:root`，权限 `600`）。nginx 对该路径显式返回 `404`，文件虽然位于站点目录，但**不能被 Web 读取、链接或索引**，仅 root 可通过 SSH 查看。

### 0.1 主机与服务位置

| 项目 | 当前值 |
| --- | --- |
| 主机 | `190.92.210.56`（`SIN-HW-Web-01`），Debian 11，系统时区 Asia/Shanghai |
| 部署方式 | 宝塔 nginx + systemd；Node 查询服务只监听本机 `127.0.0.1:8787` |
| 应用目录 | `/opt/njust-mirrors`（`njust-mirrors:njust-mirrors`，目录权限 `750`） |
| 运行用户 | `njust-mirrors`（系统用户，无登录 shell） |
| Node 运行时 | `/usr/local/bin/node`，v22.16.0（从原 nvm 版本复制，供 systemd 使用） |
| 依赖版本 | `cheerio 1.2.0`、`sdenv 1.1.3`；`package-lock.json` 已存在；`njust-mirrors` 包版本 `0.1.0` |
| 抓取器代码 | `/opt/njust-mirrors/bin/mirror.js`、`lib/`、`sources/jwc-notices/`、`web/`、`node_modules/` |
| 数据目录 | `/opt/njust-mirrors/data/jwc-notices/` |
| 当前数据 | `items.json` 446 万字节（约 4.3 MB）、`index.json` 约 3.0 KB；`cache/` 下为可清理的详情 HTML 缓存 |
| sdenv 垫片 | `node_modules/sdenv/build/Release/documentAll.js` 已预先生成（systemd 运行时 `/opt/njust-mirrors` 只读，不能再写垫片） |
| 配置文件 | 服务器上没有 `config.json`，使用插件默认配置（见 0.3） |
| systemd 单元 | `/etc/systemd/system/mirror-web.service`、`mirror-crawl.service`、`mirror-crawl.timer` |
| 控制台静态目录 | `/www/wwwroot/jwc-info.njust.store/`：`index.html`、`assets/`、`favicon.svg`；`.user.ini` 为宝塔原本文件；`MAINTAINERS.md` 为本文（权限 600） |
| nginx 主 vhost | `/www/server/panel/vhost/nginx/jwc-info.njust.store.conf`（宝塔生成，含 HTTP→HTTPS、证书、PHP include 等，未手工改动） |
| nginx 扩展配置 | `/www/server/panel/vhost/nginx/extension/jwc-info.njust.store/mirror.conf`（只读 API 反代 + 安全头 + 屏蔽本文） |
| 仓库中的对应配置 | `tools/njust-mirrors/deploy/nginx-jwc-info.conf`、`deploy/*.service`、`deploy/*.timer` |
| HTTPS 证书 | `/www/server/panel/vhost/cert/jwc-info.njust.store/fullchain.pem` 与 `privkey.pem`（宝塔管理） |
| 日志 | journald：`mirror-web.service`、`mirror-crawl.service`；nginx：`/www/wwwlogs/jwc-info.njust.store.log`、`.error.log` |
| 公网入口 | `https://jwc-info.njust.store/`（控制台）、`https://jwc-info.njust.store/api/...`（API） |
| DNS/CDN | 域名 CNAME 到阿里云 ESA CDN（`jwc-info.njust.store.a1.initah.com`）；未修改 CDN 配置。公网 API 曾观察到 `cache-control: max-age=3600`，源站 Node 返回 `no-store`，排查更新延迟时需先看 CDN |

### 0.2 运行情况（2026-12-17 19:51 CST 快照）

| 检查项 | 状态 |
| --- | --- |
| `mirror-web.service` | **active (running)**，PID `2067290`，19:35:06 CST 启动；用户 `njust-mirrors`；systemd `MemoryCurrent≈51.8 MB`，ps RSS≈95 MB，CPU 占用约 0% |
| 查询进程命令 | `/usr/local/bin/node /opt/njust-mirrors/bin/mirror.js serve --host 127.0.0.1 --port 8787` |
| 端口 | Node 仅监听 `127.0.0.1:8787`；nginx 监听 `0.0.0.0:80`、`0.0.0.0:443`（另有 IPv6 80） |
| nginx | nginx/1.31.7；master PID `985186`（root），两个 worker（www，约 96 MB/67 MB RSS），约 2 分钟前因 reload 重建 |
| `mirror-crawl.timer` | **active**；当前下一次触发 `2026-12-17 21:18:33 CST`（计划 21:15，内含随机延迟） |
| `mirror-crawl.service` | oneshot；最近一次 19:35:21～19:35:35 成功，耗时 14.2s；当前无抓取进程在跑 |
| `/healthz`（本机 8787） | `ok: true`，`jwc-notices` `item_count=352`，`last_status=ok`，`generated_at=2026-12-17T19:35:35+08:00` |
| 最近 API 日志 | 多条 `/api/...` 请求均为 `200`，未见 5xx 堆栈 |
| 数据内容 | 352 条：`ok=296`、`failed=3`（旧 `.psp` 限校内访问）、`external=52`（外站原文）、`pending=1`（外链待解析）；栏目成员 教师 192 / 学生 137 / 新闻 68 / 学院动态 6 |
| 公网验证 | `/` 与 `/api/sources/jwc-notices/items?limit=1` 均返回 200（经 CDN）；`/MAINTAINERS.md` 返回 404 |

查询服务健康状态可随时用以下命令复查：

```sh
systemctl is-active mirror-web.service mirror-crawl.timer
systemctl show mirror-web.service -p MainPID -p MemoryCurrent -p ActiveState
systemctl list-timers mirror-crawl.timer --all --no-pager
curl -sS http://127.0.0.1:8787/healthz
journalctl -u mirror-web.service -n 20 --no-pager
journalctl -u mirror-crawl.service -n 20 --no-pager
```

### 0.3 当前关键配置

**抓取配置（`sources/jwc-notices/index.js` 默认值，无 `config.json`）：**

- 栏目：`teacher`、`student`、`news`、`events` 全部启用；
- `mode: auto`（该栏目首次运行全量，之后增量）；
- `delayMs: 600`；`tokenTtlMs: 45000`；`detailCacheTtlMinutes: 720`；
- `maxPagesPerRun: 200`；`maxDetailAttempts: 5`；
- 归档上限：`maxTotalItems: 2000`、`maxItemsPerCategory: 1000`；
- 附件：`mode: link`（只存名称和 URL），`maxFilesPerItem: 10`、`maxFileBytes: 20971520`、`maxTotalBytes: 536870912`；允许扩展名 `.pdf/.doc/.docx/.xls/.xlsx/.ppt/.pptx/.zip/.rar/.7z/.txt/.csv`。

**systemd `mirror-web.service`：**

```ini
User=njust-mirrors
WorkingDirectory=/opt/njust-mirrors
ExecStart=/usr/local/bin/node /opt/njust-mirrors/bin/mirror.js serve --host 127.0.0.1 --port 8787
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/njust-mirrors/data
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
```

**systemd `mirror-crawl.service`：**

```ini
Type=oneshot
User=njust-mirrors
WorkingDirectory=/opt/njust-mirrors
ExecStart=/usr/local/bin/node /opt/njust-mirrors/bin/mirror.js crawl all
TimeoutStartSec=30min
Nice=10
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/njust-mirrors/data
```

**systemd `mirror-crawl.timer`：**

```ini
OnCalendar=*-*-* 00,06,07,09,11,13,15,17,19,21:15:00
RandomizedDelaySec=300
Persistent=true
Unit=mirror-crawl.service
```

按北京时间每天 10 次：00:15、06:15，以及 07:15～21:15 每两小时一次；实际执行有最多 5 分钟随机延迟。服务器时区为 Asia/Shanghai。

**nginx 扩展配置（`.../extension/jwc-info.njust.store/mirror.conf`）：**

- 在 server 级添加安全响应头：CSP（`default-src 'self'`、`script-src 'self'`、`style-src 'self'`、`img-src 'self' data: http: https:`、`connect-src 'self'`、`object-src 'none'`、`base-uri 'none'`、`form-action 'none'`、`frame-ancestors 'none'`）、`X-Frame-Options: DENY`、`Referrer-Policy: no-referrer`、`Permissions-Policy: camera=(), microphone=(), geolocation=()`、`X-Content-Type-Options: nosniff`；
- `location = /MAINTAINERS.md { return 404; }` 屏蔽本文；
- `location ^~ /api/` 反向代理到 `http://127.0.0.1:8787`，设置 Host/X-Real-IP/X-Forwarded-For/X-Forwarded-Proto，连接超时 5s、读取超时 60s；
- nginx 主 vhost 还包含 80→443 强制跳转、SSL 证书、`http2 on`、QUIC 443 和宝塔 PHP 8.2 include（PHP 不参与本服务请求）。

**变更/维护命令：**

```sh
# 修改 nginx 扩展配置后
/www/server/nginx/sbin/nginx -t -c /www/server/nginx/conf/nginx.conf
/etc/init.d/nginx reload

# 修改 systemd 后
systemctl daemon-reload
systemctl restart mirror-web.service
systemctl restart mirror-crawl.timer

# 手动立即抓取一次（仍按 auto/增量）
systemctl start mirror-crawl.service

# 数据/代码查看
ls -lh /opt/njust-mirrors/data/jwc-notices/
systemctl status mirror-web.service --no-pager
```

## 1. 总体架构

```text
systemd timer（或手动执行）
        │
        ▼
node bin/mirror.js crawl jwc-notices
  Node + sdenv 抓取 jwc.njust.edu.cn
        │ 解析、清洗、合并、上限裁剪
        ▼
tools/njust-mirrors/data/jwc-notices/
  ├─ index.json    数据源目录、栏目、统计、last_run
  ├─ items.json    统一条目（摘要 + 正文 + 附件元数据）
  └─ files/        可选：download 模式下的附件副本

node bin/mirror.js serve（只读）
  监听 127.0.0.1:8787
  ├─ /api/*        只读 JSON 查询 API
  ├─ /             控制台页面
  └─ /assets/*     控制台静态资源
        ▲
        │ nginx 反代 /api/ + 静态托管 web/
        │ https://jwc-info.njust.store
        ▼
Flutter App（教务通知功能）
  列表摘要 → 详情按需加载 → 附件/原文外链
```

设计原则：

- **抓取与查询分离**：`crawl` 批处理生成数据；`serve` 只读数据，不抓取、不写数据。
- **数据文件是唯一事实来源**：服务端从 JSON 文件读取，更新后按 mtime 自动重载。
- **App 只依赖稳定 API 模型**：页面/模型/仓储不依赖具体传输实现，以后若切换静态快照只需替换服务层。
- 当前**不采用**“纯静态月分片 + App 本地查询”：已评估，静态分片适合流量更大或完全不运行查询进程时再迁移，当前优先保留 API 能力（搜索、分页、按需详情）。

## 2. 数据来源与规模

- 学校：南京理工大学本科教务处 `https://jwc.njust.edu.cn`
- 栏目：
  - `teacher` 教师通知（1216）
  - `student` 学生通知（1217）
  - `news` 新闻（1218）
  - `events` 学院动态（1219，跳转到各学院子站）
- 当前归档（2026-12-17 全量首抓）：
  - 35 个列表页、403 行，按文章 ID 去重后 **352 条**；
  - 栏目成员计数：教师通知 192、学生通知 137、新闻 68、学院动态 6；同一条可属于多个栏目（当前 51 条跨栏目）；
  - 详情：299 条尝试，296 条成功；3 条旧 `.psp` 页面仅限校内访问失败；52 条外站原文（学院动态等）；1 条外链未解析；
  - 116 条正文含表格，175 条带附件；
  - `items.json` 约 4.3 MB（其中 `content_html` 约 2.5 MB、`content_text` 约 1.2 MB）；`index.json` 约 3 KB；详情缓存目录另计。

## 3. 数据模型

### 3.1 条目 `item`

统一字段（详情接口和 `items.json`）：

| 字段 | 说明 |
| --- | --- |
| `id` | 稳定文章 ID；普通文章取链接 `/c<栏目>a<文章>/page.htm` 的 `a` 部分；`/_redirect` 取 `articleId`；解析不到时退回完整 URL |
| `title` / `date` / `url` | 标题、日期、原文链接（外链已解析为最终地址） |
| `group` / `group_key` | 主栏目名称 / 主栏目键 |
| `categories` | 所属栏目成员列表；分类筛选按成员判断 |
| `summary` | 页面 `meta description` 摘要，可为空 |
| `content_text` | 正文纯文本；表格按「单元格 \| 单元格」逐行输出，列表以 `- ` 开头，图片为 `[图片：alt]` |
| `content_html` | 清洗后的正文 HTML，保留表格/列表/图片/链接；内嵌 PDF 播放器会被替换为不含脚本的 `<span data-jwc-pdf-url="..." data-jwc-pdf-title="..."></span>` 占位；只存清洗结果，不存原始危险 HTML |
| `meta` | 发布部门、发布者、发布时间、作者、审核人、编辑等键值（不收录浏览次数） |
| `attachments` | 附件元数据；默认 `{name,url}`；下载模式增加 `file/bytes/sha256/download_status/download_error` |
| `has_detail` | 是否已有可用详情 |
| `detail_status` | `pending` / `ok` / `failed` / `external` |
| `detail_attempts` / `detail_error` / `detail_next_retry_at` / `detail_fetched_at` | 详情重试与失败状态 |
| `first_seen_at` | 首次收录时间（后续不刷新） |
| `extra` | `columns`、`column_id`、`published_at`；外链解析过时有 `redirected_from` |

旧条目可能保留历史字段 `last_seen_at`，新代码不再写入或刷新。

### 3.2 `index.json`

包含 `schema_version`、数据源信息、`generated_at`、`item_count`、`group_count`、`groups[]`（`total/per_page/total_pages/fetched/new_items`）、`stats`（本轮模式、页数/行数、新增、裁剪、重定向、详情、附件、分类别统计）和 `last_run`（`status`、起止时间、耗时、`changed`、错误）。

`generated_at` 只在条目内容变化时更新；`last_run` 每次检查都更新。抓取失败只改 `last_run.status=error`，保留旧 `items.json` 与旧 `generated_at`。

## 4. 抓取实现

### 4.1 瑞数与列表

- `lib/fetcher.js`：`PoliteFetcher`，进程内节拍限速（默认 600ms）、UA/Cookie/Referer、超时、磁盘缓存、`maxBytes` 流式大小上限。
- `lib/sdenv-session.js`：挑战页 → 服务端 Cookie → 内联 VM JS → sdenv 执行 → Token 轮询；Token 45 秒续期；202/412/内容标记缺失时续期重试一次；缓存先校验页面内容标记再使用；同域重定向最多 5 跳（http 自动升级回 https，拒绝跨域）。
- 已处理的问题：教师通知第 11 页起 `.htm` 会 301 到 `.psp`，由会话层同域跟随。

### 4.2 栏目与增量

- 首次（栏目归档为空或 `--mode full`）翻完所有列表页；
- `mode=auto` 时，有归档的栏目进入增量：从第 1 页开始，当前页出现新的栏目归属就继续下一页，遇到整页没有新增就停止；
- 列表合并只追加：新文章创建 `pending` 条目，已有文章只补栏目归属，不改标题/日期/正文/附件；
- 任意列表页失败、首页非预期为空、缺少 `total_pages` 或超过 `maxPagesPerRun`（默认 200）直接中止整轮，不发布半截数据。

### 4.3 栏目动态与上限

- 学院动态等 `/_redirect` 条目解析同域跳转（只允许 `http/https` 且主机属于 `njust.edu.cn`）；外站条目 `detail_status=external`，不抓外站详情；
- 归档上限（默认总量 2000、每栏目 1000）：先按栏目裁剪归属，再按总量裁掉最旧条目；只有裁剪导致缩量时才允许 `allowShrink`；
- 附件默认 `link` 模式只存名称和地址；`download` 模式受扩展名白名单、每篇数量、单文件 20MB、总量 512MB 限制，并清理未被引用的孤立文件。

### 4.4 详情与重试

- 待抓条件：教务处文章 URL、`detail_status != ok`、到达重试时间；
- 成功后写入 `content_text/content_html/meta/attachments`，`detail_status=ok`；
- 失败记录错误并按 `15 分钟 × 2^(attempts-1)`（上限 24 小时）退避；单条最多 `maxDetailAttempts`（默认 5）次，保留已有内容；
- 详情缓存在 `cache/`，启动时清理超过 `detailCacheTtlMinutes`（默认 12 小时）的文件。

### 4.5 正文清洗与发布

- `lib/content.js`：白名单标签/属性清洗，移除 `script/style/iframe/object/embed/form/input` 等标签和所有 `on*`、`style`、`srcdoc` 属性；链接/图片补绝对地址；限制为 http/https（链接另允许 mailto）；保留表格 `colspan/rowspan` 等结构属性；仅允许 `span` 上的安全 PDF 占位属性 `data-jwc-pdf-url` / `data-jwc-pdf-title`，并在清洗时再次校验 PDF URL；
- `sources/jwc-notices/parse.js` 解析 `wp_pdf_player` 与 PDF iframe 时，把播放器节点原位替换为上述安全占位；同一 PDF 仍按原逻辑提取到 `attachments`；
- 控制台再次做客户端白名单清洗；但 App 不会把 `content_html` 当 HTML 执行，而是解析成文本、图片、表格、内嵌 PDF 块；
- `lib/publish.js`：先写临时文件再 rename；空列表、非裁剪导致的条数下降会拒绝覆盖；两份文件写入顺序为 `items.json` 再 `index.json`。

## 5. 接口规约

完整字段/示例/错误码见 [`公共信息镜像接口文档.md`](公共信息镜像接口文档.md)。当前核心契约如下。

### 5.1 端点

| 方法与路径 | 说明 |
| --- | --- |
| `GET /healthz` | 进程存活与数据源摘要 |
| `GET /api/sources` | 数据源列表 |
| `GET /api/sources/{sourceId}` | 数据源目录、栏目、统计、`last_run` |
| `GET /api/sources/{sourceId}/items` | 列表摘要查询 |
| `GET /api/sources/{sourceId}/items/{itemId}` | 单条完整详情 |
| `GET /api/sources/{sourceId}/files/{name}` | 下载模式附件本地副本 |
| `GET /`、`/assets/*` | 只读控制台 |

只支持 GET；其他方法返回 405。没有写入、登录、上传、触发抓取接口。

### 5.2 列表查询参数

| 参数 | 规则 |
| --- | --- |
| `q` | 关键词，最多 200 字符；空白分词后全部命中（不区分大小写）；范围为标题、摘要、`content_text`、栏目、`meta` 值、附件名 |
| `group` | 栏目键（`teacher/student/news/events`），按 `categories` 成员匹配，非主栏目也命中；最多 80 字符 |
| `limit` | 默认 20，最大 100；非法值回落 20 |
| `offset` | 默认 0；非法或负数回落 0 |
| `sort` | `date_desc`（默认）/ `date_asc` / `title_asc`；未知值回落日期倒序 |

响应为 `{source,total,offset,limit,items,has_more}`；列表 `items` 只含摘要字段（`id,title,date,url,group,group_key,categories,summary,has_detail,attachments_count`），不含正文。详情接口返回 `{source,item}`。

### 5.3 时间与错误

- `generated_at` 表示数据快照变化时间；`last_run.finished_at` 表示最近一次检查时间；
- 未知源 → `404 {"error":"未知数据源"}`；未知条目/附件 → `404 {"error":"没有这条数据"}` / `{"error":"没有这个文件"}`；非 GET → 405；数据文件损坏或索引/条目不一致 → `500 {"error":"数据读取失败：…"}`；
- API JSON 响应带 `Cache-Control: no-store`、`X-Content-Type-Options: nosniff`、`Referrer-Policy: no-referrer`、`Access-Control-Allow-Origin: *`；
- 控制台静态页面额外带 CSP、`X-Frame-Options: DENY`、`Permissions-Policy`。

## 6. App 接入方式

### 6.1 端点配置

`lib/services/remote_endpoints.dart`：

```dart
static const String jwcNoticesBaseUrl = String.fromEnvironment(
  'JWC_NOTICES_BASE_URL',
  defaultValue: 'https://jwc-info.njust.store',
);
```

- 默认走正式部署 `https://jwc-info.njust.store`；
- 本地联调：构建/运行 Web、桌面或模拟器时用 `--dart-define=JWC_NOTICES_BASE_URL=http://127.0.0.1:8787` 覆盖默认地址，不影响正式构建；
- Android 模拟器访问宿主机用 `http://10.0.2.2:8787`；真机需填宿主机局域网地址或使用正式 HTTPS 域名；
- `JwcNoticesService` 负责请求与解析，默认走 `managedHttpClient`（content 车道），支持测试注入 `MockClient`；
- `JwcNoticesRepository` 负责列表/详情缓存、详情记忆缓存、新通知本地状态，并保存当前数据版本（服务端 `generated_at`）。

### 6.2 页面与功能

- 应用中心入口：`feature_entries.dart` 注册 `id: jwc-notices`、label `教务通知`；`feature_launcher.dart` 延迟加载 `JwcNoticesPage`；
- 原生列表页：栏目筛选（全部 + `groups` 返回的栏目）、关键词搜索（服务端 `q`）、下拉刷新、20 条分页、加载更多、空/错误状态（空态和错误态也可下拉刷新）；不显示顶栏刷新按钮和空态刷新按钮；列表卡片只展示标题、栏目、日期和附件数量，不显示抓取的 `summary` 摘要，也不放“查看原文”按钮，点击卡片进入原生详情；首屏加载使用脉冲骨架动画；
- 原生详情页：复用招聘信息详情页的布局与公共组件；标题和元信息胶囊放在卡片外，标题下方直接展示发布信息（不显示“发布信息”标题，不显示列表栏目/日期标签）；正文使用一个 `AppSectionCard`，附件使用同一风格的 `AppSectionCard`；正文卡片内的图片、PDF 预览不再套圆角卡片/AppSoftPanel；右上角使用“三点”菜单，包含“分享”（分享通知原始链接）和“查看原文”，底部保留“查看原文”按钮；不再展示列表用的 `summary` 摘要；支持下拉刷新；首屏加载使用脉冲骨架动画；对 `external/failed/pending` 给出说明并按状态回退原文；
- 原生正文：使用 `package:html` 把清洗后的 `content_html` 按原文顺序拆成文本、图片、表格、内嵌 PDF 内容块（不执行 HTML、不渲染任意标签）；正文段落之间保留 `\n\n` 并使用更大的段间距，段内 `<br>` 使用普通行距，行高 1.8，保证段落和分行可区分；表格优先按可用宽度自适应（常见手机宽度下 7～8 列以内也尽量不横向滚动），单元格自动换行，只有列数较多、无法保持可读时才启用横向滚动，并支持 `colspan/rowspan` 合并单元格；图片按原文位置插入，点击全屏查看，并过滤附件小图标；`content_html` 为空时才退回 `content_text` 纯文本；
- 内嵌 PDF：解析安全的 `span[data-jwc-pdf-url]` 占位为正文 PDF 块，在原文对应位置用 App 内原生 PDF 预览器展示（`pdfx`）；预览块使用 `AppSoftPanel`、横向分页视图和 clamp 滚动，页面不会越出视口，支持滑动或点击“上一页/下一页”翻页并显示“当前页 / 总页数”，支持缩放、全屏和加载失败重试；没有正文文字、只有 PDF 的通知也在文章页直接显示 PDF 预览；同一 PDF 仍保留在 `attachments` 中；
- 原生附件：图片附件直接打开图片预览；PDF 附件提供“应用内预览”并用 `JwcPdfViewerPage` 打开（同样带页码和点击/滑动翻页）；其它附件点击后先弹出操作菜单（“应用内预览 / 用其他应用打开 / 在浏览器中打开”），下载时显示文件名与进度弹窗；Android 下载完成后通过原生 `Intent.createChooser` 弹出系统应用选择器，由用户选择打开方式，没有可用应用时回退 `open_filex`/浏览器；下载失败、没有可用系统应用或平台不支持文件打开时给出明确提示，并提供“浏览器打开”的兜底操作，用户始终可通过“查看原文”查看原文页；
- “查看原文”：Android / iOS 使用 App 内 WebView 页面，复用 `WebViewBrowserShell`。标题栏优先显示当前网页 `document.title`（加载前用列表文章标题兜底），下方显示当前主机与可信提示；刷新、在浏览器打开、分享、全屏统一收进右上角“更多”菜单，全屏时保留退出全屏按钮；支持加载进度、加载失败重试和非 http/https 导航阻止，原站里的附件下载链接交给系统浏览器；其它原生平台或 Web 直接外部浏览器打开；
- Web 端：**只保留原生列表**，搜索/栏目筛选/分页/刷新/新通知标志仍可用；点击列表项直接在新标签页打开学校原文，不进入 App 详情页、不请求详情接口、不加载正文图片和附件；点击时更新已读状态。

### 6.3 请求版本与 CDN 缓存击穿

来源接口早上游目前返回 `Cache-Control: no-store`，但公网经过 CDN 后实际观察到 `max-age=3600`。为兼顾刷新及时性和 CDN 缓存命中，Flutter 请求按版本号参数处理：

1. 进入通知页、应用中心后台检查或刷新时，`JwcNoticesRepository.fetchSource()` 先请求：
   `GET /api/sources/jwc-notices?_t=<当前毫秒时间戳>`
   这一步只用于拿到最新的 `generated_at`，避免源目录被 CDN 旧缓存挡住；
2. 取得 `generated_at` 后作为 `_version`，列表请求带 `v=<generated_at>`（同时保留 `group` / `q` / `limit` / `offset` / `sort`），详情请求带 `v=<generated_at>`；
3. 同一版本内所有客户端 URL 相同，可命中 CDN；服务端数据更新后 `generated_at` 改变，URL 自动变化，生成新的 CDN 缓存 key，旧缓存不再命中；
4. 详情内存缓存的 key 带版本，数据更新后不会读取旧详情；`checkForNew()` 默认先刷新源目录再检查新通知；
5. `v` / `_t` 是未知查询参数，现有只读 API 解析逻辑会忽略；原站 WebView URL 不附加这些参数，保持原文地址不变。

### 6.4 新通知提示

本地状态 key：`jwc_notices_new_state_v1`，保存 `initialized`、`known_ids`（最多 1000）、`unread_ids`（最多 500）。

- 首次检查只建立已知 ID 基线，不把历史通知全部标成新；
- 之后检查 `limit=100` 的最新列表，出现未知 ID 时加入未读并持久化；
- 展示：
  - 应用中心入口角标数字、副标题“有 N 条新通知”；
  - 通知页横幅“有 N 条新通知待查看”+“全部已读”；
  - 列表项“新”标签与强调边框；
  - 刷新发现新条目时 Toast“发现 N 条新通知”；
- 打开详情、Web 端列表点击原文或原生列表“查看原文”都会调用 `markRead`，点“全部已读”清空未读；状态跨 App 重启保留；
- 进入应用中心时做一次 10 分钟节流的后台检查（失败静默），打开/刷新通知页时主动检查。

## 7. 部署形态（当前方案）

- 抓取：`systemd` timer 定时执行 `node bin/mirror.js crawl jwc-notices`（北京时间 00:15、06:15，以及 07:15～21:15 每两小时）；
- 查询：`systemd` 常驻执行 `node bin/mirror.js serve --host 127.0.0.1 --port 8787`；
- 展示：nginx 托管 `web/` 静态控制台，并把 `/api/` 反向代理到 `127.0.0.1:8787`；vhost 只对公网暴露 HTTPS 80/443 代理入口；
- 运行身份建议使用专用非 root 用户；Node 运行时需让服务用户可执行（或使用系统级 Node 路径）；
- 数据目录 `data/` 是唯一需要备份的可变数据；`cache/` 可删除；
- 部署前先执行 `node --test`，本地验证后重启查询服务；修改 nginx 后先 `nginx -t` 再 reload。

> 2026-12-17 已部署到 190.92.210.56（宝塔 nginx）：应用在 `/opt/njust-mirrors`，运行用户 `njust-mirrors`，Node 在 `/usr/local/bin/node`；控制台静态文件在 `/www/wwwroot/jwc-info.njust.store`，nginx 扩展配置 `.../extension/jwc-info.njust.store/mirror.conf` 提供 `/api/` 反代与安全响应头；`mirror-web.service`、`mirror-crawl.timer` 已启用。服务端首次增量抓取成功（352 条，14.2 秒），源站 HTTPS 与公网接口均已验证。CDN 侧配置未作修改。

## 8. 优点

- **App 流量小**：列表 20 条约 8 KB、100 条约 40 KB；详情按需加载（中位数约 7 KB，最大约 174 KB），适合移动网络；
- **服务端能力完整**：搜索覆盖正文/附件名、栏目成员筛选、排序分页都在服务端完成，App 不需要下载全量正文；
- **App 接入简单**：接口是纯 GET JSON，无登录态、无 Cookie、无签名；现有 App 模型和页面已按契约完成；
- **数据产物独立**：抓取失败不破坏旧快照；备份/回滚只需保存数据文件；无数据库迁移问题；
- **失败隔离**：列表失败整轮中止；详情失败保留旧内容并退避；数据损坏明确返回 500；
- **增长可控**：总量/栏目上限、详情缓存过期清理、附件大小与总量限制；
- **安全边界清晰**：只读、无写接口、无模板/命令执行；正文有服务端清洗 + 控制台二次清洗 + CSP 三层防护。

## 9. 缺点与已知限制

- **多一个常驻查询进程**：需要 systemd 管理 `serve` 和 nginx `/api/` 反代；进程挂了查询不可用（抓取不受影响），需要监控和自动重启；
- **单文件 `items.json` 随规模增长**：当前 4.3 MB 可接受；接近 2000 条时约 25 MB，服务端每次变更后需整体读取、列表/搜索扫描内存，长期流量大时不如静态分片/数据库；
- **没有增量/历史接口**：没有 `since`、ETag、条件请求或 API 版本前缀；App 每次列表请求走服务端，更新依赖 `generated_at`；
- **无推送通知**：新通知提示只在 App 内检查（进入应用中心/打开通知页），App 退出后不会系统推送；
- **元数据与正文质量受源站影响**：部分 `summary` 为空或由附件名生成；3 条旧页面仅限校内访问无法抓详情；52 条外站原文只有列表地址，需打开原文；
- **App 未渲染富文本表格**：使用 `content_text`，表格合并单元格排版丢失（数据仍保留在 `content_html`，控制台可用）；
- **默认不下载附件**：只存原站链接，外链可能受源站访问控制；下载模式有 SSRF/代理风险，需谨慎开启并限制目标域名/网络；
- **公开只读无鉴权**：接口默认只读公开数据，若服务器直接公网暴露需依赖 nginx/VPN/限流；CORS `*` 仅在无凭据前提下安全；
- **查询服务没有应用层限流**：建议在 nginx 层对 `/api/` 配置 `limit_req`，避免搜索请求打满单进程；
- **列表/详情的 `generated_at` / 更新时间语义不同**：`last_run` 每轮检查都会变，数据快照只在条目变化时变。

## 10. 安全设计（XSS / RCE 及相邻风险）

### 10.1 XSS

**数据进入路径**：源站 HTML → `parseDetail` → `sanitizeContentHtml`（服务端）→ `items.json` → API → 控制台（客户端二次清洗 + CSP）或 App（不渲染 HTML）。

1. **服务端白名单清洗** `lib/content.js`：
   - 只保留安全标签（段落、标题、列表、链接、图片、表格、引用、代码等）；
   - `script/style/iframe/object/embed/form/input/button/textarea/select/option/link/meta/base/template` 等整段丢弃；
   - 只保留安全属性（`href/src/alt/title`、表格 `colspan/rowspan/headers/scope` 等）；所有 `on*`、`style`、`srcdoc` 丢弃；
   - 链接只允许 `http/https/mailto`，图片只允许 `http/https`；相对地址用源站绝对地址补全；
   - 原文 HTML 不直接对外，`content_html` 存的是清洗结果。
2. **控制台二次清洗** `web/assets/app.js`：`template` 解析后用标签/属性白名单再次过滤，未知标签解包只留文字，危险 URL 去掉，外链加 `target=_blank rel="noopener noreferrer"`，图片加懒加载和 no-referrer；其余字段全部通过 `textContent` 写入 DOM，不拼 HTML 字符串。
3. **CSP 响应头**（静态控制台页面）：
   ```
   default-src 'self'; script-src 'self'; style-src 'self';
   img-src 'self' data: http: https:; connect-src 'self';
   object-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'
   ```
   即：即使清洗漏掉内联脚本/事件处理器，CSP 也会阻止执行；`X-Frame-Options: DENY` 防点击劫持/框架嵌套；`Referrer-Policy: no-referrer`；`Permissions-Policy` 禁用摄像头/麦克风/定位。
4. **JSON 响应**：`Content-Type: application/json; charset=utf-8`、`X-Content-Type-Options: nosniff`、`Cache-Control: no-store`；错误信息只含可读文本，不拼接 HTML。
5. **App 侧**：正文用 `SelectableText` 渲染从清洗后 HTML 解析出的文本块，表格用原生表格组件渲染（只解析结构，不执行 HTML/脚本）；不把原始 `content_html` 交给 WebView 或 HTML 渲染器；正文图片只从清洗后的 `<img src>` 提取 http/https 地址并由原生图片组件加载；附件只接受 http/https URL；“查看原文”使用带可信域名提示的 WebView 外壳（仅 Android/iOS），阻止非 http/https 导航，其它平台和 Web 回退外部浏览器。图片与附件失败不会影响正文展示，仍可查看原文。
6. 残留风险：正文中的图片来自源站，控制台会按 `http/https` 加载，存在正常的外部图片请求；仅允许图片，不允许脚本/iframe。以后若 App 要渲染富文本，必须在服务端清洗基础上使用禁止脚本的 WebView/渲染器，不能直接把原始 `content_html` 注入 WebView。

### 10.2 RCE 与危险执行面

1. **Web 服务只读且无执行入口**：`lib/server.js` 只支持 GET，没有上传、写文件、模板渲染、命令执行、SQL、动态 `require` 接口；查询参数只用于字符串比较、切片和 JSON 序列化。
2. **无用户可控的代码执行**：仓库中没有在请求路径调用 `child_process`/`exec`/`eval`/`new Function`；`sdenv` 的 VM 只在抓取进程执行源站挑战页脚本，`serve` 进程不加载/执行网页脚本。抓取进程按独立批处理运行，建议限制权限与资源。
3. **文件读取/路径穿越**：
   - 静态资源只接受固定路由和 `/assets/[A-Za-z0-9._-]+`，不使用用户路径拼接；
   - 附件路由：`sourceId` 必须在已注册数据源中，`fileName` 只允许 `[A-Za-z0-9._-]+`，`path.resolve` 后校验仍在 `<dataDir>/<source>/files/` 内，且用 `lstat` 拒绝符号链接/非普通文件；
   - 附件 MIME 由扩展名白名单映射，未知扩展名一律 `application/octet-stream` + `nosniff`；不提供 HTML/JS 执行类型。
4. **抓取侧边界**：
   - `/_redirect` 只跟随 `http/https` 且主机为 `njust.edu.cn`/子域名的跳转；
   - 正文 HTML 清洗后才入库；
   - 附件下载模式当前只下载正文解析出的附件 URL，会拒绝 `text/html` 响应并执行大小/总量上限；**默认 `link` 模式不下载**。若要正式开启下载模式，建议再加目标 host 白名单与出口网络限制，降低源站内容被篡改时的 SSRF 风险。
5. **运行与部署加固**：
   - `serve` 只监听 `127.0.0.1`，公网只暴露 nginx 的只读 `/api/` 反代和静态资源；
   - 推荐非 root 用户 + systemd 沙箱（`ProtectSystem=strict`、只读数据路径、`PrivateTmp` 等）；Node 依赖固定版本，`npm install --ignore-scripts`；
   - nginx 对 `/api/` 加限流（`limit_req`）和连接/请求体限制，尤其搜索参数 `q` 只限制 200 字符但每次搜索仍会扫描内存中的文本；
   - 不用把 `data/` 和源码目录作为 nginx 静态根目录，避免源码/配置/数据被意外静态暴露；
   - 若以后增加登录或 Cookie 鉴权，必须同时收紧 `Access-Control-Allow-Origin: *`（当前只读公开、无凭据，`*` 不携带 Cookie）。
6. **输入边界**：`q` 最多 200 字符、`group` 最多 80 字符、`limit` 1～100、`offset` 归一化为非负整数；归档上限 2000 条，避免内存无限增长。

### 10.3 其他防护

- 列表失败整轮不发布；发布用临时文件 + rename 原子写入；数据读取发现 `item_count` 与条目数量/时间不一致时直接返回 500，不把损坏数据当空数据；
- 抓取锁文件防止并发抓取；详情失败退避，抓取日志写 journald；
- 备份只需备份 `items.json`、`index.json`、可选 `files/` 与 `config.json`；缓存目录可删除。

## 11. 验证记录

- `tools/njust-mirrors`：`node --test` **20 项通过**（列表/详情解析、正文清洗与表格文本、归档合并与上限、发布保护、HTTP 服务/分类筛选/本地附件/数据损坏 500、配置递归合并、安全响应头断言）；
- Flutter 改动相关测试 **31 项通过**（教务通知服务、仓储新通知状态与持久化、通知页交互/详情、功能入口、应用中心布局回归）；
- `dart analyze lib`：新增代码无问题（仅项目原有 `agenda_entry.dart` 一条 info）；
- 内嵌数据与接口验证：352 条归档；栏目成员 192/137/68/6；详情 296 成功、3 失败、52 外站、1 外链待解析；控制台富文本表格渲染正常。

## 12. 后续演进（非当前范围）

- 若未来流量增大或希望去除常驻查询服务，可在同一抓取器增加版本化快照输出：
  - `manifest.json`（短缓存/`no-cache`）+ `releases/<version>/summaries.json` + `details/<id>.json`；
  - 文件名/路径带版本或内容哈希，长期缓存并保留最近 N 个版本；
  - App 改为读 `manifest → summaries → details`，服务端搜索可选改为 `search.json` 或保留轻量查询 API；
- 如保留 API，可下一步补：API 版本前缀/`schema_version`、`since` 或 `generated_at` 增量、ETag/条件请求、nginx 限流和监控告警。

## 13. 文件索引

- 镜像核心：[`tools/njust-mirrors/`](../tools/njust-mirrors/)
  - `bin/mirror.js`、`lib/{fetcher,sdenv-session,content,publish,dataset,server,registry}.js`
  - `sources/jwc-notices/{index,archive,parse}.js`
  - `web/` 控制台
- App：
  - `lib/models/jwc_notice.dart`
  - `lib/services/jwc_notices_service.dart`
  - `lib/repositories/jwc_notices_repository.dart`
  - `lib/views/jwc_notices_page.dart`
  - `lib/app/{feature_entries,feature_launcher,app_scope}.dart`
  - `lib/views/apps_page.dart`
  - `lib/services/remote_endpoints.dart`
- 接口文档：[`公共信息镜像接口文档.md`](公共信息镜像接口文档.md)
- 设计背景：[`公共信息镜像抓取与查询控制台.md`](公共信息镜像抓取与查询控制台.md)
