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
| `PUBLIC_BASE_URL` | 空 | 对外域名，用于拼短链；留空按请求头推断 |

## 日历短链

课表可以渲染成 .ics 并给出短链（默认 60 分钟有效），供课表机器人抓取：

```
POST /api/v1/ics/shares   {"owner":"","payload":{...}}
GET  /s/<code>.ics
```

文件默认写在 `data/ics-files/`。在管理后台「设置 → 日历短链存储」可以切换到
兼容 S3 的对象存储（AWS S3、Cloudflare R2、MinIO 等），需要该密钥具备
PutObject、GetObject、DeleteObject 权限。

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
