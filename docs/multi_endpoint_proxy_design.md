# 多端点分布式代理系统（Controller-Agent）需求规格与架构设计方案

> 状态：设计定稿 v3.0（Controller 统一持有业务状态，Agent 仅作为查询出口）  
> 日期：2026-10-23  
> 适用范围：`controller`、`agent`、Web/Flutter 客户端、Web 管理控制台  
> 现有实现：`subprojects/go_proxy/main.go`、`docs/WEB_PROXY.md`  
> 关联客户端：`lib/services/njust_session_web.dart`、`lib/services/web_proxy_config.dart`、`assets/runtime_config.json`

---

## 0. 结论摘要

### 0.1 核心架构决策

1. **Controller 负责一切业务状态**：客户端与 Agent 认证、账号与凭据、CookieJar、登录状态机、验证码上下文、重定向链、节点路由、会话粘性、健康判断、审计与日志聚合全部由 Controller 负责。
2. **Agent 只负责单次 HTTP 查询出口**：Agent 接收 Controller 已经构造好的完整请求，执行一次 HTTP/HTTPS 请求，并返回状态码、完整响应头、响应体和结构化错误。Agent 不保存业务会话。
3. **Agent 不跟随重定向**：每个 3xx 都原样返回 Controller。Controller 根据 `Location`、Cookie、Origin 和业务状态决定下一跳。这样登录流程和安全策略只有一个权威实现。
4. **Agent 不持有 CookieJar**：Controller 在请求发出前生成 `Cookie` 请求头，并在响应返回后处理全部 `Set-Cookie`。Agent 只转发请求头和响应头。
5. **Agent 不执行登录业务**：Controller 解密凭据、解析登录页、保存隐藏字段、拉取验证码并构造登录表单。Agent 只执行 Controller 下发的 GET/POST。
6. **会话仍绑定 Agent**：虽然 Cookie 权威状态在 Controller，上游仍可能依赖出口 IP、TLS 会话或设备指纹，因此同一会话保持节点粘性。节点切换只允许在明确安全语义下重新登录。
7. **双模式兼容**：`relay` 保持旧客户端契约，`hybrid` 提供低成本迁移，`managed` 由 Controller 全权托管登录与续期。三者在同一 Controller 中并存。
8. **不做静默安全降级**：`managed` 失败时必须明确返回错误，不得自动退回让客户端重新提交明文密码的 `relay` 路径。
9. **Controller-Agent 通信强制加密和双向认证**：Agent 只通过 TLS 连接 Controller 的 WSS 入口，Agent 校验 Controller 证书，Controller 通过节点凭据或 mTLS 认证 Agent。生产环境禁止 `ws://`。
10. **Controller 下发目标白名单，Agent 保留本地上限**：Controller 是白名单权威来源，连接建立后下发带版本和过期时间的策略快照；Agent 只能执行“Controller 策略与本地允许上限的交集”，不能用下发策略扩大本机权限。

### 0.2 Agent 不跟随重定向是否放大 Controller 流量

不会因为“Agent 不跟随重定向”而复制最终响应正文，但会增加 Controller 的控制往返和状态处理。原因是本架构中 Controller 本来就是唯一公网入口，最终响应正文无论 Agent 是否跟随重定向，都必须经过 Controller 返回客户端。

| 项目 | Agent 跟随重定向 | Controller 逐跳跟随 |
| --- | --- | --- |
| 最终正文路径 | Agent -> Controller -> Client | Agent -> Controller -> Client |
| 中间 3xx 处理 | Agent 内部完成 | Controller 收到状态码和 `Location` 后发起下一跳 |
| Cookie 权威状态 | 容易分裂到 Agent | 始终只存在于 Controller |
| 安全检查位置 | Agent 与 Controller 可能重复且不一致 | Controller 统一下发每跳目标 |
| 额外开销 | 控制往返少 | 每跳增加一次 Controller-Agent 控制往返 |

关键约束如下：

1. 中间 3xx 使用 `responseMode = "metadata"`，不返回响应体，只返回状态码、`Location` 和必要响应头。
2. 重定向各跳复用已有的 WSS 物理连接和 HTTP 连接池，不重复建立 TLS。
3. 最终响应体只传输一次，不缓存、不复制，也不在 Controller 落盘。
4. 登录跳转链主要发生在登录阶段，正常业务查询通常没有重定向。
5. 单条链最多 10 跳，超出后立即返回 `too_many_redirects`。
6. Controller 记录每跳耗时和重定向链长度。若某目标长期产生大量跳转，应在目标配置或路由层阻断。

因此，该方案增加的是少量控制面消息和 Controller 的逐跳编排 CPU 成本，不会造成“每一跳都重复传输最终页面”的流量放大。真实容量风险来自并发流过多、超大响应体阻塞和慢客户端，应通过多路复用、流式传输、背压和超时解决。

### 0.3 职责与信任边界

| 能力 | Controller | Agent |
| --- | --- | --- |
| 客户端和 Agent 认证 | 负责 | 只保存本机节点凭据 |
| 账号、密码、凭据保险库 | 负责 | 不持久化 |
| CookieJar 与 `Set-Cookie` | 唯一权威 | 不保存 |
| 登录页解析、隐藏字段、验证码 | 负责 | 不解析 |
| 重定向决策 | 负责 | 不跟随 |
| 单次 HTTP 请求 | 构造请求 | 执行请求 |
| 完整响应头与响应体 | 解析和消费 | 原样返回 |
| 节点选择、粘性、健康状态 | 负责 | 上报连接与容量状态 |
| Controller-Agent 通信 | 校验节点身份并加密传输 | 校验 Controller 证书并只走 TLS/WSS |
| 目标白名单 | 权威来源，生成版本化策略快照 | 保存内存副本，逐请求校验且不能超过本地上限 |
| 入站监听 | 提供公网 HTTPS/WSS | 默认零入站监听，本地管理面仅允许回环地址 |
| 本地 ACL、DNS 后 SSRF 防护 | 下发目标策略 | 独立执行最终校验 |
| 日志、审计、指标 | 聚合与输出 | 输出脱敏本地诊断 |

**Agent 不是保密边界。** Agent 作为 L7 出口，执行登录请求时会瞬时看到 `Cookie`、密码和登录表单。系统保证的是 Agent 不持久化、不记录、不解析这些字段，并在请求完成后释放内存；不能宣称 Agent 永远不可见凭据。若某个设备连瞬时接触凭据都不可接受，该设备不得承载对应目标的登录请求。

### 0.4 需求规模

| 类别 | P0 | P1 | 合计 |
| --- | ---: | ---: | ---: |
| 功能需求 | 45 | 9 | 54 |
| 非功能需求 | 19 | 0 | 19 |

---

## 1. 背景与现状

### 1.1 现有系统能力基线

当前 `subprojects/go_proxy` 是一个仅使用 Go 1.22 标准库的 Web 代理，用于解决浏览器访问学校系统时的 CORS 问题。它采用固定端点的信封式 RPC：

