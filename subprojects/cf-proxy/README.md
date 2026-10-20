# CF Proxy

教务代理的 **Cloudflare Workers** 版本，与 `subprojects/go_proxy/main.go` **协议完全一致**，Dart 侧无需改动。
协议规范、三份实现的对照与排障见 [`../../docs/WEB_PROXY.md`](../../docs/WEB_PROXY.md)。

> 为什么不是 Go：Workers 运行在 V8 isolate 上，只有 JS/TS（另有 Python/Rust）。
> Go 编成 WASM 也拿不到 socket，`net/http` 不可用，所以这一份是 TypeScript 重写。

## 与 Go 版的对应关系

| Go 版 | Workers 版 |
|---|---|
| `map[sessionID]*proxySession` + `sync.RWMutex` | Durable Object，按 `idFromName(sessionID)` 路由，单实例强一致 |
| `cleanupLoop()` 每 10 分钟清 2 小时空闲 | `alarm()`，每次访问重置 2 小时定时器 |
| `cookiejar` 自动管理 Cookie | 自建 Cookie jar，按 domain/path 匹配，持久化到 DO storage |
| `http.Client{CheckRedirect}` 控制跟随 | `redirect: 'manual'` + 服务端逐跳循环（最多 10 跳） |
| `net/http` 40s 超时 | `AbortSignal.timeout(40s)` |
| `sanitizeHeaders` 只透传 3 个头 | 同策略：`content-type` / `location` / `cache-control` |
| `--allowed-targets` / `PROXY_ALLOWED_TARGETS` | `ALLOWED_TARGETS` 环境变量 |
| `--allowed-origins` / `PROXY_ALLOWED_ORIGINS` | `ALLOWED_ORIGINS` 环境变量 |

接口保持原样：

- `POST /__proxy__/session` → `{ ok, hasActiveLogin }`
- `POST /__proxy__/request` → `{ statusCode, reasonPhrase, headers, bodyBase64, hasActiveLogin }`
- `GET /__proxy__/health` → `{ ok, runtime, manualRedirect, allowedTargetsConfigured, allowedOriginsConfigured, allowedHostsConfigured }`

`allowedHostsConfigured` 是旧字段的兼容别名，取值与 `allowedTargetsConfigured` 相同。

## 访问控制

| 变量 | 含义 | 未配置时 |
|---|---|---|
| `ALLOWED_TARGETS` | 可代理的源站，逗号分隔，精确的 `scheme://host[:port]`（默认端口 https 443 / http 80），不支持通配符 | 拒绝全部目标 |
| `ALLOWED_ORIGINS` | 可带凭据访问的浏览器来源，逗号分隔，精确匹配；可显式写 `http://localhost:*`、`http://127.0.0.1:*` 用于本地调试 | 拒绝所有带 `Origin` 的请求 |
| `ALLOWED_HOSTS` | 旧变量，仅在 `ALLOWED_TARGETS` 缺失时生效：每项按 `https://host` 处理，`http://` 开头的项同时放行 http。旧的 `.suffix` 通配写法不再支持 | - |

- 初始 URL 和每一跳重定向都按 scheme、host、port 校验；跳到另一个源站时清掉 Cookie / Authorization / Host，且不允许 https 降级到 http，最多 10 跳。
- 带不受信 `Origin` 的请求（含 `OPTIONS` 预检）返回 403，不带 `Access-Control-Allow-Origin`。受信来源回显原始 Origin，并带 `Allow-Credentials: true` 与 `Vary: Origin`。
- 没有 `Origin` 的请求（原生 App、curl）不受 `ALLOWED_ORIGINS` 影响，因此它不是鉴权手段；目标限制才是防止被当作开放代理的关键。
- `wrangler.toml` 里仍保留 `PROXY_TOKEN` 的注释行，但**当前代码不校验该值**（`Env` 里只剩类型声明）。开启它不会生效，需要另行实现。

部署示例（`wrangler.toml` 已含 `ALLOWED_TARGETS`，Web 端域名按需覆盖）：

```toml
[vars]
ALLOWED_TARGETS = "https://bkjw.njust.edu.cn,https://ids.njust.edu.cn,https://ehall2.njust.edu.cn,https://yjs.njust.edu.cn,https://error.njust.edu.cn"
ALLOWED_ORIGINS = "https://course.simpleclover.top,http://localhost:*"
```

升级后需补上 `ALLOWED_ORIGINS`，否则 Web 端（带 Origin）会收到 403。

## 部署

```bash
cd subprojects/cf-proxy
npm install
npx wrangler login          # 首次
npx wrangler deploy
```

