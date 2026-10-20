# Web 代理（解除浏览器跨域）子系统

面向维护者的完整说明：为什么需要它、协议长什么样、三份实现怎么选、Dart 客户端怎么接、上线前查什么。
运行 / 构建 / 发布流程见 [../README.md](../README.md)，分层职责见 [../ARCHITECTURE.md](../ARCHITECTURE.md)，本文不重复。

---

## 1. 为什么需要它

Web 端（`https://course.simpleclover.top`）直连学校 IDS 登录页时，浏览器报告响应缺少
`Access-Control-Allow-Origin`，请求被同源策略拦截（实测结论见 [../README.md](../README.md)
「Web 代理与直连测试结论」）。Android / iOS / 桌面端用 `dart:io` 的 `HttpClient`，不经过浏览器，
没有同源策略，直连即可。

所以：**只有 Web 端需要代理**。这个代理的职责被刻意压到最小 —— 把浏览器发不出去的跨域请求
在服务端代发，把结果原样带回，并在**自己的响应**上补上 CORS 头。

### 它不是通用反代，而是「信封式 RPC」

浏览器**不能**直接把目标 URL 写在路径里（那等于把代理做成开放跳板，且会撞上 Cookie 作用域）。
当前协议是：浏览器只能 `POST` 一个 JSON 信封到固定端点，真正的 `method` / `url` / `headers` /
`body` 全在信封里。

```text
浏览器 ──POST /__proxy__/request {method,url,headers,bodyBase64}──▶ 代理服务
                                                                   │ 服务端代发
                                                                   ▼
                                                              学校教务系统
浏览器 ◀──{statusCode,reasonPhrase,headers,bodyBase64}──────────────┘
```

好处：目标域名的 Cookie 全部留在服务端，浏览器只跟代理域名打交道，永远不会因为跨域而丢 Cookie。

---

## 2. 协议规范

三份实现（Go / Cloudflare Workers / Dart 本地服务）**共用同一套协议**，Dart 侧代码无需按实现改动。

### 2.1 端点一览

| 方法 | 路径 | 用途 | 成功响应 |
| --- | --- | --- | --- |
| `GET` | `/__proxy__/health` | 存活探测 / 能力探测 | `{ ok: true, ... }` |
| `POST` | `/__proxy__/session` | 初始化或重置代理会话 | `{ ok, hasActiveLogin }` |
| `POST` | `/__proxy__/request` | 代发一次目标请求 | 响应信封（见下） |
| `OPTIONS` | 任意 | CORS 预检 | `204 No Content` + CORS 头 |

`/health` 的附加字段各实现不同：CF 版返回 `runtime` / `manualRedirect` / `allowedTargetsConfigured` /
`allowedOriginsConfigured` / `allowedHostsConfigured`（最后一个是旧字段的兼容别名），
Go 与 Dart 版只返回 `{ ok: true }`。

### 2.2 请求信封（`POST /__proxy__/request`）