| 能力 | 当前实现 |
| --- | --- |
| 健康检查 | `GET /__proxy__/health` |
| 会话初始化/重置 | `POST /__proxy__/session` |
| 请求转发 | `POST /__proxy__/request` |
| 请求格式 | JSON 中包含 `method`、`url`、`headers`、`bodyBase64`、`followRedirects` |
| 响应格式 | JSON 中包含 `statusCode`、`reasonPhrase`、`headers`、`bodyBase64`、`hasActiveLogin` |
| 会话 Cookie | `njust_schedule_proxy_session`，HttpOnly |
| 上游 Cookie | 当前保存在单进程 `cookiejar` |
| 会话空闲期 | 2 小时 |
| 目标限制 | 精确 Origin 白名单，未配置时默认拒绝 |
| SSRF 防护 | 建连前解析并拒绝回环、私网、链路本地、CGNAT 等地址 |
| 重定向 | 当前代理可选跟随，最多 10 跳，每跳重新校验目标 |
| 响应头 | 当前仅透传少量安全头 |
| 客户端重试 | 仅 GET 自动重试 |

### 1.2 现有架构痛点

1. **无法跨网络域扩展**：单进程公网服务器无法直接访问仅限校园网内网可达的业务系统，而校园网设备通常位于 NAT 后。
2. **客户端认证负担重**：旧客户端需要自行处理登录页、验证码、Cookie 和多次 302 跳转。
3. **单点状态易失**：上游 Cookie 只存在单个代理进程内，重启后登录态全部丢失。
4. **职责混杂**：现有代理同时承担网络出口、Cookie 状态、登录兼容和安全策略，难以扩展到多个节点。
5. **大载荷效率不足**：v1 使用完整 JSON 与 Base64 返回大文件，不适合大文件、SSE 和长连接。

---

## 2. 目标、非目标与前提假设

### 2.1 核心目标

| 编号 | 目标描述 |
| --- | --- |
| G-01 | Agent 可在无公网 IP、无入站端口的设备上运行，并主动连接 Controller |
| G-02 | Controller 兼容现有 v1 客户端，同时提供 v2 托管接口 |
| G-03 | Controller 统一持有 Cookie、登录、重定向和会话状态 |
| G-04 | 托管凭据采用信封加密保存，只能用于显式授权的账号和目标 |
| G-05 | 会话绑定节点，路由具备真实请求探测、容量控制和明确故障语义 |
| G-06 | 日志、审计和指标强制脱敏，不记录密码、Cookie 或认证正文 |
| G-07 | 支持 `relay`、`hybrid`、`managed` 分批迁移和回滚 |
| G-08 | P0 保持部署简单，Agent 端不引入凭据协议、Cookie 存储或登录状态机 |

### 2.2 非目标

- 不建设公开、匿名的开放正向代理。
- 不绕过目标站点的访问控制、验证码、二次验证或风控策略。
- 不在用户未明确授权时持久化学校账号密码。
- 不允许任意 Agent 读取已保存的账号密码；Controller 只向本次执行登录的节点下发对应请求。
- P0 不提供任意 TCP/UDP 隧道、SOCKS、VPN 或远程桌面透传。
- 不把同一有状态的登录会话随机轮询到多个出口 IP。
- 不承诺在节点失联后自动重放非幂等请求。
- 不在 P0 实现多 Controller 共识、跨地域状态同步或复杂服务网格。

### 2.3 前提假设

1. Controller 拥有稳定域名、有效 TLS 证书和公网可达的 HTTPS/WSS 入口。
2. Agent 至少能出站访问 Controller 的 443 端口或其他配置端口。
3. 小规模部署使用内置纯 Go SQLite、本地 Argon2id/HKDF 和 AES-256-GCM 信封加密。
4. 生产环境可切换至 PostgreSQL、外部 KMS/Vault 和 OIDC，但不改变 Controller-Agent 职责边界。
5. 用户明确同意由 Controller 保存账号密码，并知晓执行登录的 Agent 会瞬时接触请求正文。

---

## 3. 术语与角色定义

| 术语 | 定义 |
| --- | --- |
| Controller | 公网控制面与数据面入口，负责认证、路由、Cookie、登录、重定向、凭据、日志和管理 API |
| Agent / Node | 部署在目标网络附近的 L7 出口进程，只执行 Controller 下发的单次 HTTP 请求 |
| `relay` 模式 | v1 兼容模式，账号密码由客户端持有并随登录请求透传，Controller 不持久化 |
| `managed` 模式 | Controller 托管凭据，并负责登录、Cookie、验证码、续期和自动重登 |
| `hybrid` 桥接态 | 客户端通过 v2 完成一次托管登录，存量业务代码继续使用 v1 `/__proxy__/request` |
| `evolve` 模式 | 同一部署同时开放 `relay`、`hybrid`、`managed`、v1 和 v2 |
| Principal | 客户端认证主体，可对应 OIDC 用户或绑定设备密钥的独立设备主体 |
| Account | 一个逻辑上游账号，归属于某个 Principal |
| Credential | 上游账号密码或其他认证材料；当前主要指账号密码 |
| Upstream Session | Controller 中的上游 Cookie、令牌和登录状态集合 |
| CookieJar | Controller 内按 Account 或 ProxySession 隔离的上游 Cookie 权威存储 |
| LoginAttempt | 一次登录编排事务，包含目标、Agent、Cookie 快照、状态和截止时间 |
| PreAuthContext | Controller 内存中的预登录上下文，保存预登录 Cookie 与隐藏字段，TTL 默认 120 秒 |
| ProxySession | v1 兼容会话，Cookie 名为 `njust_schedule_proxy_session` |
| Pool | 具有相同地域、网络能力或目标策略的一组 Agent |
| Target Policy | Controller 生成的目标白名单与限制集合，包含版本、有效期、Origin 和私网目标开关 |
| Request ID | 单次 HTTP 执行的唯一标识，贯穿 Controller、Agent 与审计日志 |
| Chain ID | 一条重定向链或登录链的关联 ID，用于串联多个 Request ID |
| Stream ID | 一条 WSS 逻辑请求流在当前连接内的 32 位无符号整型标识 |

---

## 4. 总体架构设计

### 4.1 分布式部署拓扑

```mermaid
flowchart LR
    W[Web / Flutter Client] -->|HTTPS / WSS| C[Controller]
    ADM[Admin Web Console] -->|HTTPS + Admin Auth| C
    C --> DB[(SQLite / PostgreSQL)]
    C --> KMS[Local Envelope Key / KMS Vault]
    C --> OBS[RingBuffer Logs / Metrics / Audit]
    C <-->|Outbound WSS Tunnel| A1[Agent A: 校园网节点]
    C <-->|Outbound WSS Tunnel| A2[Agent B: 家庭宽带节点]
    C <-->|Outbound WSS Tunnel| A3[Agent C: 云端出口节点]
    A1 --> U1[校内/教务受限上游]
    A2 --> U2[公网允许上游]
    A3 --> U3[公网允许上游]
```

Agent 主动向 Controller 发起出站 WSS 连接。图中的双向箭头表示握手成功后的全双工多路复用，不代表 Controller 可以主动拨入 Agent。

### 4.2 核心角色职责

#### Controller

