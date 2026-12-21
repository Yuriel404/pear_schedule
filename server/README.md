# 课表分享服务

本站分享码与 WakeUp 分享口令解析服务，含管理后台。分享码、房间/成员、日历短链的
元数据保存在 SQLite（`data/njshare.db`）；课表正文、快照与 `.ics` 文件仍保存在本地
目录或 S3 兼容对象存储。协议与设计说明见 `../docs/分享码协议与后端设计.md`。

## 运行

```bash
ADMIN_TOKEN="$(openssl rand -hex 24)" go run . -addr :8080 -data ./data
```

或编译成单文件：

```bash
go build -o njshare .
ADMIN_TOKEN="$(openssl rand -hex 24)" ./njshare -addr :8080 -data ./data
```

首次启动生成 `data/config.json`（运行参数，不含管理口令）和
`data/njshare.db`（SQLite：分享码、房间/成员、日历短链元数据、管理员口令哈希）。
管理口令必须由 `ADMIN_TOKEN` 环境变量或 `-admin-token` 参数提供一次；服务端用
bcrypt 哈希后写入 SQLite 的 `admin_users` 表，明文不落配置文件。之后可以从
`.env` 移除 `ADMIN_TOKEN`，后续启动只校验数据库中的哈希；重新在环境中设置
`ADMIN_TOKEN` 并重启即可重置口令。登录 `http://127.0.0.1:8080/admin`。
生产环境首次引导建议使用 root-only 的 systemd `EnvironmentFile`（例如
`/opt/njshare/.env`，权限 600），初始化完成后清空其中的明文口令。

## 环境变量

| 变量 | 默认 | 说明 |
| --- | --- | --- |
| `ADDR` | `:8080` | 监听地址 |
| `DATA_DIR` | `./data` | 数据目录 |
| `ADMIN_TOKEN` | 空 | 管理口令引导/重置值（首次启动必填一次）；只用于写入 SQLite 的 bcrypt 哈希，之后可移除 |
| `USER_CENTER_REQUIRED` | `false` | 是否强制写接口/房间接口校验用户中心令牌；当前版本默认关闭，设为 `true` 恢复 OAuth |
| `USER_CENTER_ISSUER` | `https://auth2.njust.store` | 梨课程用户中心（Casdoor）Issuer |
| `USER_CENTER_CLIENT_ID` | `c42fd7e2a1dca9af833a` | 客户端已使用的用户中心应用 Client ID，即验签 audience |
| `USER_CENTER_JWKS_ADDR` | 空 | 可选，服务器经 CDN 访问 JWKS 超时时直连源站地址（如 `ORIGIN_HOST:443`），仍校验用户中心域名证书；仅部署环境配置，程序不含固定 IP |
| `WAKEUP_API_HOST` | `https://api.wakeup.fun` | WakeUp 接口地址 |
| `WAKEUP_ANTISPAM_HOST` | 同 `WAKEUP_API_HOST` | anti-spam 地址 |
| `WAKEUP_ANDROID_ID` | `0000000000000000` | 请求使用的设备标识 |

`PUBLIC_BASE_URL` 已迁到管理后台「设置 → 分享参数 → 公开访问基址」，写入
`config.json` 的 `publicBaseUrl`，保存后立即生效。留空时按请求的
`Host` / `X-Forwarded-*` 推断。正式地址推荐
`publicBaseUrl = https://share.njust.store`，客户端默认
`SHARE_SERVICE_URL=https://share.njust.store`；`cxk.njust.store/files`
保留为兼容反代路径。S3 公网直链地址仍在「日历短链存储」的
`s3PublicBaseUrl` 中配置。

## 日历短链

课表可以渲染成 .ics 并给出短链（默认 60 分钟有效），供课表机器人抓取：

```
POST /api/v1/ics/shares   {"owner":"","payload":{...}}
GET  /s/<code>.ics
```

文件默认写在 `data/ics-files/`。在管理后台「设置 → 日历短链存储」可以切换到
兼容 S3 的对象存储（AWS S3、Cloudflare R2、MinIO 等），需要该密钥具备
PutObject、GetObject、DeleteObject 权限；使用内容存储时还需要 ListObjectsV2 权限。