```json
{
  "method": "POST",
  "url": "https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp",
  "headers": { "Content-Type": "application/x-www-form-urlencoded" },
  "bodyBase64": "dXNlcj0xMjM0NTY3OA==",
  "followRedirects": true
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `method` | string | 是 | 目标请求方法，服务端会 `trim().toUpperCase()` |
| `url` | string | 是 | 目标绝对地址；必须是可解析出 host 的 `http` / `https` URL |
| `headers` | object | 否 | 透传给上游的请求头（字符串到字符串） |
| `bodyBase64` | string \| null | 否 | 请求体的 base64；空串等价于无 body |
| `followRedirects` | bool | 否 | 是否由服务端跟随 3xx。**三份实现的缺省值不一致，见 5.2** |

### 2.3 响应信封

成功时 HTTP 状态码固定为 `200`，目标站的真实状态码在 body 里：

```json
{
  "statusCode": 200,
  "reasonPhrase": "OK",
  "headers": { "content-type": "text/html;charset=utf-8" },
  "bodyBase64": "PCFET0NUWVBFIGh0bWw+...",
  "hasActiveLogin": true
}
```

| 字段 | 说明 |
| --- | --- |
| `statusCode` | 目标站返回的真实状态码 |
| `reasonPhrase` | 目标站的 reason phrase（Go 版是 `"200 OK"` 这种带码的整串，其余是 `"OK"`） |
| `headers` | **只透传 3 个**：`content-type` / `location` / `cache-control` |
| `bodyBase64` | 目标站响应体的 base64 |
| `hasActiveLogin` | 服务端会话当前是否已登录 |

> 为什么只透传 3 个响应头：上游的 `Set-Cookie` 一旦透传，教务 Cookie 就落到了浏览器里，
> 既受 4KB 限制又会跨域泄漏。会话只保存在服务端。

### 2.4 会话端点（`POST /__proxy__/session`）

```json
{ "reset": true }
```

- `reset: true` → 丢弃当前会话的所有上游 Cookie，重新开始（同一 `sessionID` 不变）；
- `reset: false` 或 body 为空 → 仅续期。

响应：`{ "ok": true, "hasActiveLogin": false }`。

### 2.5 错误响应

| HTTP | body | 触发条件 |
| --- | --- | --- |
| `400` | `{"error":"代理请求缺少 method 或 url"}` | 信封缺字段 |
| `400` | `{"error":"代理请求格式无效"}` | body 不是合法 JSON / base64 解码失败 |
| `400` | `{"error":"代理目标地址无效"}` | URL 无法解析或无 host |
| `403` | `{"error":"来源不被允许"}` | `Origin` 不在 `ALLOWED_ORIGINS` / `PROXY_ALLOWED_ORIGINS` 内（三份实现一致，且在业务逻辑之前返回） |
| `403` | `{"error":"代理目标地址不在允许范围内"}` | 目标源不在白名单（CF 版文案；Dart 本地版为「当前代理不允许访问目标地址：<host>」，Go 版为「代理目标不被允许」） |
| `405` | `{"error":"仅支持 POST 代理请求"}` | 用了非 POST |
| `502` | `{"error":"代理请求失败"}` / `{"error":"上游代理请求失败"}` | 上游连接失败（Dart 本地版转发上游时用后者） |

> **CF 版例外**：Cloudflare Workers 版把所有 `/request` 的结果都包成 HTTP `200`，
> 错误以 `{"error": "..."}` 放在 body 里返回。Dart 客户端只检查 `statusCode != 200`
> 来抛错，所以 **CF 版的错误信息会被客户端静默丢掉**，表现为一个空的 `500` 响应。
> 排查 CF 版问题时直接看 Worker 的响应体，不要只看状态码。详见 5.2。
> 唯一的例外是 `Origin` 校验：它在进入业务逻辑前就返回 `403`，客户端能看到。

### 2.6 `hasActiveLogin` 的判定

三份实现口径一致：**存在未过期的、值非空的 `JSESSIONID`**。

- Dart 本地版：`SessionCookieJar.hasSession`（`lib/services/session_cookie_jar.dart`），显式检查过期时间；
- Go 版：遍历 `cookiejar` 里各目标站的 Cookie，找同名非空项（过期项由 `cookiejar` 自身过滤）；
- CF 版：cookie jar 数组中存在同名非空项，自身不查过期时间。

它只是给 UI 的一个提示信号，不参与鉴权判断。

---

## 3. 会话模型

```text
浏览器                      代理服务                          学校教务
  │                            │                                │
  │ POST /__proxy__/session    │                                │
  │  {reset:true}              │  新建 proxySession              │
  │ ◀─ Set-Cookie:             │  （内含独立 Cookie jar）         │
  │    njust_schedule_         │                                │
  │    proxy_session=<id>      │                                │
  │                            │                                │
  │ POST /__proxy__/request    │  GET /... ────────────────────▶ │
  │  Cookie: ...proxy_session  │  ◀── Set-Cookie: JSESSIONID ── │  ← 存服务端，不回浏览器
  │ ◀─ {statusCode, body...}   │                                │