- 终止公网 TLS 和 WSS，提供 v1 兼容 API、v2 API、Admin API 和嵌入式控制台。
- 认证客户端、管理员和 Agent，维护节点注册表、连接状态、容量与健康信息。
- 维护每个 `ProxySession`、`Account` 和 `AccountSession` 的 CookieJar。
- 根据目标、池、健康度和负载选择 Agent，并维持会话粘性。
- 编译并下发版本化 Target Policy；策略变更只影响后续请求，并要求 Agent 返回确认。
- 解析登录页、保存隐藏字段、处理验证码、解密凭据并构造登录请求。
- 逐跳处理 3xx、每跳重新校验目标、更新 Cookie 并决定停止还是继续。
- 计算 v1 `hasActiveLogin` 兼容字段，管理重试、冷却、审计和脱敏日志。
- 统一执行幂等与故障恢复策略，对不可安全恢复的请求返回明确错误。

#### Agent

- 主动建立并维持到 Controller 的出站 WSS 长连接，断线后指数退避并加入抖动。
- 上报版本、能力、池、连接状态、并发流、内存水位和出口 IP。
- 校验 Controller TLS 证书，在收到有效 Target Policy 前不执行请求。
- 将 Controller 策略与本地允许上限求交集；策略过期、版本不匹配或试图扩大权限时拒绝执行。
- 接收 `execute_request`，执行一次 HTTP/HTTPS 请求，不自行追加下一跳。
- 原样返回状态码、完整响应头、响应体和错误；多个 `Set-Cookie` 必须保留。
- 执行本地 Origin ACL、DNS 解析后 IP 校验、超时、取消和流控。
- 默认不开放入站 HTTP/TCP 监听；如提供本地健康检查，只绑定回环地址。
- 不保存 CookieJar、不保存密码、不解析 HTML、不判断登录成功、不跟随重定向。
- 不持久化或记录请求正文、响应正文、`Authorization`、`Cookie`、`Set-Cookie`。

#### 客户端

- 旧客户端零改动使用 `relay`。
- 可先切换到 `hybrid`，只改登录入口并复用 v1 业务请求。
- 完整迁移后使用 v2 `managed` 接口和 `challenge_required` 状态机。
- 遵循 `requestId`、`retryable`、`outcome_unknown` 等显式错误契约。

### 4.3 单次请求与重定向数据流

```mermaid
sequenceDiagram
    participant Client
    participant C as Controller
    participant A as Agent
    participant U as Upstream

    Client->>C: HTTP request
    C->>C: 选择 Agent / 取出 Cookie / ACL 预检
    C->>A: execute_request(step 1, Cookie)
    A->>A: DNS + SSRF + 目标 ACL
    A->>U: 单次 HTTP request
    U-->>A: 302 Location + Set-Cookie
    A-->>C: execute_response(metadata)
    C->>C: 校验 Location / 更新 CookieJar
    C->>A: execute_request(step 2, 新 Cookie)
    A->>U: 单次 HTTP request
    U-->>A: 200 + body
    A-->>C: execute_response(buffered/stream)
    C-->>Client: Final response
```

Controller 在一条重定向链中维护 `chainId`，每个 HTTP 跳拥有独立 `requestId`。各跳复用同一 Agent WSS 连接和底层 HTTP 连接池，但 Agent 不需要知道这条链的 Cookie 或业务含义。

---

## 5. 双模式并存与平滑演进

### 5.1 三种接入形态

| 维度 | `relay`（v1） | `hybrid`（v1+v2） | `managed`（v2） |
| --- | --- | --- | --- |
| 客户端 | 现有 Flutter Web | 仅改登录入口 | 完整 v2 客户端 |
| 凭据位置 | 客户端持有 | Controller 加密保存 | Controller 加密保存 |
| 登录编排 | Controller 按 v1 请求透传并维护 Cookie | Controller 托管 | Controller 托管 |
| 验证码 | 客户端按旧流程处理 | Controller 挑战状态机 | Controller 挑战状态机 |
| 重定向 | Controller 按 `followRedirects` 决定返回或逐跳处理 | Controller 逐跳处理 | Controller 逐跳处理 |
| 会话状态 | Controller ProxySession | ProxySession 绑定 Account | AccountSession |
| 自动重登 | 不支持 | 支持安全请求 | 支持安全请求 |
| 节点切换 | 保守失败，要求客户端重登 | 安全方法可重登 | 安全方法可重登 |

### 5.2 `evolve` 运行准则

1. v1、v2、Admin API 与三种模式在同一构建中并存，通过账号和会话字段显式标记模式。
2. 新客户端通过 `GET /v2/capabilities` 发现协议、凭据模式、体积限制和功能开关。
3. `GET /__proxy__/health` 保持 `{"ok": true}` 兼容，只追加可选字段。
4. `managed` 失败不得自动切换为 `relay`，默认 `allowManagedToRelayFallback = false`。
5. 每个请求必须记录 `mode`、`accountId`、`proxySessionId`、`chainId` 和 `requestId` 中的适用字段，禁止依赖正文嗅探猜测模式。

### 5.3 迁移路径

1. **底座多节点化**：部署 Controller 和多个 Agent，旧客户端通过 v1 直接获得跨网络访问能力。
2. **混合桥接**：客户端只替换登录入口，Controller 完成托管登录并返回兼容 `njust_schedule_proxy_session`。
3. **完整 v2**：业务请求迁移到 `/v2/accounts/{accountId}/requests`，客户端不再解析 Cookie 或 302。

---

## 6. 功能需求规格

优先级定义：`P0` 为首个可上线版本必交项；`P1` 为规模化与体验增强项。

### 6.1 兼容与演进（FR-COMP）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| FR-COMP-01 | P0 | 同一 Controller 同时接受 v1 `relay`、v1+v2 `hybrid` 和 v2 `managed` 客户端 | 三种客户端可并发完成请求，无需拆分域名或实例 |
| FR-COMP-02 | P0 | 默认运行在可长期保持的 `evolve` 模式 | v1 与 v2 并存，managed 能力可独立灰度 |
| FR-COMP-03 | P0 | 保持 v1 端点、字段、错误语义、`Location` 透传和 CORS 行为兼容 | 现有 Go 测试和旧 Flutter Web 回归测试通过 |
| FR-COMP-04 | P0 | 提供 `/v2/capabilities` 能力发现接口 | 返回协议版本、凭据模式、功能开关、超时和体积限制 |
| FR-COMP-05 | P0 | 禁止 `managed` 到 `relay` 的静默降级 | managed 失败返回明确错误码，不自动调用 v1 登录 |
| FR-COMP-06 | P1 | 支持 Agent 协议 N 与 N-1 并存 | Controller 滚动升级期间旧 Agent 可继续服务 |