S3 模式下，`POST /api/v1/ics/shares` 会优先直接返回对象存储链接（配置了
`s3PublicBaseUrl` 时返回公开域名，否则返回预签名 GET 链接），日历客户端不再经过
本服务。`/s/<code>.ics` 保留为兼容入口，会 302 到同一个直链。没有公开域名时，
每次创建/打开短链都会重新签发短期预签名地址，过期后由清理协程删除对象。

## 用户中心登录校验

当前版本默认 `USER_CENTER_REQUIRED=false`，使用原来的匿名分享/房间行为；OAuth
代码保留，修复后把该环境变量设为 `true` 并重启即可恢复强制登录。客户端同时需要
用 `--dart-define=SHARE_AUTH_ENABLED=true` 构建，才能携带账号中心 access_token。

开启后，分享码、房间、日历短链的写接口，以及全部房间接口，要求：

```http
Authorization: Bearer <梨课程用户中心 access_token>
```

服务端用 `https://auth2.njust.store/.well-known/jwks` 本地验证 RS256 JWT，断言
`iss`、`aud`、`exp`、`tag == "verified_student"`、`properties.student_id` 非空。
不使用 `/api/userinfo`，也不调用 `verify.njust.store`。已验证的用户 ID/学号写入
SQLite 的 `owner_user_id`、`owner_student_id`、`room_members.user_id`、
`room_members.student_id`；客户端可填的 owner/nickname 仍只作展示名。

分享码读取和 `/s/<code>.ics` 保持匿名，方便收件人打开；开启 OAuth 后房间读取也要求登录，当前匿名模式下按旧版公开访问。
同一已验证用户在同一房间只占一个席位。

## 分享码与房间直传

内容存储为 S3 时，客户端优先直传/直下正文与快照：

- 分享码：`POST /api/v1/shares/upload-url` 预分配码并返回带策略的预签名 POST
  表单字段（1 字节至 256 KB、`Content-Type=application/json`）；客户端直传课表
  JSON 后调用 `POST /api/v1/shares/{code}/complete` 登记。读取时
  `GET /api/v1/shares/{code}` 返回 `payloadUrl`（预签名 GET），客户端直下正文。
- 房间：`POST /api/v1/rooms/upload-url` 返回同样带 256 KB 与 JSON 类型策略的
  POST 凭证；建房、加入、更新成员时传 `snapshotUploadId`。读取房间时成员视图带
  `snapshotUrl`，客户端直下各成员快照。
- 日历：客户端本地渲染 `.ics` 后调用 `POST /api/v1/ics/upload-url` 获取
  POST 凭证（上限 4 MB、`Content-Type=text/calendar; charset=utf-8`），直传后调用
  `POST /api/v1/ics/{code}/complete` 登记。最终 `.ics` 由服务端复制并带
  `Content-Disposition: attachment`。
- 本地存储或服务端不支持预签名时，客户端自动退回内联 JSON 上传/下发。

## S3 安全配置

- **桶默认私有**：关闭公共读；客户端下载使用短期预签名 GET。
- 如果必须让 `.ics` 公开直链，只为最终 `.ics` 前缀配置公共读（或用独立 CDN/桶），
  明确拒绝 `uploads/`、`payloads/`、`snapshots/` 临时前缀的公开读。
- 给临时上传前缀（`uploads/` 等）配置生命周期规则，例如 24 小时后自动删除。
- S3 CORS 的 `AllowedOrigins` 只填实际业务域名，`AllowedHeaders` 允许
  `Content-Type`，`AllowedMethods` 只开 `POST`（公开读对象另需 `GET`）。
- 上传入口要求已验证学生 access_token，仍需保留账号/网关限流与全局配额。
- 使用内容存储需要 S3 密钥具备 `ListObjectsV2` 权限。

