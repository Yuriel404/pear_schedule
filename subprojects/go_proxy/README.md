# Go Proxy

与 Dart 网页代理**协议完全一致**的 Go 反代服务，供 Flutter Web 端绕过浏览器同源策略使用。
协议规范、三份实现的对照与排障见 [`../../docs/WEB_PROXY.md`](../../docs/WEB_PROXY.md)。

## 接口

| 方法 | 路径 | 响应 |
| --- | --- | --- |
| `GET` | `/__proxy__/health` | `{ ok: true }` |
| `POST` | `/__proxy__/session` | `{ ok, hasActiveLogin }` |
| `POST` | `/__proxy__/request` | `{ statusCode, reasonPhrase, headers, bodyBase64, hasActiveLogin }` |
| `OPTIONS` | 任意 | `204` + CORS 头 |

请求 / 响应信封的字段定义见 `docs/WEB_PROXY.md` 第 2 节。

## 启动与编译

```bash
go run . --host=0.0.0.0 --port=8081    # 默认 0.0.0.0:8081
go build -o njust_go_proxy .           # 编译单文件
```

参数：

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `--host` | `0.0.0.0` | 监听地址 |
| `--port` | `8081` | 监听端口 |

## 与 `tool/web_server.dart` 配合

把静态站托管与代理分开部署时，让 Dart 侧把 `/__proxy__/*` 转发到本服务：

```bash
dart run tool/web_server.dart --host=0.0.0.0 --port=8080 \
  --proxy-server-base-url=http://127.0.0.1:8081
```

此时浏览器只跟 `:8080` 打交道，`:8081` 不必对外暴露。

## 这个服务会做什么

- 维护自己的代理会话 Cookie：`njust_schedule_proxy_session`（`HttpOnly`，`SameSite=None`，
  HTTPS 下加 `Secure`；会话 ID 为 24 字节随机数的 base64url）；
- 在服务端保存目标站 Cookie（标准 `net/http/cookiejar`，**不回传浏览器**）；
- 按现有前端协议返回 `statusCode / reasonPhrase / headers / bodyBase64 / hasActiveLogin`；
- 响应头只透传 `content-type` / `location` / `cache-control`；
- 会话空闲 2 小时后由 `cleanupLoop()` 每 10 分钟清理一次；
- 上游请求超时 40 秒。

## ⚠️ 安全提示：本实现没有域名白名单

`main.go` 只校验 `url` 能否解析出 host，**不限制目标域名**。部署在公网且没有前置防护时，
它就是一个开放代理，会被扫描器当作跳板滥用。

对比另外两份实现：

- `tool/web_server.dart`：硬编码 `_allowedProxyHosts`，白名单外返回 `403`；
- `subprojects/cf-proxy/`：读 `ALLOWED_HOSTS` 环境变量，未配置时放行。

如果要长期公网使用这一份，建议补一个等价的 `ALLOWED_HOSTS` 校验，或用反向代理 / 防火墙
限制入口。细节见 `docs/WEB_PROXY.md` 第 5.1 节。

## 与 CF Workers 版的差异

除白名单外，还有几处行为不同（完整对照见 `docs/WEB_PROXY.md` 第 5 节）：

- 本版错误返回真实的 `4xx` / `5xx`；CF 版一律返回 `200` + `{error}`；
- 本版 `followRedirects` 缺省为 `false`（Go 零值），Dart 本地版缺省为 `true`；
- 本版无请求体大小上限，CF 版为 8 MB；
- 本版会话在进程内存中，重启即失效；CF 版存在 Durable Object 里，可跨实例存活。

## 日志

会打印 `[proxy][session]` / `[proxy][request]` / `[proxy][response]` 三类日志，
包含 `method` 与完整 `url`，**不含请求体与 Cookie**。