### 6.2 Agent 注册、连接与生命周期（FR-NODE）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| FR-NODE-01 | P0 | Agent 主动连接 `/v2/node/connect` 建立出站 WSS | NAT 后且无端口映射的设备可以稳定上线 |
| FR-NODE-02 | P0 | 使用一次性注册令牌换取节点凭据 | 令牌单次有效，数据库仅保存令牌哈希 |
| FR-NODE-03 | P1 | 支持可选 mTLS 客户端证书认证 | 证书 SAN 必须精确绑定 `nodeId` |
| FR-NODE-04 | P0 | `hello` 与心跳上报版本、能力、池、并发流、内存水位和出口 IP | Controller 可实时计算节点容量与健康状态 |
| FR-NODE-05 | P0 | 双向心跳和快速摘除 | WSS 断开 1 秒内摘除，45 秒无心跳判定假死 |
| FR-NODE-06 | P0 | 支持节点优雅排水（Drain） | 不再分配新会话，存量请求在截止时间前完成 |
| FR-NODE-07 | P0 | 支持节点即时吊销（Revoke） | 立即关闭连接、撤销绑定会话并拒绝重连 |
| FR-NODE-08 | P1 | 断线重连采用指数退避与 Full Jitter | 1 秒起步、上限 60 秒，恢复时无明显重连惊群 |
| FR-NODE-09 | P0 | Controller 与 Agent 只允许通过 TLS/WSS 通信 | Agent 校验证书与主机名，生产环境拒绝 `ws://` 和无效证书 |
| FR-NODE-10 | P0 | Agent 默认不开放入站服务端口 | 局域网扫描无法发现可连接的管理端口；本地健康检查仅绑定 `127.0.0.1` |
| FR-NODE-11 | P0 | Controller 下发版本化 Target Policy，Agent 执行策略交集 | Agent 在收到有效策略前拒绝请求；策略不能扩大到本机允许上限之外 |

### 6.3 Controller 会话、探测与路由（FR-SESSION）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| FR-SESSION-01 | P0 | 上游会话粘性绑定到唯一 Agent | 同一会话的连续请求默认命中同一节点 |
| FR-SESSION-02 | P0 | 新会话按 Pool、目标策略、最近探测结果、健康度和负载选优 | 路由原因可通过调试头或管理端追踪 |
| FR-SESSION-03 | P0 | `relay`、`hybrid`、`managed` 会话权限严格隔离 | 未授权的 v1 ProxySession 无法调用 v2 Account API |
| FR-SESSION-04 | P0 | Agent 失联后禁止自动重放非幂等请求 | 已发出 POST/PUT/PATCH/DELETE 返回 `502 outcome_unknown`，`retryable=false` |
| FR-SESSION-05 | P0 | 仅安全方法允许故障切换执行 | managed GET/HEAD 可在新节点重登；relay 返回会话失效 |
| FR-SESSION-06 | P0 | 托管会话过期时按账号执行 Singleflight 重登 | 同一账号并发的多个过期请求只触发一次登录 |
| FR-SESSION-07 | P0 | 支持会话查询、主动登出和销毁 | 状态至少包含 `active`、`challenge_required`、`expired`、`revoked`、`locked` |
| FR-SESSION-08 | P0 | Controller 通过普通单步请求执行目标探测并计算可达性 | Agent 只返回请求结果，不维护目标健康状态；失败目标停止分配新流量 |

### 6.4 托管凭据（FR-CRED）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| FR-CRED-01 | P0 | 托管 API 强制校验 Principal 身份和资源归属 | 无合法主体凭证或跨主体访问返回 `401/403` |
| FR-CRED-02 | P0 | 密码使用 AES-256-GCM 信封加密持久化 | 每账号独立 DEK，AAD 绑定租户、账号和用户名哈希 |
| FR-CRED-03 | P0 | 存储与密钥驱动可插拔 | P0 使用 SQLite + LocalKey；生产可切换 PostgreSQL + KMS/Vault |
| FR-CRED-04 | P0 | 密码为 Write-Only Secret | 客户端、管理后台和日志均不能读取密码原值 |
| FR-CRED-05 | P0 | 只有登录编排器可按请求解密凭据 | 解密结果只用于构造该次登录 POST，不缓存在会话对象 |
| FR-CRED-06 | P0 | 支持凭据更新、撤销与 Crypto-Shred | 删除后立即销毁 DEK 与密文，停止后续登录，并撤销相关会话 |
| FR-CRED-07 | P1 | 支持主密钥 KEK 平滑轮换 | 轮换仅重新包裹 DEK，不需要读取密码明文 |

### 6.5 登录与重定向编排（FR-LOGIN）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| FR-LOGIN-01 | P0 | 登录状态机支持 `challenge_required` | 验证码或单处登录确认不会直接判定为密码错误 |
| FR-LOGIN-02 | P0 | Controller 维护 `PreAuthContext`，TTL 默认 120 秒 | 保存预登录 Cookie、隐藏字段和尝试 ID；等待期间不保存明文密码 |
| FR-LOGIN-03 | P0 | Controller 逐跳处理登录重定向并更新 CookieJar | 每个 3xx 都重新校验目标、Cookie 和 Origin，最多 10 跳 |
| FR-LOGIN-04 | P0 | 挑战令牌单次有效并绑定 LoginAttempt | 过期、跨账号或重复提交均被拒绝 |
| FR-LOGIN-05 | P0 | 支持上游单处登录冲突交互 | 不自动踢掉其他端会话，由用户选择 `continue` 或 `cancel` |
| FR-LOGIN-06 | P0 | 登录失败分级计数和账号冷却 | 连续 3 次密码错误锁定自动重登 15 分钟 |
| FR-LOGIN-07 | P1 | 自动重登遇到交互挑战时暂停 | 返回 `challenge_required`，禁止后台循环请求验证码 |

### 6.6 HTTP 代理数据面（FR-PROXY）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| FR-PROXY-01 | P0 | 支持可配置的 HTTP/HTTPS 方法，并在 Controller 与 Agent 两端执行 Origin/SSRF 校验 | 建连前拒绝回环、私网、链路本地、元数据地址和 DNS 重绑定 |
| FR-PROXY-02 | P0 | Agent 对每个 `execute_request` 只执行一次请求 | 收到 3xx 时返回状态与响应头，不访问 `Location` |
| FR-PROXY-03 | P0 | Controller 负责重定向链、每跳安全校验和敏感头剥离 | 跨 Origin 自动去除 `Authorization`，非法目标立即中止 |
| FR-PROXY-04 | P0 | 保持 v1 `followRedirects` 语义 | `false` 时原样返回 3xx；`true` 时由 Controller 逐跳完成 |
| FR-PROXY-05 | P0 | 由 Controller 计算 v1 `hasActiveLogin` | 旧客户端登录态判断行为保持一致 |
| FR-PROXY-06 | P0 | 完整保留重复响应头 | 多个 `Set-Cookie` 使用有序键值列表传输，不能被合并为单值 |
| FR-PROXY-07 | P0 | 支持请求级超时、取消传播和并发配额 | 客户端断开后 1 秒内发送 `cancel` 并中止上游请求 |
| FR-PROXY-08 | P1 | 支持 `/v2/accounts/{id}/exchange` 流式上传与下载 | 100 MiB 传输时内存不随总大小线性增长 |
| FR-PROXY-09 | P1 | 支持 SSE、Range 和条件请求 | `Range`、`Content-Range`、`ETag`、`Last-Modified` 正确透传 |

### 6.7 管理 API、日志与控制台（FR-ADMIN）

