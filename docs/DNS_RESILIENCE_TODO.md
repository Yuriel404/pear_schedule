# DNS 韧性改造 TODO（第一期已实现）

> **2026-10-01 实现记录**（`lib/services/network_dns*.dart`、
> `network_socket_factory_io.dart`）：
> - `network_dns.dart`：纯逻辑层——`DnsAnswer` / `DnsResolution` / `NetworkDnsConfig` /
>   `parseDnsJsonAnswers`（RFC 8427 DNS JSON）/ `orderAddresses`（择优排序）。
> - **DoH 缓存策略**（2026-10-03）：DoH 结果缓存取「响应 TTL 与 `dohCacheSeconds`
>   的较小值」，默认上限 60s；`dohCacheSeconds: 0` = 完全不缓存。真正的兜底是
>   **失败即失效**——连接失败立刻作废缓存并重新解析，所以换 IP 的实际影响只有
>   一次请求，缓存只是省一次解析延迟。
> - `network_dns_io.dart`：`IoDnsResolver`——系统解析与 DoH 二选一优先、失败自动降级、
>   按 TTL 缓存、**失败即失效**（连接失败立刻作废缓存，服务器换 IP 可自愈）、
>   IP 熔断与耗时统计、`runtime_config.json` 的 `network` 段配置。
> - `network_socket_factory_io.dart`：多 IP 竞速（RFC 8305 间隔 250ms）、per-IP 独立
>   超时、失败熔断；只把获胜的 `ConnectionTask` 交回 `HttpClient`
>   （`ConnectionTask` 是 final class，不能自己实现）。
> - 接入点：`NjustSession` 的默认 `HttpClient` 设置 `connectionFactory`；
>   HTTP 报文与 TLS（SNI + 严格证书校验）仍由 dart:io 负责，**没有自建 HTTP 层**。
> - **前台开关已接（2026-10-03）**：设置页新增「网络」分组，两个开关
>   「优先使用加密 DNS（DoH）」「使用 IPv6」；`SettingsRepository` 负责持久化
>   （`network_prefer_doh` / `network_ipv6_enabled`），在 `restore()` 与 setter 里
>   通过 `network_dns_settings.dart`（平台化：io 生效、Web 空实现）把偏好写进
>   **共享解析器**（`IoDnsResolver` 单例，不能各自 new）。赋 config 会清空解析
>   缓存，所以切换后下一次请求立即按新偏好解析。

背景：用户环境容易遇到 DNS 问题（解析超时 / 被劫持），以及多 IP 服务器
个别 IP 超时拖垮请求。2026-09-28 已商讨方案，结论记录如下，动手前先读完
本文档。

## 现状与前提

- 应用全部网络走 `dart:io` 的 `HttpClient`（封装在 `NjustSession`），
  域名解析只能走系统 DNS（getaddrinfo）；`dart:io` 没有「指定 DNS 服务器
  查询」的 API。
- 域名两类：学校教务（bkjw / ids / ehall2 / yjs.njust.edu.cn，均为公网
  域名）、自有（course-cdn.njust.store、proxy-service.njust.store）。
- Web 端走 proxy-service 代理，DNS 由服务器侧完成，不受本机 DNS 影响；
  本改造只影响移动 / 桌面直连。
- 现有坑：`dart:io` 连接域名时会遍历 DNS 的多个地址，但没有 per-IP 超时
  （整体 connectionTimeout 共享，一个黑洞 IP 拖死全部），且不记仇（下次
  请求又从坏 IP 开始）。

## 已定的方案取舍

| 方案 | 结论 |
| --- | --- |
| 应用内 DoH 解析（阿里 223.5.5.5 / DNSPod doh.pub，JSON API） | **已做**（`preferDoh` 可设为首选，默认系统优先、DoH 兜底） |
| 「使用 IPv6」开关（默认开；关=仅 IPv4，解决个别用户 v6 半通） | **做**（第一期，依赖 connectionFactory 接入点） |
| 多 IP Happy Eyeballs 竞速 + per-IP 超时 + 失败熔断（RFC 8305 风格） | **做**（第一期，不依赖 DoH） |
| Android「私人 DNS」用户侧指引（dns.alidns.com / dot.pub） | **做**（零代码，可先行） |
| 应用内 DoT（853 + 自实现二进制报文） | 不做（Dart 无成熟库，成本高收益同 DoH） |
| 明文 UDP 指定 DNS 服务器（RawDatagramSocket 手写报文） | **不做**（明文 53 正是劫持重灾区）。2026-10-01 重新确认：即便存在「直接查校内 DNS 拿内网 IP」的诉求也放弃——自实现二进制报文（事务 ID、压缩指针、TC 回退）成本高，而校内场景系统解析本就返回内网 IP，收益不成立。解析来源固定为：系统解析 → DoH 兜底 |
| 移动端默认走代理 | 不做（代理是新单点，仅作为既有可选项） |

