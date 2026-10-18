# Go Proxy

一个与当前 Dart 网页代理协议兼容的 Go 反代服务。只转发到白名单里的学校站点，不配置白名单时拒绝所有代理请求。

接口：

- `POST /__proxy__/session`
- `POST /__proxy__/request`
- `GET /__proxy__/health`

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
- 代理会话 Cookie 为 `njust_schedule_proxy_session`，闲置 2 小时后清理。

## 测试

```bash
go vet ./...
go test -race ./...
```