| ID | 优先级 | 需求描述 | 验收标准 |
| --- | --- | --- | --- |
| FR-ADMIN-01 | P0 | 提供节点列表、详情、Drain、Revoke、一次性注册令牌和 Target Policy API | 管理员可完成节点生命周期与目标白名单管理 |
| FR-ADMIN-02 | P0 | 提供账号查询、会话撤销、解锁和凭据销毁 API | 管理员无法查看密码明文或导出上游 Cookie |
| FR-ADMIN-03 | P0 | 提供统一脱敏结构化日志和内存 Ring Buffer | 敏感键统一替换为 `[REDACTED]`，支持按 `requestId` 查询 |
| FR-ADMIN-04 | P0 | 敏感操作写入持久化安全审计表 | 包含 `actor`、`action`、`resource`、`requestId`、`result` 和时间戳 |
| FR-ADMIN-05 | P1 | 提供 `go:embed` 单二进制控制台和 SSE 实时日志流 | 访问 `/admin/ui` 即可查看节点、日志并执行 Drain/Revoke |
| FR-ADMIN-06 | P1 | 支持按租户、节点、`requestId` 和错误码检索 | 查询有复合索引，可导出脱敏诊断报告 |

---

## 7. 非功能需求规格

### 7.1 可用性与容量

| ID | 指标项 | 目标值 |
| --- | --- | --- |
| NFR-REL-01 | 控制面可用性 | P0 单实例秒级重启；P1 多实例目标 99.9%/月 |
| NFR-REL-02 | 节点断线摘除延迟 | WSS 断开后 1 秒内摘除；无心跳 45 秒内摘除 |
| NFR-REL-03 | Agent 断网自愈 | 网络恢复后 60 秒内重新上线 |
| NFR-REL-04 | 单 Controller 基础容量 | 至少 200 个在线 Agent、10,000 个会话、1,000 个并发流 |
| NFR-REL-05 | Agent 资源占用 | 静态内存不超过 25 MiB，支持 Linux/Windows/macOS 和 ARM/MIPS |
| NFR-REL-06 | 撤销生效延迟 | Logout、Revoke 或删除凭据后 5 秒内阻断后续请求 |

### 7.2 性能与背压

| ID | 指标项 | 目标值 |
| --- | --- | --- |
| NFR-PERF-01 | 同地域控制面转发损耗 | 小请求附加开销 P95 不超过 30 ms，不含 Agent 到上游耗时 |
| NFR-PERF-02 | 跨地域控制面转发损耗 | 小请求附加开销 P95 不超过 150 ms，不含上游耗时 |
| NFR-PERF-03 | 重定向单跳编排开销 | Controller 内除网络往返外的处理 P95 不超过 5 ms |
| NFR-PERF-04 | 中间 3xx 响应体 | 使用 metadata 模式时不传输正文；单条链最多 10 跳 |
| NFR-PERF-05 | 流式背压 | 单条流默认窗口 1 MiB，慢客户端场景内存不随响应总大小增长 |

### 7.3 安全、兼容与可观测性红线

- **NFR-SEC-01（全链路加密）**：客户端和 Agent 接入强制 TLS 1.2+ 并优先 TLS 1.3；Agent 必须校验 Controller 证书和主机名，Controller 必须校验节点凭据或 mTLS，生产模式拒绝明文传输凭据。
- **NFR-SEC-02（双端校验）**：Controller 与 Agent 独立执行 Origin 白名单和 DNS 解析后防 SSRF 校验，任一端拒绝即阻断。
- **NFR-SEC-03（零明文日志）**：日志底层拦截 `password`、`secret`、`cookie`、`set-cookie`、`authorization`、登录正文和验证码答案。
- **NFR-SEC-04（加密基线）**：持久化凭据使用 AES-256-GCM 或 ChaCha20-Poly1305，KEK 不存入业务数据库。
- **NFR-SEC-05（零入站暴露）**：Agent 默认不监听任何公网或局域网端口；本地管理接口只能绑定回环地址或通过 Unix Socket 提供。
- **NFR-SEC-06（策略最小权限）**：Target Policy 必须带版本、签发时间和过期时间；Agent 只执行 Controller 策略与本地允许上限的交集。
- **NFR-COMP-01（v1 兼容）**：v1 接口只允许追加可选响应字段，不改变既有字段类型、状态码映射或 Cookie 名称。
- **NFR-OBS-01（全链路追踪）**：每个请求生成或继承 `requestId`、`chainId` 与 W3C `traceparent`，贯穿 API、WSS、审计和日志。

---

## 8. 系统模块与代码组织

### 8.1 模块职责

| 所属端 | 模块 | 核心职责 |
| --- | --- | --- |
| Controller | `gateway/v1` | v1 端点、CORS、ProxySession 和旧字段兼容 |
| Controller | `gateway/v2` | 能力、账号、登录挑战、请求和 exchange API |
| Controller | `auth` | Principal、OIDC、Admin RBAC 和 Agent 认证 |
| Controller | `registry` | Agent 注册、WSS 连接、心跳、容量、Drain/Revoke |
| Controller | `routing` | 池过滤、会话粘性、探测结果、健康分和故障判定 |
| Controller | `session` | ProxySession、AccountSession、CookieJar 和状态生命周期 |
| Controller | `login` | 登录页解析、PreAuthContext、验证码、Singleflight 和逐跳重定向 |
| Controller | `vault` | KeyWrapper、AES-GCM 信封加密、DEK 轮换与 Crypto-Shred |
| Controller | `broker` | 外部 HTTP 到 WSS 流的桥接、请求/响应头转换、背压和取消 |
| Controller | `admin` / `ui` | 管理 API、SSE 日志流和内嵌控制台 |
| Agent | `wsclient` | 出站 WSS、节点认证、心跳和重连 |
| Agent | `executor` | 单次 HTTP 请求、完整头返回、连接池、超时和取消 |
| Agent | `policy` | 本地 Origin ACL、DNS 后 IP 校验和安全 Dialer |
| Agent | `mux` / `limits` | 多路复用、流控、并发与内存限制 |

### 8.2 推荐 Go 工程结构

```text
subprojects/proxy/
  cmd/
    controller/
    agent/
    all-in-one/
  internal/
    protocol/                 # v1/v2 DTO、WSS 控制帧和二进制帧
    controller/
      auth/
      admin/
      registry/
      routing/
      session/                # CookieJar 与 AccountSession
      vault/
      login/                  # 登录解析、挑战和重定向编排
      broker/
      store/
      ui/
    agent/
      wsclient/
      executor/               # 只执行单次请求，不保存业务状态
      policy/
      limits/
    observability/            # 脱敏 slog、RingBuffer、指标和审计
  web-console/
```

---

## 9. Agent 接入与内部 WSS 协议

### 9.1 节点准入

认证信息不得放在 WebSocket URL 查询参数中，避免被反向代理访问日志记录。

| 方式 | 适用场景 | 要求 |
| --- | --- | --- |
| 一次性注册令牌 + 短期连接令牌 | 开发、受控校园网和家庭内网 | `enrollToken` TTL 默认 15 分钟，单次有效；数据库只存哈希 |
| mTLS + 短期连接令牌 | 生产环境和敏感目标 | 校验客户端证书链，SAN 必须绑定 `nodeId` |

