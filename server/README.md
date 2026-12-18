# 课表分享服务

本站分享码与 WakeUp 分享口令解析服务，含管理后台。协议与设计说明见
`../docs/分享码协议与后端设计.md`。

## 运行

```bash
go run . -addr :8080 -data ./data
```

或编译成单文件：

```bash
go build -o njshare .
./njshare -addr :8080 -data ./data
```

首次启动会生成 `data/config.json`，其中 `adminToken` 用于登录
`http://127.0.0.1:8080/admin`。

## 环境变量

| 变量 | 默认 | 说明 |
| --- | --- | --- |
| `ADDR` | `:8080` | 监听地址 |
| `DATA_DIR` | `./data` | 数据目录 |
| `ADMIN_TOKEN` | 空 | 覆盖配置文件中的管理口令 |
| `WAKEUP_API_HOST` | `https://api.wakeup.fun` | WakeUp 接口地址 |
| `WAKEUP_ANTISPAM_HOST` | 同 `WAKEUP_API_HOST` | anti-spam 地址 |
| `WAKEUP_ANDROID_ID` | `0000000000000000` | 请求使用的设备标识 |

`PUBLIC_BASE_URL` 已迁到管理后台「设置 → 分享参数 → 公开访问基址」，写入
`config.json` 的 `publicBaseUrl`，保存后立即生效。留空时按请求的
`Host` / `X-Forwarded-*` 推断；本地存储带反代前缀时填
`https://cxk.njust.store/files`。S3 公网直链地址仍在「日历短链存储」的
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
- 上传入口当前仍为匿名接口，公网部署建议增加账号、人机验证或网关全局配额。
- 使用内容存储需要 S3 密钥具备 `ListObjectsV2` 权限。

同一份 S3 配置还可以用于保存分享码、分享正文和房间快照：在「分享码与房间内容存储方式」
选择「兼容 S3 的对象存储」即可，对象分别落在
`<s3PathPrefix>/content/shares/`、`<s3PathPrefix>/content/shares/payloads/`
与 `<s3PathPrefix>/content/rooms/`、`<s3PathPrefix>/content/rooms/snapshots/` 下。
保存前会写入/删除一个探针对象验证连通性，并把当前内存中的元数据与直传对象迁移到新后端；
不需要额外准备数据库。对象存储中的内容仍是短有效期数据，清理协程会照常删除过期对象。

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

6 位数字房间号，多人各自上传课表快照，客户端在本地算共同空闲：

```
POST   /api/v1/rooms                              {"nickname":"","snapshot":{...}}
POST   /api/v1/rooms/{code}/members               {"nickname":"","snapshot":{...}}
GET    /api/v1/rooms/{code}
PUT    /api/v1/rooms/{code}/members/{id}          {"token":"","snapshot":{...}}
DELETE /api/v1/rooms/{code}/members/{id}          {"token":"","actor":""}
DELETE /api/v1/rooms/{code}                       {"token":"","memberId":""}
```

默认 12 小时有效、最多 12 人。房主可移除成员或解散；房主退出时房主身份转给最早加入的成员。

限流优先按请求头 `X-Client-Id`（32 位十六进制，由客户端每次启动随机生成，仅用于限流分摊）计算；
缺失或格式不合法时回退到客户端 IP。另保留一层额度为单客户端 100 倍的 IP 兜底上限，
避免共享校园网出口的数百名学生共用同一份低配额。

## 测试

```bash
go test ./...
```

测试向量来自 Python 参考实现的实测产物，用于保证私有 DES、signB 解密、
RC4 密钥派生与请求密文逐字节一致；S3 签名用 AWS 官方文档的示例向量校验。

## 部署

```bash
docker build -t njshare .
docker run -d --name njshare -p 8080:8080 -v /srv/njshare:/data njshare
```

反向代理需要转发 `X-Forwarded-For` 与 `X-Forwarded-Proto`，限流按前者首个地址
计算，短链域名按后者推断。数据目录包含 `config.json`、`storage.json`、
`shares/`、`ics-links/`、`ics-files/`、`audit.jsonl`，备份整个目录即可。
