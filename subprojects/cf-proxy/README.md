# CF Proxy

教务代理的 **Cloudflare Workers** 版本，与 `subprojects/go_proxy/main.go` **协议完全一致**，Dart 侧无需改动。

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

接口保持原样：

- `POST /__proxy__/session` → `{ ok, hasActiveLogin }`
- `POST /__proxy__/request` → `{ statusCode, reasonPhrase, headers, bodyBase64, hasActiveLogin }`
- `GET /__proxy__/health` → `{ ok, runtime, manualRedirect, allowedTargetsConfigured, allowedOriginsConfigured, allowedHostsConfigured }`

## 部署

```bash
cd subprojects/cf-proxy
npm install
npx wrangler login          # 首次
npx wrangler deploy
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

3. **确认 `allowedTargetsConfigured` 与 `allowedOriginsConfigured` 都为 `true`**：见下文「访问控制」。

## 访问控制

| 变量 | 含义 | 未配置时 |
|---|---|---|
| `ALLOWED_TARGETS` | 可代理的源站，逗号分隔，精确的 `scheme://host[:port]`（默认端口 https 443 / http 80），不支持通配符 | 拒绝全部目标 |
| `ALLOWED_ORIGINS` | 可带凭据访问的浏览器来源，逗号分隔，精确匹配；可显式写 `http://localhost:*`、`http://127.0.0.1:*` 用于本地调试 | 拒绝所有带 `Origin` 的请求 |
| `ALLOWED_HOSTS` | 旧变量，仅在 `ALLOWED_TARGETS` 缺失时生效：每项按 `https://host` 处理，`http://` 开头的项同时放行 http。旧的 `.suffix` 通配写法不再支持 | - |

- 初始 URL 和每一跳重定向都按 scheme、host、port 校验；跳到另一个源站时清掉 Cookie / Authorization / Host，且不允许 https 降级到 http，最多 10 跳。
- 带不受信 `Origin` 的请求（含 `OPTIONS` 预检）返回 403，不带 `Access-Control-Allow-Origin`。受信来源回显原始 Origin，并带 `Allow-Credentials: true` 与 `Vary: Origin`。
- 没有 `Origin` 的请求（原生 App、curl）不受 `ALLOWED_ORIGINS` 影响，因此它不是鉴权手段；目标限制才是防止被当作开放代理的关键。

部署示例（`wrangler.toml` 已含 `ALLOWED_TARGETS`，Web 端域名按需覆盖）：

```toml
[vars]
ALLOWED_TARGETS = "https://bkjw.njust.edu.cn,https://ids.njust.edu.cn,https://ehall2.njust.edu.cn,https://yjs.njust.edu.cn,https://error.njust.edu.cn"
ALLOWED_ORIGINS = "https://schedule.example.com,http://localhost:*"
```

升级后需补上 `ALLOWED_ORIGINS`，否则 Web 端（带 Origin）会收到 403。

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
- **请求体上限**：代码内限制 8MB，课表/成绩页面远低于此。
- **日志**：只记录方法、域名、状态码，不记录请求体与 Cookie。

## 已知与 Go 版的行为差异

- Go 版用标准 `cookiejar`（严格按 RFC 6265 处理 domain/path/过期），这里是简化实现：
  按 domain 后缀 + path 前缀匹配，覆盖教务系统场景，极端情况（跨域子域 Cookie）可能略有差异。
- Go 版 `followRedirects=true` 时由 `http.Client` 自动跟随（最多 10 跳），这里由 Worker 循环跟随，
  行为一致，但每跳都会经过一次 DO 读写。
- 上游 `Set-Cookie` 不会透传给浏览器（与 Go 版一致），会话只保存在 DO 里。