Agent 只主动发起出站 TLS/WSS 连接，不监听公网或局域网服务端口。因此同一网络中的其他设备无法把 Agent 当作代理或管理接口扫描和连接。Agent 如提供本地健康检查，只允许绑定 `127.0.0.1` / `::1` 或 Unix Socket，并默认关闭。

```mermaid
sequenceDiagram
    participant ADM as Admin
    participant C as Controller
    participant A as Agent
    ADM->>C: 创建节点 + enrollToken
    C-->>ADM: nodeId + 一次性令牌
    A->>C: POST /v2/node-enroll
    C-->>A: 节点凭据 / 客户端证书
    A->>C: TLS/WSS /v2/node/connect
    A->>C: hello(nodeId, version, pool, capabilities, limits)
    C-->>A: hello_ack(connectionId, heartbeatSeconds, limits)
    C-->>A: policy_snapshot(version, allowedOrigins, expiresAt)
    A->>C: policy_ack(version, effectivePolicyHash)
    loop 每 15 秒
        A->>C: heartbeat(inflightStreams, memoryBytes)
        C-->>A: heartbeat_ack
    end
```

### 9.2 节点状态机

| 状态 | 接收新会话 | 继续存量流 | 说明 |
| --- | --- | --- | --- |
| `connecting` | 否 | 否 | 正在建立 TLS/WSS 连接 |
| `authenticating` | 否 | 否 | 已发送 `hello`，等待 Controller 校验 |
| `online` | 是 | 是 | 心跳正常、容量未满、最近探测未标记不可达 |
| `degraded` | 否 | 是 | 延迟高、错误率高或部分目标探测失败 |
| `draining` | 否 | 是 | 等待存量请求在截止时间前完成 |
| `offline` | 否 | 否 | 连接关闭或心跳超时 |
| `revoked` | 否 | 否 | 凭据已撤销，拒绝后续连接 |

### 9.3 内部协议只保留单步执行原语

Controller 发往 Agent 的请求已经包含最终 URL、Cookie、业务正文和响应模式。Agent 不解释登录页，不决定下一跳，也不维护 `sessionKey`。

#### `hello`

```json
{
  "v": 2,
  "type": "hello",
  "id": "msg-01JHELLO",
  "timestamp": "2026-10-23T12:00:00Z",
  "nodeId": "node-njust-dorm-01",
  "agentVersion": "3.0.0",
  "protocol": "njust-proxy.node.v2",
  "pool": "njust-campus",
  "policyVersion": 0,
  "policyHash": "",
  "capabilities": {
    "http": true,
    "streaming": true,
    "duplicateHeaders": true,
    "cancel": true
  },
  "limits": {
    "maxStreams": 256,
    "maxRequestBytes": 104857600,
    "maxResponseBytes": 104857600
  },
  "observedPublicIp": "203.0.113.10"
}
```

#### `execute_request`

```json
{
  "v": 2,
  "type": "execute_request",
  "id": "msg-01JREQUEST",
  "streamId": 42,
  "chainId": "chain-01JREDIRECT",
  "request": {
    "requestId": "req-01JREQUEST",
    "method": "GET",
    "url": "https://bkjw.njust.edu.cn/jsxsd/xskb/xskb_list.do",
    "headers": [
      ["accept", "text/html"],
      ["cookie", "JSESSIONID=...; route=..."]
    ],
    "bodyBase64": "",
    "responseMode": "buffered",
    "deadline": "2026-10-23T12:00:42Z"
  },
  "trace": {
    "requestId": "req-01JREQUEST",
    "traceparent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
  }
}
```

#### `execute_response`

```json
{
  "v": 2,
  "type": "execute_response",
  "id": "req-01JREQUEST",
  "streamId": 42,
  "chainId": "chain-01JREDIRECT",
  "status": 302,
  "reason": "Found",
  "headers": [
    ["location", "https://ids.njust.edu.cn/authserver/login"],
    ["set-cookie", "JSESSIONID=...; Path=/; HttpOnly"],
    ["set-cookie", "ROUTEID=.node-a; Path=/"]
  ],
  "bodyBase64": "",
  "error": null
}
```

`responseMode` 定义：

| 值 | 用途 | Agent 返回 |
| --- | --- | --- |
| `metadata` | 中间 3xx、探测 | 状态码和完整响应头；不向 Controller 传输正文，响应体按上限丢弃或关闭连接 |
| `buffered` | P0 普通请求 | 状态码、完整响应头、`bodyBase64` |
| `stream` | P1 exchange 或大文件 | 先返回状态和响应头，正文通过二进制帧传输，`FLAG_FIN` 结束 |

### 9.4 Controller-Agent 通信安全与目标策略下发

1. Agent 必须使用系统 CA 或配置的私有 CA 校验 Controller 证书、主机名和有效期，禁止跳过证书校验。
2. Controller 必须通过节点凭据或 mTLS 认证 Agent。IP 白名单只能作为辅助限制，不能替代节点身份认证，因为 Agent 可能位于动态 NAT 地址后。
3. TLS 已保护 WSS 中的 Cookie、密码和响应正文。P0 不叠加自定义消息级加密，避免增加协议复杂度；若未来跨不可信中间节点转发，再单独评估消息签名。
4. Agent 在 `hello_ack` 后等待 Controller 下发 `policy_snapshot`。未获得未过期策略前，Agent 不执行 `execute_request`。
5. Controller 下发的策略是权威业务策略，但 Agent 本地配置同时保存一份允许上限。Agent 只执行两者交集，Controller 无法通过下发策略扩大该 Agent 的本机访问范围。
6. 策略快照带有 `version`、`issuedAt`、`expiresAt` 和 `policyHash`。Agent 与本地允许上限求交集后，在 `policy_ack` 中返回 `effectivePolicyHash`；重新连接后必须重新接收策略，不使用上一次连接留下的内存状态。
7. 策略至少包含允许的 Origin、是否允许私网目标、允许的端口和请求体上限。Origin 默认精确匹配，不支持通配符扩大私网范围。

```json
{
  "v": 2,
  "type": "policy_snapshot",
  "id": "msg-01JPOLICY",
  "policy": {
    "version": 17,
    "issuedAt": "2026-10-23T12:00:00Z",
    "expiresAt": "2026-10-23T12:10:00Z",
    "policyHash": "sha256:1d0f...",
    "allowedOrigins": [
      "https://bkjw.njust.edu.cn",
      "https://ids.njust.edu.cn"
    ],
    "allowPrivateTargets": false,
    "allowedPorts": [443],
    "maxRequestBytes": 104857600
  }
}
```

推荐部署边界：

| 控制项 | Controller | Agent |
| --- | --- | --- |
| 客户端与账号授权 | 权威校验 | 不参与 |
| 目标 Origin 白名单 | 生成版本化策略并绑定 Pool | 与本地上限求交集后逐请求校验 |
| DNS 与私网 SSRF | 请求前预检 | 解析 IP 后再次校验 |
| 节点身份 | 注册令牌、短期凭据或 mTLS | 保存节点私钥或凭据 |
| 入站暴露 | 公网 HTTPS/WSS | 默认无监听，本地管理仅回环 |

### 9.5 帧类型