```

- **代理会话 Cookie 名**：`njust_schedule_proxy_session`，`HttpOnly`（JS 读不到）。
  - Go：`SameSite=None`，HTTPS 时加 `Secure`；
  - CF：`SameSite=None; Secure; Max-Age=7200`；
  - Dart 本地版：仅 `HttpOnly; Path=/`（本地 HTTP 场景无法用 `Secure`）。
- **上游 Cookie 只存在服务端**，浏览器完全看不到。
- **空闲超时 2 小时**：
  - Go：`cleanupLoop` 每 10 分钟扫一遍，超时即删；
  - CF：Durable Object 的 `alarm()`，每次访问重置 2 小时定时器；
  - Dart 本地版：`Timer.periodic` 每 10 分钟清理，同时 `close()` 掉底层会话。
- **进程重启即全部失效**：Go 与 Dart 版会话在内存里；CF 版在 Durable Object storage 里，可跨实例存活。

---

## 4. CORS 是怎么解掉的

跨域只在**前端与代理不同源**时才需要：Go 版与 CF 版先校验来源，命中才回显。

```http
Access-Control-Allow-Origin: <回显请求的 Origin>
Access-Control-Allow-Credentials: true
Access-Control-Allow-Methods: GET, POST, OPTIONS
Access-Control-Allow-Headers: Content-Type
Vary: Origin
```

要点：

- **回显 `Origin` 而不是写 `*`**：因为要带凭据（代理会话 Cookie），浏览器规定
  `Allow-Credentials: true` 时 `Allow-Origin` 不能是 `*`。回显是唯一可行解。
- **来源必须在白名单内**：Go 用 `PROXY_ALLOWED_ORIGINS`，CF 用 `ALLOWED_ORIGINS`；
  不命中直接 `403` 且不返回任何 CORS 头。
- **`Vary: Origin`**：让 CDN / 中间缓存按 Origin 分桶，避免把 A 站的响应喂给 B 站。
- **预检直接 204**：`OPTIONS` 不进入业务逻辑，但仍要先过来源校验。
- **Dart 本地版不发 CORS 头**：`tool/web_server.dart` 把静态站与代理放在同一个源下，
  浏览器请求天然同源，不需要跨域许可。它只做**目标**白名单。
- **没有 `Origin` 的请求**（同源转发、原生 App、`curl`）不受来源白名单影响。
  因此**来源白名单不是鉴权手段**，真正拦住滥用的是目标白名单。

> ⚠️ 一旦 `Origin` 命中白名单，该页面就能借用户浏览器调用代理（带着代理会话 Cookie）。
> 所以 `ALLOWED_ORIGINS` 要写成实际部署的站点，不要为了省事配过宽的前缀。

---

## 5. 三份实现

| | `subprojects/go_proxy/` | `subprojects/cf-proxy/` | `tool/web_server.dart` |
| --- | --- | --- | --- |
| 形态 | Go 单文件，标准库 | Cloudflare Workers（TypeScript） | Dart，静态站 + 内置代理一体 |
| 入口 | `main.go` | `src/index.ts` | `tool/web_server.dart` |
| 会话存储 | 进程内 `map` + `sync.RWMutex` | 每会话一个 Durable Object | 进程内 `Map` |
| 上游 Cookie | 标准 `net/http/cookiejar` | 自建简化 jar，持久化到 DO storage | Dart 版 `SessionCookieJar` |
| 空闲清理 | `cleanupLoop()` 每 10 分钟 | DO `alarm()`，2 小时 | `Timer.periodic` 每 10 分钟 |
| 重定向 | `http.Client.CheckRedirect` | 服务端逐跳循环，上限 10 | `maxRedirects = 5` |
| 上游超时 | `http.Client{Timeout: 40s}` | `AbortSignal.timeout(40s)` | 未显式设置 |
| 请求体上限 | 无显式限制 | 8 MB | 无显式限制 |
| 目标源白名单 | `--allowed-targets` / `PROXY_ALLOWED_TARGETS`，未配置拒绝全部 | `ALLOWED_TARGETS`，未配置拒绝全部 | 硬编码 `_allowedProxyOrigins` |
| 浏览器来源校验 | `--allowed-origins` / `PROXY_ALLOWED_ORIGINS` | `ALLOWED_ORIGINS` | 同源部署，不涉及 CORS |
| 鉴权 | 无 | 无（`PROXY_TOKEN` 只剩类型与注释，未校验） | 无 |
| 部署 | 自建服务器（腾讯云 CVM 等） | `wrangler deploy` | `dart run`，本地/自建 |
| 附带静态站服务 | 否 | 否 | 是（`--web-root`） |

### 5.1 白名单：三份实现都已收口，但配置方式不同

这是三份实现里**最容易踩的一处**，配置错了不是「全部被拒」就是「被当开放代理」：

- **`subprojects/go_proxy/`**：`--allowed-targets`（或 `PROXY_ALLOWED_TARGETS`），
  写完整的 `scheme://host[:port]`，精确匹配。**为空时拒绝所有代理请求**
  （启动日志会打 `warning: no allowed targets configured`），health / session 接口照常可用。
  每一跳重定向也要命中，且建连前会解析域名并拒绝回环 / 内网 / 链路本地 / CGNAT 等地址。