同一份 S3 配置还可以用于保存分享码、分享正文和房间快照：在「分享码与房间内容存储方式」
选择「兼容 S3 的对象存储」即可，对象分别落在
`<s3PathPrefix>/content/shares/`、`<s3PathPrefix>/content/shares/payloads/`
与 `<s3PathPrefix>/content/rooms/`、`<s3PathPrefix>/content/rooms/snapshots/` 下。
保存前会写入/删除一个探针对象验证连通性，并把 SQLite 中引用的当前正文与快照对象
复制到新后端；元数据留在 SQLite。旧版 JSON 元数据会在首次启动时自动迁移到
`data/njshare.db`。内容对象仍是短有效期数据，清理协程会照常删除过期对象。
S3 内容存储首次启动的旧数据迁移扫描需要 `ListObjectsV2` 权限，迁移完成后不再重复扫描。

## 管理后台

`/admin` 提供概览、趋势、审计筛选与导出、基础运行指标：

- 概览合并分享码、日历短链、房间三组统计；近 14 天趋势和本月汇总来自
  `data/stats.json` 的按天计数（每 15 秒刷盘一次）。
- `/admin/api/stats?days=30` 返回逐日指标与本月累计。
- `/admin/api/metrics` 返回 Go 版本、Goroutine、堆内存、GC 次数和数据目录占用。
- 审计日志支持按动作、分享码/房间号、IP、关键字和日期范围筛选；
  `/admin/api/audit/export` 可按当前筛选条件导出 CSV。
- 运行参数与存储配置保存后立即生效；会话 Cookie 在 HTTPS 或
  `X-Forwarded-Proto: https` 反代下带 `Secure`。

## 房间（一起找时间）

8 位数字房间号（显示时按 4+4 分组）+ 4 位数字访问密码（PIN），多人各自上传课表快照，客户端在本地算共同空闲：

```
POST   /api/v1/rooms                              {"nickname":"","snapshot":{...},"password":"1234","ttlMinutes":720}
POST   /api/v1/rooms/{code}/members               {"nickname":"","snapshot":{...},"password":"1234"}
GET    /api/v1/rooms/{code}                       Header: X-Room-Member-Id, X-Room-Token
PUT    /api/v1/rooms/{code}/members/{id}          {"token":"","snapshot":{...}}
DELETE /api/v1/rooms/{code}/members/{id}          {"token":"","actor":""}
DELETE /api/v1/rooms/{code}                       {"token":"","memberId":""}
```

PIN 使用 bcrypt 哈希保存，旧的无 PIN 房间按原 TTL 自然过期。默认 12 小时有效、最多 12 人。房主可移除成员或解散；房主退出时房主身份转给最早加入的成员。

创建房间时 `ttlMinutes` 可选：不传时沿用后台配置的默认有效期（15 至 1440 分钟）；传 `0` 表示永久有效，其它合法值为 15 至 43200 分钟（30 天）。永久房间以 `expires_at = 0` 保存，不参与过期清理和到期统计；已验证账号最多保留 3 个永久房间，匿名模式没有可信账号标识，沿用创建频率限制兜底。

当前 `USER_CENTER_REQUIRED=false` 时房间使用 PIN 保护，房间号本身不能直接读取；若开启 OAuth，已验证请求按用户 ID 限流并叠加 IP 兜底。

## 测试

```bash
go test ./...
```

测试向量来自 Python 参考实现的实测产物，用于保证私有 DES、signB 解密、
RC4 密钥派生与请求密文逐字节一致；S3 签名用 AWS 官方文档的示例向量校验。

## 部署

```bash
docker build -t njshare .
# 首次启动用 ADMIN_TOKEN 引导；数据库写入哈希后可移除 -e ADMIN_TOKEN
docker run -d --name njshare -p 8080:8080 \
  -v /srv/njshare:/data -e ADMIN_TOKEN='初始管理口令' njshare
```

反向代理需要转发 `X-Forwarded-For` 与 `X-Forwarded-Proto`，限流按前者首个地址
计算，短链域名按后者推断。数据目录包含 `njshare.db`（及 WAL 文件）、`config.json`、
`storage.json`、`ics-files/`、`shares/`（正文对象）、`rooms/`（快照对象）、
`audit.jsonl`、`stats.json`，备份整个目录即可；管理口令哈希在数据库 `admin_users` 中。
SQLite 运行中直接拷贝可能拿到不一致的 WAL 状态，正式备份前建议短暂停服，或使用
`sqlite3 /srv/njshare/njshare.db ".backup ..."` 热备。