| 类型 | 方向 | 说明 |
| --- | --- | --- |
| `hello` / `hello_ack` | Agent/Controller | 握手、版本、池和限制协商 |
| `policy_snapshot` / `policy_ack` | Controller/Agent | 下发并确认版本化目标白名单与限制 |
| `heartbeat` / `heartbeat_ack` | Agent/Controller | 15 秒心跳、活跃流和内存水位 |
| `execute_request` | C -> A | 执行一次请求，不包含重定向或登录状态机 |
| `execute_response` | A -> C | 返回状态、完整响应头、正文或结构化错误 |
| `stream_window` | 双向 | 信用窗口增量，初始窗口默认 1 MiB |
| `cancel` | 双向 | 取消指定 `streamId` |
| `stream_error` | 双向 | 流级错误，如 ACL、SSRF、DNS、超时或连接失败 |
| `drain` | C -> A | 进入优雅排水 |

协议不包含凭据下发、登录结果判断、Agent 侧会话清理、Agent 侧预登录上下文或 Cookie 状态维护。

### 9.6 二进制数据帧

| 字节偏移 | 长度 | 字段 | 说明 |
| --- | --- | --- | --- |
| `0` | 1 Byte | `version` | 固定为 `0x02` |
| `1` | 1 Byte | `frame_type` | `0x01` 请求体，`0x02` 响应体 |
| `2..3` | 2 Bytes | `flags` | `0x0001 FLAG_FIN`；`0x0002 FLAG_ERR` |
| `4..7` | 4 Bytes | `streamId` | 大端序 32 位无符号流编号 |
| `8..11` | 4 Bytes | `sequence` | 从 0 开始严格递增 |
| `12..N` | 变长 | `payload` | 二进制负载，单帧最大 64 KiB |

Controller 与 Agent 都必须使用单一有序写队列。同一 `streamId` 的控制帧和数据帧按 FIFO 写入，`FLAG_FIN` 标记最后一个正文分块。

---

## 10. 外部 HTTP API

### 10.1 v1 兼容接口

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `GET` | `/__proxy__/health` | 返回兼容健康信息 |
| `POST` | `/__proxy__/session` | 创建、续期或重置 `njust_schedule_proxy_session` |
| `POST` | `/__proxy__/request` | 接收 v1 请求；`followRedirects` 由 Controller 处理 |

v1 行为约束：

1. `followRedirects=false` 时，Controller 返回 Agent 收到的第一个 3xx 和 `Location`。
2. `followRedirects=true` 时，Controller 逐跳执行，每跳重新校验目标并更新 CookieJar。
3. `hasActiveLogin` 始终由 Controller 根据兼容规则计算，不从 Agent 透传。
4. v1 响应头过滤规则可保持兼容，但 Controller 内部必须先从 Agent 获取完整响应头。

### 10.2 v2 主体与托管接口

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `POST` | `/v2/principals/device-register` | 注册设备绑定 Principal |
| `GET` | `/v2/capabilities` | 返回协议、模式和限制 |
| `GET` | `/v2/accounts` | 列出当前 Principal 的账号元数据 |
| `POST` | `/v2/accounts` | 创建托管账号，可选 `bindLegacySession` |
| `PUT` | `/v2/accounts/{accountId}/credential` | 验证新密码后替换旧密文 |
| `DELETE` | `/v2/accounts/{accountId}/credential` | Crypto-Shred 并撤销关联会话 |
| `POST` | `/v2/accounts/{accountId}/login` | 发起登录编排 |
| `POST` | `/v2/accounts/{accountId}/login/{attemptId}/challenge` | 提交验证码或登录冲突选择 |
| `POST` | `/v2/accounts/{accountId}/logout` | 撤销上游会话 |
| `POST` | `/v2/accounts/{accountId}/requests` | P0 缓冲式请求 |
| `POST` | `/v2/accounts/{accountId}/exchange` | P1 流式请求 |

`managed` 请求返回的会话状态必须显式区分 `active`、`challenge_required`、`expired`、`revoked` 和 `locked`。

### 10.3 管理接口

| 方法 | 路径 | 用途 |
| --- | --- | --- |
| `GET` | `/admin/v1/overview` | 节点、会话、QPS、错误率和存储健康状态 |
| `GET` | `/admin/v1/nodes` | 节点列表、池、RTT、容量和探测状态 |
| `POST` | `/admin/v1/nodes` | 预注册节点并生成一次性注册令牌 |
| `POST` | `/admin/v1/nodes/{nodeId}/drain` | 优雅排水 |
| `POST` | `/admin/v1/nodes/{nodeId}/revoke` | 立即吊销 |
| `GET` | `/admin/v1/target-policies` | 查看各 Pool 的当前策略版本与允许目标 |
| `PUT` | `/admin/v1/target-policies/{pool}` | 发布新版本 Target Policy，并下发到在线 Agent |
| `GET` | `/admin/v1/accounts` | 查询账号元数据，不含密码和 Cookie |
| `POST` | `/admin/v1/accounts/{accountId}/unlock` | 解除登录冷却 |
| `GET` | `/admin/v1/logs` | 查询最近脱敏日志 |
| `GET` | `/admin/v1/audit-events` | 查询持久化安全审计事件 |
| `GET` | `/admin/v1/logs/stream` | P1 SSE 实时日志 |
| `GET` | `/admin/ui/*` | P1 内嵌 Web 控制台 |

---

## 11. 凭据保险库与登录编排

### 11.1 信封加密

```go
type KeyWrapper interface {
    KeyID() string
    WrapDEK(ctx context.Context, plaintextDEK []byte, aad []byte) (wrappedDEK []byte, err error)
    UnwrapDEK(ctx context.Context, keyID string, wrappedDEK []byte, aad []byte) (plaintextDEK []byte, err error)
}
```

1. 每个账号生成独立 32 字节 DEK 和 12 字节 Nonce。
2. `AAD = tenantId | accountId | usernameHash | targetProfile | version`。
3. 密码通过 `AES-256-GCM(DEK, Nonce, password, AAD)` 加密。
4. DEK 由 `LocalAEADWrapper` 或 `VaultKMSWrapper` 包裹后落库。
5. 解密只发生在登录请求构造期间。登录请求发出后立即释放密码字节切片，不把密码放入 AccountSession 或 PreAuthContext。

### 11.2 登录和验证码流程

```mermaid
sequenceDiagram
    participant Client
    participant C as Controller
    participant A as Agent
    participant U as Upstream

    Client->>C: POST /v2/accounts/{id}/login
    C->>C: 选择 Agent 并绑定 AccountSession
    C->>A: execute_request GET 登录页（不携带密码）
    A->>U: GET 登录页
    U-->>A: HTML + Set-Cookie
    A-->>C: execute_response(buffered)
    C->>C: 更新 CookieJar，解析表单和隐藏字段
    alt 需要验证码
        C->>A: execute_request GET captcha
        A->>U: GET captcha
        U-->>A: image + Set-Cookie
        A-->>C: execute_response(buffered)
        C->>C: 保存 PreAuthContext，TTL 120s，不保存密码
        C-->>Client: challenge_required + imageBase64
        Client->>C: 提交验证码答案
    end
    C->>C: 解密密码并构造登录 POST
    C->>A: execute_request POST 登录表单
    A->>U: POST 登录表单
    U-->>A: 302 + Set-Cookie
    A-->>C: execute_response(metadata)
    C->>C: 更新 CookieJar，校验 Location
    loop 每个后续重定向，最多 10 跳
        C->>A: execute_request 单跳请求
        A->>U: 单次 HTTP 请求
        U-->>A: 响应
        A-->>C: execute_response
        C->>C: 更新 Cookie 并决定下一跳
    end
    C-->>Client: active
```