- **`subprojects/cf-proxy/`**：`ALLOWED_TARGETS`，同样是精确的 `scheme://host[:port]`，
  **未配置时拒绝全部**；旧的 `ALLOWED_HOSTS` 只在 `ALLOWED_TARGETS` 缺失时按 `https://host` 兼容，
  以 `.` 开头的后缀写法已不再支持。仓库里的 `wrangler.toml` 已默认填好。
- **`tool/web_server.dart`**：硬编码 `_allowedProxyOrigins`（按 origin，含 scheme 与端口），
  首跳与每一跳重定向都校验，命中以外一律 `403`。当前集合：
  `https://bkjw.njust.edu.cn`、`https://ids.njust.edu.cn`、`https://ehall2.njust.edu.cn`、
  `https://yjs.njust.edu.cn`、`https://error.njust.edu.cn`（**只有 https**，
  所以 `http://202.119.81.112:9080` 这类目标在本地版会被拒）。

> 三份实现都不再是「留空放行」。新增学校域名时三处都要改，漏改的表现是
> `403 代理目标地址不在允许范围内`。

### 5.2 其它已知行为差异

- **`followRedirects` 缺省值不同**：Go 版缺省 `false`（Go 零值）、CF 版缺省 `false`
  （严格 `=== true`）、Dart 本地版缺省 `true`（`!= false`）。
  Dart 客户端每次都会显式带上该字段，所以实际不影响；但用 `curl` 手工测三份实现时行为会不一样。
- **错误状态码**：Go 与 Dart 本地版返回真实的 `4xx` / `5xx`；CF 版一律 `200` + `{error}`（见 2.5）。
- **CF 的 `reasonPhrase`**：来自 `response.statusText`，浏览器 fetch 常给出空串；
  Go 版则是 `"200 OK"` 整串。Dart 侧只是把它塞进 `http.Response.reasonPhrase`，不参与判断。
- **Cookie 解析严格度**：Go 用标准 `cookiejar`（严格 RFC 6265）；CF 是自建的
  domain 后缀 + path 前缀匹配，覆盖教务场景，极端跨子域情况可能略有差异。
- **CF 的 `manualRedirect` 探测**：`/health` 会真实请求一次 `bkjw.njust.edu.cn` 并报告
  能否拿到 `3xx + Location`。拿不到（`unsupported(opaque)`）说明登录跳转链会失败，
  这套代理在该 runtime 上不可用。
- **`PROXY_TOKEN`**：`wrangler.toml` 与 `Env` 类型里还留有这个字段，但**代码没有校验它**。
  开启不会生效，需要另行实现（同时要改 Dart 侧发送 `X-Proxy-Token`）。

---

## 6. Dart 客户端怎么接

Web 端相关文件：

| 文件 | 职责 |
| --- | --- |
| `lib/services/web_network_options.dart` | 编译期开关 `WEB_USE_PROXY`（`--dart-define`，默认 `true`） |
| `lib/services/web_proxy_config.dart` | 读 `assets/runtime_config.json`，拼出 `sessionUri` / `requestUri` |
| `lib/services/web_proxy_config_web.dart` | 仅 Web 的配置读取实现（用 `BrowserClient`） |
| `lib/services/web_proxy_bootstrap_web.dart` | `ensureWebProxyReady()`：按需初始化 `/session`，不阻塞首屏 |
| `lib/services/njust_session_web.dart` | 把 `NjustSession` 的请求改写成信封 POST |

### 6.1 配置来源与优先级

`assets/runtime_config.json`：

```json
{ "useCustomProxy": true, "proxyBaseUrl": "https://proxy-service.njust.store/" }
```

读取顺序（`web_proxy_config.dart`）：