## 任务清单

### 第一期：多 IP 竞速 + 熔断（不依赖 DoH）

- [ ] `DnsResolver` 服务：域名 → `List<InternetAddress>`。
  - 系统解析（`InternetAddress.lookup`）优先，失败/超时（约 2s）再考虑 DoH。
  - 结果按 DNS TTL 缓存（内存即可）。
- [ ] `HttpClient.connectionFactory` 自定义工厂接入 `NjustSession`：
  - 取 IP 列表，剔除熔断中的 IP；
  - 竞速：首选 IP 立即连，约 250ms 未成功并行发起下一个（RFC 8305 间隔），
    先完成者胜，其余 `ConnectionTask.cancel()`；
  - 每 IP 的 TCP+TLS 握手独立计时（约 5s），不再共享整体超时。
- [ ] TLS 关键点：裸 TCP 连 IP 后用 `SecureSocket.secure(rawSocket,
  host: 域名, ...)` 升级 —— `host` 负责 SNI 与证书校验，证书链验证保持
  严格（禁用 onBadCertificate 跳过）。真机先验证一次该 API 行为。
- [ ] 「使用 IPv6」开关（默认开启）：关闭后解析只取 A 记录、连接跳过
  全部 IPv6 地址（`InternetAddress.lookup(host, type: IPv4)` 或按
  `address.type` 过滤 IP 列表）。背景：个别用户网络 IPv6 半通（宣告了
  v6 但无出口 / MTU 问题），RFC 8305 竞速能兜住大头，手动关闭提供确定性；
  该开关依赖本条的 connectionFactory 接入点，无法独立实现。放进未来的
  「网络」设置分组（与 DoH 源、超时参数并列）。
- [ ] IP 熔断表（内存，域名+IP 维度）：连接失败/超时记 30~60s 冷却，
  期间跳过，冷却后自动恢复探测；与 network_retry 协同（重试时天然换 IP）。
- [ ] 诊断日志：记录「解析来源（系统/DoH）、选中 IP、切换原因」，与
  `DiagnosticLog` 现有格式一致。
- [ ] 参数配置化：DoH 源、各项超时放进 `assets/runtime_config.json`。

### 第二期：DoH 兜底解析

- [ ] DoH JSON API 客户端：阿里 `https://223.5.5.5/resolve` 与 DNSPod
  `https://doh.pub/dns-query?accept=application/dns-json` 双源降级。
- [ ] 触发条件：系统解析失败或超时才走 DoH（校园网解析到内网 IP 的场景
  优先级更高，不要抢跑）。
- [ ] DoH 返回的 IP 列表走同一套竞速 + 熔断。

### 用户侧急救（可随时做，零代码）

- [ ] 诊断页 / FAQ 增加指引：Android 设置 → 网络 → 私人 DNS 填
  `dns.alidns.com` 或 `dot.pub`（系统级 DoT，防劫持防污染）。

### 服务端（可选，另行评估）

- [ ] 自有域名（course-cdn / proxy-service）服务端健康检查、及时摘除坏
  IP，或换 anycast 型 CDN（客户端竞速只是兜底）。

## 待确认（动手前问清楚）

1. DNS 问题集中在哪类域名（教务 / 自有 CDN）？表现是解析超时还是解析到
   错误 IP？
2. 发生网络：家用宽带 / 流量 / 校园网？
3. 平台优先级（Android / iOS / 桌面；Web 走代理不受影响）。

## 验收标准

- 单个 IP 黑洞时，请求在 per-IP 超时内自动切换到健康 IP，不再整体卡死。
- 解析被污染 / 失败时，DoH 兜底能拿到正确 IP 并正常建连（证书校验仍严格）。
- 诊断日志能回答：解析用了哪个来源、连接用了哪个 IP、为什么切换。
- 业务层（登录、课表、Cookie、重试语义）零改动；Web 端不受影响。