本地开发与日志：

```bash
npm run dev      # wrangler dev
npm run tail     # wrangler tail
```

部署后会得到 `https://njust-schedule-proxy.<subdomain>.workers.dev`。
建议绑定自定义域名（如 `proxy-cf.njust.store`），便于将来回滚到 Go 版。

## 部署后先做三件事

1. **看 `manualRedirect`**：

   ```bash
   curl https://<你的域名>/__proxy__/health
   ```

   教务登录链完全依赖逐跳处理 302。期望值是 `ok(3xx with location)`；
   若是 `unsupported(opaque)`，说明运行时把 manual 重定向变成了不透明响应（拿不到 `Location`），
   **登录流程会失败**，此时这套代理不可用，需要换回 Go 版或改用自动跟随 + 客户端管理 Cookie 的方案。

2. **确认 Cloudflare 出口能访问教务系统**：Workers 从边缘节点发起请求，出口 IP 是 Cloudflare 的共享地址池，
   且很可能不在中国大陆。若 `bkjw.njust.edu.cn` 对境外 IP 有限制或延迟过高，用 `/__proxy__/request`
   打一次目标站点确认。这是相对现有腾讯云 CVM（固定国内 IP）**新增的风险**。

3. **确认 `allowedTargetsConfigured` 与 `allowedOriginsConfigured` 都为 `true`**：见上文「访问控制」。
   两者任一为 false 时，不是全部请求被拒就是 Web 端拿不到 CORS 头。

## 接入 App

改 `assets/runtime_config.json` 的 `proxyBaseUrl`（Web 端构建时生效），其余协议字段不变：

```json
{ "useCustomProxy": true, "proxyBaseUrl": "https://<你的域名>" }
```

CORS 只对 `ALLOWED_ORIGINS` 中的来源回显 `Origin` 并带 `Access-Control-Allow-Credentials: true`。

## 成本与限制

- **Durable Objects 需要 Workers Paid（$5/月）**，请先在 Cloudflare 控制台确认当前计划是否包含 DO 额度。
  若只能用免费计划，需改成无状态方案：把上游 Cookie 用 AES-GCM 加密后放进客户端 Cookie（Worker 侧存密钥 secret），
  代价是教务 Cookie 会存放到浏览器，且受 4KB Cookie 大小限制。
- **CPU 时间**：免费 10ms / 付费 30ms（可配更高）。大 HTML 页面的 base64 编解码是主要开销，
  课表页面一般够用，若报 CPU 超限需升级额度。
- **请求体上限**：代码内限制 8MB（`MAX_BODY_BYTES`），课表/成绩页面远低于此。
  响应体同样受此上限约束，超出返回 `{ error: '代理响应体过大' }`。
- **日志**：代码内不输出业务日志，只依赖 Cloudflare observability（`wrangler.toml` 里 `[observability] enabled = true`）；
  不记录请求体与 Cookie。

## ⚠️ 错误响应与 Go 版不一致

**本版把 `/__proxy__/request` 的所有结果都包成 HTTP `200`**，错误以 `{"error": "..."}` 放在 body 里返回。
而 Go 版与 Dart 本地版会返回真实的 `4xx` / `5xx`。

Dart 客户端只通过 `response.statusCode != 200` 来识别失败，因此**本版的错误文案会被客户端丢弃**，
表现为一个空的 `500` 响应（`statusCode` 缺失 → 默认 500，`bodyBase64` 为空）。
排查本版问题时请直接看 Worker 的响应体，不要只看状态码。

（唯一的例外是 `Origin` 不受信：在进入业务逻辑前就返回 `403`，这一层客户端能看到。）

## 已知与 Go 版的行为差异

- **错误状态码**：见上一节（本版一律 200）。
- **`followRedirects` 缺省值**：本版严格 `=== true` 才跟随，缺省 `false`；
  Dart 本地版缺省 `true`。Dart 客户端每次都会显式传该字段，实际不影响。
- **Cookie 解析严格度**：Go 用标准 `cookiejar`（严格 RFC 6265）；本版是简化实现，
  按 domain 后缀 + path 前缀匹配，覆盖教务系统场景，极端情况（跨域子域 Cookie）可能略有差异。
- **重定向**：Go 版 `followRedirects=true` 时由 `http.Client` 自动跟随（最多 10 跳），本版由 Worker 循环跟随，
  行为一致，但每跳都会经过一次 DO 读写。
- 上游 `Set-Cookie` 不会透传给浏览器（与 Go 版一致），会话只保存在 DO 里。