1. 先试 `assets/assets/runtime_config.json`，再试 `assets/runtime_config.json`（带 cache-bust 查询串）；
2. 读到且 `proxyBaseUrl` 非空、`useCustomProxy != false` → 用远程代理；
3. 读不到 / 全部失败 → 回退到**同源路径** `/__proxy__/session`、`/__proxy__/request`
   （即由 `tool/web_server.dart` 这类服务在同一域名下提供）；
4. 非 Web 平台（`!kIsWeb`）直接回退，不读文件。

配置结果在进程内缓存（`_cachedConfig`），一次运行只读一次。

### 6.2 请求是怎么发出去的

`njust_session_web.dart` 的 `_sendOnce`：

1. `useWebProxy == false` → 走 `_sendDirect`，直接用 `BrowserClient` 打学校地址
   （会剥掉 `host` / `cookie` / `origin` / `referer` / `user-agent` 等浏览器托管头，避免受限头报错）；
2. 否则先 `_ensureProxySession()`（只做一次，POST `{"reset": true}`），
   再把请求包成信封 `POST` 到 `requestUri`；
3. 非 200 → 从 `{"error": ...}` 里取文案抛出；200 → 解出 `statusCode` / `headers` /
   `bodyBase64`，还原成普通的 `http.Response` 交给上层，上层完全感知不到代理的存在。

重试策略（`_send`）：**只有幂等的 GET 会自动重放**，POST（登录提交）不重试 ——
浏览器抛出的是 `NetworkError` 这类前端错误，无法判断服务端有没有处理过，宁可让学生再点一次。

### 6.3 开关与降级

```powershell
# 默认：走代理
flutter build web

# 诊断：临时直连（会撞 CORS，仅供排查）
flutter run -d chrome --dart-define=WEB_USE_PROXY=false
```

---

## 7. 部署与切换

### Go 版

```bash
cd subprojects/go_proxy
# 必须指定目标白名单，否则所有代理请求都会被拒
export PROXY_ALLOWED_TARGETS="https://bkjw.njust.edu.cn,https://ids.njust.edu.cn,https://ehall2.njust.edu.cn"
go run . --host=0.0.0.0 --port=8081     # 本地跑
go build -o njust_go_proxy .            # 编译单文件
```

前端与代理不同源时还需 `PROXY_ALLOWED_ORIGINS`（换成实际网页地址）。

### CF Workers 版

```bash
cd subprojects/cf-proxy
npm install
npx wrangler login
npx wrangler deploy
```

部署后**先做三件事**（详见 `subprojects/cf-proxy/README.md`）：

1. `curl https://<域名>/__proxy__/health` 看 `manualRedirect` 是否为 `ok(3xx with location)`；
2. 确认 Cloudflare 出口能访问教务系统（出口是境外共享 IP，这是相对自建 CVM 的新增风险）；
3. 确认 `allowedTargetsConfigured` 与 `allowedOriginsConfigured` 都为 `true`（缺失即全部拒绝）。

### Dart 本地版（静态站 + 内置代理一体）

```powershell
flutter build web
dart run tool/web_server.dart --host=127.0.0.1 --port=8080
# 打开 http://127.0.0.1:8080
```

也可以把代理转发到独立的 Go 服务：

```powershell
dart run tool/web_server.dart --port=8080 --proxy-server-base-url=http://127.0.0.1:8081
```

此时 `web_server.dart` 只做静态托管 + 转发，`/__proxy__/*` 全部原样转到 Go 服务。

### 让 App 用哪一份

改 `assets/runtime_config.json` 的 `proxyBaseUrl` 后**重新构建**：

```json
{ "useCustomProxy": true, "proxyBaseUrl": "https://proxy-service.njust.store/" }
```

要用 `tool/web_server.dart` 自带的那份，改成：

```json
{ "useCustomProxy": false, "proxyBaseUrl": "" }
```

> 单独跑 `flutter run -d chrome`（Flutter 自带 dev server）**不会**提供 `/__proxy__/*`，
> 必须配好远程 `proxyBaseUrl`，否则请求会 404。

---