流程约束：

1. 同一账号同一时刻只允许一个有效 LoginAttempt。
2. Challenge 答案只能提交到创建它的 LoginAttempt。
3. PreAuthContext 过期后返回 `challenge_expired`，用户重新发起登录。
4. 登录失败、网络失败和验证码失败分开计数。
5. 任何日志、审计或错误响应都不得包含密码、完整 Cookie、登录正文或验证码答案。

---

## 12. 路由、健康与故障语义

### 12.1 路由决策

1. **粘性检查**：若会话已绑定 Agent，且节点 `online`、目标策略仍允许，优先使用该节点。
2. **硬过滤**：按 Pool、目标 Profile、Agent ACL 和最近探测结果过滤。
3. **健康评分**：在可用节点中按活跃流、RTT、错误率和容量水位选择。
4. **无可用节点**：返回 `503 node_unavailable`，不得绕过策略直连目标。

Controller 定期通过普通 `execute_request(responseMode="metadata")` 探测目标。Agent 只执行探测请求；Controller 记录成功、失败、延迟和连续失败次数，并更新节点对该目标的可用性。

### 12.2 故障语义

| 场景 | 请求类型 | 行为 |
| --- | --- | --- |
| 请求尚未发出，原节点离线 | `managed` GET/HEAD | 选择新节点，Singleflight 重登后执行 |
| 请求尚未发出，原节点离线 | `relay` 任意请求 | 不跨节点复制旧 Cookie，返回会话失效 |
| 请求已发往 Agent 后断线 | 非幂等请求 | 返回 `502 outcome_unknown` 和 `retryable=false` |
| 请求已发往 Agent 后断线 | GET/HEAD | 可按策略在新节点重试一次 |
| 上游返回登录页 3xx | `managed` / `hybrid` GET | 触发重登；遇到验证码则返回 `login_challenge_required` |
| 重定向超过 10 跳 | 任意请求 | 返回 `too_many_redirects`，记录目标与链路 |
| Agent 本地 ACL 拒绝 | 任意请求 | 返回 `target_denied`，Controller 不尝试其他未授权目标 |

Controller 必须区分 `not_sent`、`sent` 和 `outcome_unknown`。无法确认请求是否已被上游处理时，禁止自动重放非幂等请求。

---

## 13. 客户端改造与实施排期

### 13.1 客户端最小改造

```json
{
  "useCustomProxy": true,
  "proxyBaseUrl": "https://proxy-service.njust.store/",
  "proxyProtocol": "auto",
  "credentialMode": "relay",
  "preferredPool": "njust-campus",
  "allowManagedToRelayFallback": false
}
```

1. 旧客户端保持 `credentialMode: "relay"`，无需修改业务代码。
2. `hybrid` 客户端只替换登录页，完成设备注册、账号创建、托管登录，然后继续使用 v1 请求。
3. v2 客户端使用 `ManagedAccountClient`，统一处理 `requestId`、挑战、错误和凭据删除。

### 13.2 里程碑

| 阶段 | 核心目标 | 主要交付物 | 退出标准 |
| --- | --- | --- | --- |
| P0-M1 | WSS 单步执行与 v1 兼容 | 协议、TLS/WSS 双向认证、策略下发、Agent WSS、Controller registry/broker、Controller CookieJar、逐跳重定向、双端 ACL/SSRF、脱敏日志 | NAT Agent 上线；Agent 无入站端口；旧客户端通过；Agent 不保存 Cookie；重定向由 Controller 完成 |
| P0-M2 | 托管凭据与登录编排 | vault、auth、session、login、v2 API、验证码和 Singleflight | 数据库无明文密码；验证码闭环通过；并发过期请求只登录一次 |
| P0-M3 | 路由、故障与管理 API | 探测、粘性路由、Drain/Revoke、账号会话管理、审计和 Ring Buffer | 节点摘除、非幂等失败语义和撤销延迟达标 |
| P1 | 流式传输与控制台 | exchange、SSE、Range、内嵌 Web 控制台、实时日志 | 100 MiB 传输内存平稳；控制台无敏感字段泄露 |

---

## 14. 上线验收清单

### 14.1 架构边界

- [ ] Agent 收到 3xx 后只返回状态码和响应头，不访问 `Location`。
- [ ] 所有重定向和登录页解析都由 Controller 完成。
- [ ] Agent 进程和持久化目录中不存在业务 CookieJar。
- [ ] Controller 是 `Cookie`、`Set-Cookie`、`hasActiveLogin` 和登录状态的唯一权威。
- [ ] Agent 不监听公网或局域网端口，本地健康检查仅绑定回环地址。
- [ ] Agent 在收到有效 Target Policy 前拒绝任何执行请求。
- [ ] Controller 下发的策略不能突破 Agent 本地允许上限。
- [ ] 文档和运维说明明确 Agent 会瞬时看到 Cookie 与登录密码，Agent 不是保密边界。

### 14.2 流量与性能

- [ ] 每跳 3xx 使用 metadata 响应，不传输中间正文。
- [ ] 重定向各跳复用同一 WSS 物理连接和 Agent HTTP 连接池。
- [ ] 最终响应正文只从 Agent 传输到 Controller 一次。
- [ ] 超过 10 跳的链被中止并产生告警指标。
- [ ] 压测可观察重定向链长度、单跳耗时、Controller CPU 和 WSS 队列长度。

### 14.3 兼容与功能

- [ ] 旧 Flutter Web 客户端零配置完成登录和课表查询。
- [ ] v1 `followRedirects=false` 返回原 3xx 和 `Location`。
- [ ] v1 `followRedirects=true` 由 Controller 完成逐跳处理。
- [ ] `relay`、`hybrid`、`managed` 会话互不串号。
- [ ] managed 失败不会静默回退到 relay。

### 14.4 安全与故障

- [ ] 数据库转储、日志、审计和错误响应中扫描不到明文密码、Cookie、`Set-Cookie` 或登录正文。
- [ ] Controller 与 Agent 使用 TLS/WSS，无效证书、明文 `ws://` 和未知节点均被拒绝。
- [ ] 局域网扫描 Agent 主机时不存在可连接的代理或管理服务端口。
- [ ] 过期、版本不匹配或试图扩大本地权限的 Target Policy 被 Agent 拒绝。
- [ ] 验证码等待 45 秒后仍可由 Controller 的 PreAuthContext 完成登录。
- [ ] 已发出的非幂等请求遇断线返回 `outcome_unknown`，不会自动重放。
- [ ] 删除凭据后 5 秒内停止自动登录并撤销相关会话。
- [ ] Agent 本地 ACL 或 SSRF 校验拒绝时，Controller 不尝试绕过。

