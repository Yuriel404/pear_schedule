# Go Proxy

一个与当前 Dart 网页代理协议兼容的 Go 反代服务。

接口：

- `POST /__proxy__/session`
- `POST /__proxy__/request`
- `GET /__proxy__/health`

启动：

```bash
go run . --host=0.0.0.0 --port=8081
```

如果要让 `tool/web_server.dart` 把网页代理请求转发到这个 Go 服务，可以这样启动网页静态服务：

```bash
dart run tool/web_server.dart --host=0.0.0.0 --port=8080 --proxy-server-base-url=http://127.0.0.1:8081
```

编译：

```bash
go build -o njust_go_proxy .
```

该服务会：

- 维护自己的代理会话 Cookie：`njust_schedule_proxy_session`
- 在服务端保存目标站 Cookie
- 按现有前端协议返回 `statusCode / reasonPhrase / headers / bodyBase64 / hasActiveLogin`