## 8. 排障

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| `/__proxy__/*` 返回 404 | 在跑 `flutter run -d chrome` 的开发服务器 | 配好远程 `proxyBaseUrl`，或改用 `tool/web_server.dart` |
| `403 代理目标地址不在允许范围内` | 目标源不在白名单 | 三份实现各自的白名单都要加（见 5.1） |
| `403 来源不被允许` | 前端域名没进 `ALLOWED_ORIGINS` / `PROXY_ALLOWED_ORIGINS` | 把实际网页地址加进去 |
| `502 代理请求失败` | 代理所在网络访问不到教务系统 | 检查代理出口网络 / 学校是否限制境外 IP |
| 浏览器报 CORS 错误 | 来源不在白名单（拿不到 CORS 头），或预检被拦 | 检查 `ALLOWED_ORIGINS`；确认 `OPTIONS` 返回 204 |
| 登录流程走到一半失败（CF 版） | runtime 把 manual 重定向变成 opaque response | 看 `/health` 的 `manualRedirect`，为 `unsupported(opaque)` 就换回 Go 版 |
| 客户端拿到空的 `500` 响应（CF 版） | CF 把错误包成 200，错误文案被客户端丢弃 | 直接看 Worker 响应体，见 2.5 |
| 换号登录后仍是上一个账号的数据 | 会话没重置 | 登录流程应调 `POST /__proxy__/session {"reset": true}` |
| 静态资源能开但接口全挂 | 代理服务挂了 / 域名解析问题 | `GET /__proxy__/health` 探活 |

---

## 9. 安全边界与已知限制

**已经做了的：**

- 三份实现都有**目标源白名单**，未配置时拒绝代理（Go / CF），或使用硬编码集合（Dart 本地版）；
- Go 版每一跳重定向都校验目标，建连前解析域名并拒绝回环 / 内网 / 链路本地 / CGNAT 等地址，
  且不读取 `HTTP_PROXY` / `HTTPS_PROXY`；
- CF 版按 scheme + host + port 校验初始地址与每一跳，跨源跳转时清掉 `Cookie` / `Authorization` / `Host`，
  禁止 https 降级到 http；
- Go 与 CF 版都校验浏览器 `Origin`，不命中直接 `403` 且不给 CORS 头；
- 响应头只透传 `content-type` / `location` / `cache-control`，上游 `Set-Cookie` 不外泄；
- 会话 Cookie 为 `HttpOnly`，JS 读不到；
- CF 版代码内不输出业务日志（依赖 Cloudflare observability），仓库里 Go 与 Dart 版
  会打印 `method` 与完整 `url`（**不含请求体、不含 Cookie**）。

**需要注意的：**

- `PROXY_TOKEN` 只是 `Env` 类型与 `wrangler.toml` 注释里的残留，**代码不校验**；
  Dart 客户端也不会发送 `X-Proxy-Token`。要启用鉴权需要两边一起改；
- 代理会访问 `http://` 目标（如 `202.119.81.112:9080`、`http://bkjw.njust.edu.cn/...`），
  这段链路是明文的；
- 目标白名单按 origin 精确匹配，不含路径与通配符；学校更换域名/端口时必须同步三处配置；
- `Origin` 白名单不是鉴权：没有 `Origin` 的请求（原生 App、`curl`）照常放行，
  真正防滥用的是目标白名单与网络入口限制。

**尚未验证：**

- 完整的本科 IDS 登录流程（含 CAS 票据消费与验证码）**尚未端到端验证**；
- CF 版的实际可用性取决于 `manualRedirect` 探测结果与出口网络（见第 7 节）。

---

## 10. 改动前必读

- **协议是三方契约**：改任何一个端点或字段，Go / CF / Dart 本地版三份实现与
  `lib/services/njust_session_web.dart` 必须同步改，否则线上会出现「某一份实现能跑、另一份跑不动」。
- **不要透传 `Set-Cookie`**：一旦透传，Cookie 会落到浏览器并受 4KB 限制，等于把会话模型推翻。
- **不要改成路径式开放反代**：那会让代理变成公开跳板，也会让目标域 Cookie 作用域错乱。
- **新增目标域名**：Dart 本地版改 `_allowedProxyOrigins`，CF 版改 `ALLOWED_TARGETS`，
  Go 版改 `--allowed-targets` / `PROXY_ALLOWED_TARGETS`；漏改会导致三份实现行为不一致。
- **新增前端域名**：CF 版改 `ALLOWED_ORIGINS`，Go 版改 `--allowed-origins` / `PROXY_ALLOWED_ORIGINS`，
  否则浏览器拿不到 CORS 头（表现为一个看不出原因的跨域失败）。
