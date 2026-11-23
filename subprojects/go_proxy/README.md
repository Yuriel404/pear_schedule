# Go Proxy

与 Dart 网页代理**协议完全一致**的 Go 反代服务，供 Flutter Web 端绕过浏览器同源策略使用。
只转发到白名单里的学校站点，不配置白名单时拒绝所有代理请求。
协议规范、三份实现的对照与排障见 [`../../docs/Web代理.md`](../../docs/Web代理.md)。

## 接口

| 方法 | 路径 | 响应 |
| --- | --- | --- |
| `GET` | `/__proxy__/health` | `{ ok: true }` |
| `POST` | `/__proxy__/session` | `{ ok, hasActiveLogin }` |
| `POST` | `/__proxy__/request` | `{ statusCode, reasonPhrase, headers, bodyBase64, hasActiveLogin }` |
| `OPTIONS` | 任意 | `204` + CORS 头 |

请求 / 响应信封的字段定义见 `docs/Web代理.md` 第 2 节。

## 配置

| 参数 | 环境变量 | 说明 |
| --- | --- | --- |
| `--host` | | 监听地址，默认 `0.0.0.0` |
| `--port` | | 监听端口，默认 `8081` |
| `--allowed-targets` | `PROXY_ALLOWED_TARGETS` | 允许代理访问的目标源，逗号分隔。为空时拒绝所有代理请求，health 和 session 接口照常可用 |
| `--allowed-origins` | `PROXY_ALLOWED_ORIGINS` | 允许跨域调用本服务的网页源，逗号分隔。为空时只接受不带 `Origin` 的请求 |

命令行参数优先于环境变量。两个列表都写完整的源 `scheme://host[:port]`，按精确匹配，不支持通配符，不能带路径；省略端口时 https 按 443、http 按 80。

## 部署示例

```bash
export PROXY_ALLOWED_TARGETS="https://bkjw.njust.edu.cn,https://ids.njust.edu.cn,https://ehall2.njust.edu.cn,https://yjs.njust.edu.cn,https://error.njust.edu.cn"
export PROXY_ALLOWED_ORIGINS="https://course.simpleclover.top"
go build -o njust_go_proxy .
./njust_go_proxy --host=127.0.0.1 --port=8081
```

`PROXY_ALLOWED_ORIGINS` 换成网页前端实际的访问地址。如果前端经 `tool/web_server.dart` 同源转发（转发时不带 `Origin`），可以不设：

```bash
dart run tool/web_server.dart --host=0.0.0.0 --port=8080 --proxy-server-base-url=http://127.0.0.1:8081
```

此时浏览器只跟 `:8080` 打交道，`:8081` 不必对外暴露。

本地调试：

```bash
go run . --allowed-targets=https://bkjw.njust.edu.cn,https://ids.njust.edu.cn
```

## 安全行为

- 目标地址和每一跳重定向都要在白名单内，最多跟随 10 次重定向；跳到别的源时丢弃客户端自带的 `Cookie`、`Authorization`、`Host`。
- 建立连接时再解析一次域名，解析到回环、内网（RFC1918 / ULA）、链路本地、CGNAT、组播、未指定地址或 IPv4 映射地址时拒绝。
- 不读取 `HTTP_PROXY` / `HTTPS_PROXY`，直接连接目标站。
- 带 `Origin` 但不在白名单的请求（含 OPTIONS 预检）返回 403，且不返回 `Access-Control-Allow-Origin`。
- 目标站 Cookie 只保存在每个代理会话自己的 Cookie 罐里；`hasActiveLogin` 表示罐里还有未过期、非空的 `JSESSIONID`。
- 代理会话 Cookie 为 `njust_schedule_proxy_session`，`HttpOnly`、`SameSite=None`、HTTPS 下加 `Secure`，并带与 TTL 一致的 `Max-Age`（每次有效请求重新下发，即滑动续期）；会话 ID 为 24 字节随机数的 base64url。非 HTTPS 调试时退化为 `SameSite=Lax`，因为浏览器会丢弃不带 `Secure` 的 `SameSite=None` Cookie。
- 会话空闲 TTL 默认 12 小时，服务端清理和浏览器 Cookie 有效期共用这个值；用 `PROXY_SESSION_TTL`（`time.ParseDuration` 语法，如 `24h`）覆盖。会话仍只存在进程内存，重启即失效。
- 响应头只透传 `content-type` / `location` / `cache-control`；上游请求超时 40 秒。

## 与 CF Workers 版的差异

- 本版错误返回真实的 `4xx` / `5xx`；CF 版一律返回 `200` + `{error}`；
- 本版 `followRedirects` 缺省为 `false`（Go 零值），Dart 本地版缺省为 `true`；
- 本版无请求体大小上限，CF 版为 8 MB；
- 本版会话在进程内存中，重启即失效；CF 版存在 Durable Object 里，可跨实例存活。

## 日志

会打印 `[proxy][session]` / `[proxy][request]` / `[proxy][response]` 三类日志，
包含 `method` 与完整 `url`，**不含请求体与 Cookie**。

## 测试

```bash
go vet ./...
go test -race ./...
```
