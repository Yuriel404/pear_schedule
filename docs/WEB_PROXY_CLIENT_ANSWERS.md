# 客户端答复：Proxy 接口对接问题单

> 对应 `CLIENT_QUESTIONS.md`。以下结论均以本仓库代码为依据，附文件与行号，便于你们复核。
> 客户端实现：`lib/services/njust_session_web.dart`（Web 端唯一出站通道）、
> `lib/services/web_network_options.dart`（代理开关）、`lib/services/njust_jwc_service.dart`（业务请求编排）。

## 结论速览

| # | 一句话结论 |
|---|---|
| **Q1** | 我们**读** `reasonPhrase`，但**只用于诊断日志展示**，不参与任何判断。**请保持 `"OK"`，不要改回 `"200 OK"`**（原因见下，带码会让我们显示成「200 OK 200 OK」）。 |
| **Q2** | **不会**造成双层缓存：该响应头根本到不了浏览器（它是 JSON 信封里的字段，不是真实 HTTP 响应头）。可以放心写。 |
| **⚠️ 新增** | 我们发现一个你们没问、但**风险更高**的问题：**按 URL 缓存课表会导致跨用户串数据**——课表 URL 不含任何用户标识。请务必先确认缓存键包含会话维度，详见文末「我们的额外发现」。 |
| **Q3** | 我们实际发出的字段形式见第 3 节，你们表格已覆盖，无遗漏。 |
| **Q4** | 业务请求 URL **不带 fragment**。但有一个例外来源：研究生入口 URL 是**从上游页面 JS 里解析**出来的，建议你们改成「自动剥离 `#` 之后的部分」而不是直接拒绝。 |
| **Q5** | 大多数请求期望服务端跟随；**但登录与研究生入口的少数请求显式传 `followRedirects: false`，必须能从响应里读到 `Location`**——请不要「优化」成强制跟随。跨域拦截可以接受。 |
| **Q6** | 我们**不会**发 `Cookie` 请求头，也**不需要** `X-Upstream-Cookie`。你们的设计我们完全认同。 |
| **Q7** | 逐字符 URL 清单见第 7 节：建议只缓存 4 条（课表 / 教学周历 / 教师名单 / 课程查询筛选页），且**必须按会话分桶**。 |
| **Q8** | 使用模式与请求量估算见第 8 节；另外报告两个我们自己的实现问题（无条件 reset、并发重复 reset），影响你们的会话模型。 |

---

## Q1. `reasonPhrase`：读，但只用于展示；**期望值就是 `"OK"`**

**事实（客户端代码路径）**：

1. `lib/services/njust_session_web.dart:160` 读出字段 →
2. `:169-174` 塞进重建的 `http.Response(..., reasonPhrase: reasonPhrase)` →
3. `:204` 写入诊断日志 `DiagnosticEntry.reasonPhrase` →
4. `lib/services/diagnostic_log.dart:109-114` 的 `statusLine`：

```dart
String get statusLine {
  final code = statusCode;
  if (code == null) return '无响应';
  final reason = reasonPhrase?.trim() ?? '';
  return reason.isEmpty ? '$code' : '$code $reason';   // ← 注意这里是「码 + 空格 + 短语」
}
```

**结论**：对应你们选项里的 **(b) 只用于日志/调试展示**，不参与任何逻辑判断（全库没有 `startsWith` / 字符串比较 / 正则匹配 `reasonPhrase` 的地方）。

**⚠️ 反向提醒（很重要）**：正因为我们是 `'$code $reason'` 拼接，**旧 Go 版返回 `"200 OK"` 会让我们的诊断日志显示成 `200 OK 200 OK`**。你们按需求文档实现的 `"OK"` 才是对的。

所以：**不要为兼容改回 `"200 OK"`**。Q1 对你们来说**不需要改任何代码**。
（附带：直连模式下这个字段来自浏览器，可能是空串；我们对空串已容错，只显示数字。）

---

## Q2. `cache-control`：不会双层缓存，因为浏览器看不到它

**为什么**：Web 端的一次业务请求，浏览器层面只发生**一个** HTTP 请求：

```
POST https://proxy-service.njust.store/__proxy__/request   ← 浏览器真实发出的唯一请求
     body: { method, url, headers, bodyBase64, followRedirects }
→ 响应 body 里的 statusCode / headers / bodyBase64
→ Dart 在内存里重建一个 http.Response 对象交给上层          ← 目标站的响应「头」在这里
```

`cache-control` 是**这个 JSON body 里的一个字段**（`lib/services/njust_session_web.dart:161-165` 被读进 `http.Response.headers`），
浏览器和 Dart `http` 包都不会拿它当 HTTP 缓存指令。**目标站的响应不是浏览器收到的 HTTP 响应**，
所以不存在「浏览器按 max-age 再缓存一层」。

**其它两点**：

- 我们是**原样透传**信封里的 `headers`（`:161-165` 逐个 key/value 装进 `http.Response`），不解析、不丢弃。
- 我们**不依赖** `cache-control` 原值，对上游返回 `no-store` 也没有特殊分支。全仓库唯一涉及 `Cache-Control` 语义的是图片 CDN 缓存（`lib/services/cached_image_store.dart`），与教务代理无关。

**建议**：保留该头，纯当观测用即可，对我们零影响。
（若你们想彻底消除疑虑，写成自定义头如 `x-proxy-cache` 也行，但**没必要**。）

---

## Q3. 请求字段的「空值」写法：你们的表已完整覆盖

我们**实际发出**的形式（`lib/services/njust_session_web.dart:141-151`）：

| 字段 | 我们的实际行为 | 说明 |
|---|---|---|
| `method` | 恒为**大写** `"GET"` / `"POST"` | 不会出现小写 |
| `url` | `Uri.toString()`，绝对地址，恒 `https://`，无 fragment | 见 Q4 |
| `headers` | **恒为对象**，最少是 `{}`，**从不传 `null`** | 来自各调用点的 `_buildHeaders` |
| `bodyBase64` | GET → `null`；POST → base64 字符串 | **注意：POST 空 body 时会传 `""`**（`base64Encode(utf8.encode('')) == ''`），见 `:148` |
| `followRedirects` | **恒显式传 bool**，不依赖缺省 | 见 Q5 |

**额外补充（你们可能想知道的）**：

- 信封请求本身的头**只有** `Content-Type: application/json`（`:143`），其余是浏览器自动附加的（`Origin`、`Cookie` 等）。
- 信封请求带凭据：`BrowserClient()..withCredentials = true`（`:15`），所以要靠你们回显 `Origin` + `Allow-Credentials: true` 才能过（你们已实现）。
- 代理模式下我们对 `headers` **不做浏览器托管头剔除**（那是直连路径 `_sendDirect` 的逻辑，`:216-232`）。也就是说，如果某个调用点塞了 `Referer` / `User-Agent` 等，会原样进信封 —— 你们的请求头白名单正好起到过滤作用，我们**不需要**你们放宽。

---

## Q4. URL 不会带 fragment；但有一处「从页面解析 URL」的路径请留意

**结论**：业务请求的 URL **不会出现 `#`**。

- 逐条核对全部硬编码 URL（`njust_jwc_service.dart:57-88` 等），只有 4 处含 `#`，**全部不进入请求行**：
  - `https://ehall2.njust.edu.cn/default/index.html#/`（`:1942-1943`）
    仅作为 ① `getPageView` 的 **query 参数**（被 `Uri.encodeQueryComponent` 编码为 `%23%2F`，`:1963`）② **`Referer` 头值**（`:1968`）；请求行里没有 `#`。
  - 其余 3 处（`lib/models/ehall2_personal_data.dart`、`lib/services/ids_login_failure_hint.dart`）只用于**系统浏览器打开**，不经代理。
- 其余 `#` 全是 CSS/HTML 选择器，与 URL 无关。

**但有一处值得你们加固**：研究生入口 URL 是**从上游页面内嵌 JS 里正则解析**出来的：

```
GET https://yjs.njust.edu.cn/Gstudent/leftmenu.aspx?UID=<学号>
→ 正则 _findGraduateMenuAbsoluteUrl 解析 var nodes=[{name:'学期课表信息查询', url:'...'}]
→ Uri.parse(baseBase).resolve(relativeUrl) → 再 GET
```
（`njust_jwc_service.dart:2562-2591`、`:2417`、`:2474`）

这是**唯一**「从上游页面取 URL 再请求」的路径。当前契约上不含 `#`，但上游页面改版不受我们控制。

**建议**：把含 fragment 的 URL 从「拒绝」改为「**自动剥离 `#` 之后的部分**」。理由：`#` 之后本来就不该发给服务器，剥离是语义上更安全的选择；拒绝会让这条解析路径在页面改版时静默失效，排查成本高（现象是「研究生端某个功能点不动」）。若你们坚持拒绝，也请把错误文案里带上完整 URL，方便我们定位。

---

## Q5. 重定向：大多期望服务端跟随，**但登录链必须能看到 3xx + Location**

1. **是的**，绝大多数请求期望服务端跟随到最终响应。
2. **但有明确的例外**，这些请求我们**显式传 `followRedirects: false`**，然后自己读 `Location` 逐跳决策：

| 场景 | 代码位置 | 行为 |
|---|---|---|
| IDS 统一认证登录提交 | `njust_jwc_service.dart:2112`（提交时 `followRedirects: false`）、`_followRedirectsChain:2190-2211` | 自己读 `response.headers['location']` 逐跳跟随（最多 15 跳），**每一跳都要判断是否已到达目标页**（`Top1_divLoginName` / `学生个人中心` / `网上办事服务大厅`） |
| 本科 SSO 入口 | `:2143-2152`（`indexsso.jsp` + 跟随跳转链） | 同上 |
| 研究生服务跳转 | `_enterGraduateServiceUrl:2387-2406` | 循环读 `location` 跟随（最多 8 跳） |

   **请务必保留「`followRedirects: false` 时原样返回 3xx + `Location`」的能力**——你们文档里透传 `location` 的设计是对的，我们依赖它。如果哪天改成「永远在服务端跟到底」，登录会直接失败（我们会拿不到票据消费的中间跳转）。
3. **跨域跳转拦截可以接受**。我们出站域名只有这 4 个，且全部是子域：`bkjw.njust.edu.cn` / `ids.njust.edu.cn` / `ehall2.njust.edu.cn` / `yjs.njust.edu.cn`（你们的 `*.njust.edu.cn` 后缀白名单刚好覆盖，**不含裸域**对我们没影响）。
   唯一请求：拦截时**错误文案带上 host**（你们已有 `当前代理不允许访问目标地址：<host>`），我们据此能直接看出是白名单问题。

---

## Q6. Cookie：我们不会发，也认同你们的模型

- **不会**在 `headers` 里放 `Cookie`：全仓库没有任何 `headers['Cookie'] = ...`。io 端用 `SessionCookieJar` 通过 `HttpClientRequest.cookies` 注入（不是手工头）；Web 端**连浏览器托管的 `cookie` 头都会主动剔除**（直连路径 `njust_session_web.dart:216-232` 的 `browserManagedHeaders`）。
- 我们**不需要** `X-Upstream-Cookie`。业务侧没有需要携带的上游业务 Cookie（教务登录态完全由你们 Worker 的 CookieJar 承担）。
- 我们的 **`withCredentials = true`** 只用于携带**你们下发的代理会话 Cookie**（`njust_schedule_proxy_session`），语义与你们的设计一致。
- 你们列出的三个理由（泄漏内部凭证 / 两套 Cookie 打架 / 破坏安全契约）我们都认同，尤其是「一个会话只能有一个权威 CookieJar」——这正是我们 Web 端**不落盘会话**（`exportSessionCookies() => const []`，`:26-29`）的原因：Web 端登录态的权威副本只在你们那边。
- `Set-Cookie` 不回传对我们**没有影响**（我们不依赖它）。

---

## Q7. 可缓存 URL 清单（逐字符）

**先重申一个前提（见文末风险）**：下面这些 URL **对所有学生完全相同**，而响应体是**该学生自己的数据**。所以缓存键**必须包含会话/用户维度**，否则会串数据。

### 建议缓存

| 用途 | 方法 | 完整 URL（逐字符） | 说明 |
|---|---|---|---|
| 课表（默认学期） | GET | `https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL` | 就是你们已配的那条。**切换学期走 POST 到同一路径**（body 里 `xnxq01id=<学期>`），因此不需要为学期另配 URL |
| 教学周历（校历） | GET | `https://bkjw.njust.edu.cn/njlgdx/jxzl/jxzl_query?Ves632DSdyV=NEW_XSD_WDZM` | 一学期变一次。切学期同样是 POST 到该路径 |
| 教师名单（蹭课查询用） | GET | `https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_teacher` | 全校教师 + 院系对照，数据量大（本地缓存约 170KB），变化以学期/学年计，缓存收益最高 |
| 课程查询筛选页 | GET | `https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_kc` | 只是院系 / 课程属性下拉，几乎不变 |

> 注：「学期起止日期」没有单独接口——我们从**教学周历**页解析，另有云端校历 JSON 走 CDN（`course-cdn.njust.store`，**不经过你们的代理**）。

### 明确**不要**缓存

| 用途 | 方法 | URL | 原因 |
|---|---|---|---|
| 成绩 | POST | `https://bkjw.njust.edu.cn/njlgdx/kscj/cjcx_list`（body `xsfs=max`） | 成绩类，按你们规则不缓存 |
| 四六级成绩 | GET | `https://bkjw.njust.edu.cn/njlgdx/kscj/djkscj_list` | 虽然是 GET，但同属成绩类，**建议一并排除** |
| 考试安排 | POST | `https://bkjw.njust.edu.cn/njlgdx/xsks/xsksap_list`（body `xnxqid=<学期>`） | 实时性关键 |
| 空闲教室 | POST | `https://bkjw.njust.edu.cn/njlgdx/kbxx/jsjy_query2`（body 含校区/周次/星期等） | 实时性关键 |
| 教师课表（蹭课结果） | GET | `https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_teacher_ifr?xnxqh=<学期>&jg0101id=<教师号>&pageIndex=<页码>` | 查询组合多、命中率低；且属「按需查询」的实时数据，缓存收益不足以抵消失效风险 |

> 至于学期切换的 POST 变体（`xskb_list.do?...&xnxq01id=<学期>`、`jxzl_query?...&xnxq01id=<学期>`）：如果你们的规则只缓存 GET，天然不会命中，无需特别处理。

---

## Q8. 使用模式

### 8.1 多标签页：**会**，且共享同一个代理会话

- Web 端是单页应用，用户很可能开多个标签。
- 同一浏览器的标签页**共享 `njust_schedule_proxy_session` Cookie** → 在你们那边就是**一个代理会话**。
- 含义：`max_sessions` 应按**浏览器**而不是标签页估算；另外注意**标签页之间会互相影响**（见 8.4 的问题 1）。

### 8.2 手机 + 电脑：只有 Web 端走代理

- Android / iOS / Windows / macOS / Linux 客户端用 `dart:io` **直连**学校域名（没有 CORS 问题），**完全不走代理**。
- 走代理的只有 Web 构建。手机浏览器 + 电脑浏览器 = **两个浏览器会话 → 两个代理会话**；手机 App + 电脑 Web = 只有 1 个代理会话。

### 8.3 手动刷新入口与典型请求量

手动刷新入口有 8 处（课表页下拉、个人页「重新同步课表与成绩」、切换学期、设置页「同步开学日期」、成绩页同步教师、空闲教室查询、课程查询、教师课表查询）。

典型请求数（按代码路径估算）：

| 场景 | 教务请求次数 | 说明 |
|---|---|---|
| **冷启动（Web，必须完整 IDS 登录）** | **约 9~15 次** | 登录页 1 + 验证码探测 1 +（可能）取验证码 1 + 登录提交 1 + **跳转链 N 次** + SSo 入口 1 + 跳转链 M 次 + 课表 1 + 考试 1 + 成绩 1 + 四六级 1；**跳转链长度是主要变量** |
| 已登录、切到课表页（有本地缓存） | **0 次** | 读 localStorage |
| 课表页下拉刷新 | 约 **4 次** | 课表 GET + 考试 POST + 成绩 POST + 四六级 GET（并发） |
| 切换学期 | **3 次** | 课表 GET（读表单）+ 课表 POST（提交）+ 考试 POST |

> 关于「缓存收益」：用户**很少**主动下拉刷新（一次刷新就是 4 个请求且含 2 个 POST），但**切换学期**这个动作虽然低频，却会出现相同 URL 的连续请求 —— 对 GET 的那一条（课表/周历）缓存是有意义的。

### 8.4 并发与 `max_sessions`

- 客户端**基本是串行**发请求，但**冷启动时会并发 2~3 个**（考试 / 成绩 / 四六级补拉，见 `session_actions.dart`）。若你们有按会话限流，请注意这一点。
- `max_sessions = 256` 是否够：**我们无法从代码推断**（取决于线上 Web 用户规模与同时段活跃度）。可以给一个计费口径：**每个浏览器会话占 1 个**，同一用户多标签不额外占用；是否有必要上调请以你们的线上观测为准。
- 你们的**空闲 2 小时**模型对我们没问题：Web 端本来就不落盘会话，用户隔夜回来重登属预期。

---

## 我们的额外发现（两条，建议你们一起评估）

### ⚠️ 1. 按 URL 缓存课表会**跨用户串数据**（最高优先级）

缓存判据里写的「用户会不会因为信息滞后而受损」是对的，但漏了一个更硬的前提：**缓存键必须能区分用户**。

课表请求 URL 是 `.../xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL` ——**不含学号、不含会话标识，对所有学生完全一样**，而响应体是**该学生自己的课表**。

如果 Worker 侧按「method + url（+ body）」做缓存键：

- 学生 A 请求 → 命中并向 NJUST 取到 A 的课表 → 写入缓存；
- 学生 B 请求同一个 URL → **缓存命中，直接拿到 A 的课表**。

这既是数据串号（体验事故），也是个人信息泄露（A 的课表 + 姓名等信息展示给 B）。

**建议**：缓存键至少包含 **`proxy_session`（或该会话对应的上游身份）**，
即 `key = (sessionId, method, url, bodyHash)`；并且**绝不跨会话共享**。
如果你们的实现目前是「按 URL 全局共享」，请先按这个改，再启用缓存；
`教师名单` / `课程查询筛选页` 这两条是**非个性化**的页面，可以全局共享 —— 但课表、周历**不行**（周历页同样含登录态与个人信息）。

### 2. 关于 `reasonPhrase` 与 `cache-control` 的一条共同结论

这两个字段对我们都**不承载逻辑**：前者只进诊断日志，后者我们根本不读。
所以你们在这两个字段上的任何实现选择（只要有值、或干脆不写）都不会破坏兼容性 —— 可以放心按你们的设计走。

---

## 我们这边的两个问题（**已修复**，同步告知）

### 问题 1：客户端首次请求**无条件** `reset: true`，会清掉本可复用的登录态

`lib/services/njust_session_web.dart:239-256`：

```dart
Future<void> _ensureProxySession() async {
  if (_didInitializeProxySession) return;
  ...
  final response = await _client.post(proxySessionUri,
      body: jsonEncode({'reset': true}));   // ← 无条件 reset
  ...
}
```

浏览器刷新页面后，`njust_schedule_proxy_session` 仍由浏览器带着，你们 Worker 侧的 `JSESSIONID` 很可能**还是好的**；
但客户端第一个请求就 `reset: true`，把上游登录态清掉了 —— 于是**每次刷新都必须重新完整登录**（表现为 Web 端体验变差、也增加了你们侧的请求量）。

**已修复**（`lib/services/njust_session_web.dart`）：首次初始化改为 `reset: false`（仅创建 / 续期会话）；
只有「退出登录 / 会话失效」（`NjustJwcService.clearSession`）才会经
`NjustSession.requestProxySessionReset()` 把**下一次**初始化标记为 `reset: true`，
因此换号时仍能真正丢掉上一个账号的上游登录态。
仍建议你们在 `/session` 侧对 `reset: true` 加一条「同会话短时间重复 reset 幂等」的保护，作为双保险。

> 补充一个我们尚未处理的点：Web 端**不落盘会话**（`exportSessionCookies()` 恒为空），所以即使代理侧
> 登录态还在，客户端冷启动仍会走完整 IDS 登录流程 —— 这次修复省掉的是「对方的会话重建」，
> 并没有省掉我们自己的登录往返。要真正省掉，需要客户端先读 `/session` 的 `hasActiveLogin`
> 决定是否跳过登录，这属于下一步优化。

### 问题 2：`_ensureProxySession` 没有并发去重，冷启动可能连发多次 `reset`

`_didInitializeProxySession` 是在 `await` **之后**才置 true，而冷启动会并发 2~3 个请求，
因此它们可能都看到 `false`，**各发一次 `POST /session {reset: true}`**。
在你们的新架构里每次 reset 都会清空 Worker 的 CookieJar，重复 reset 会放大登录态丢失的概率。

**已修复**（`lib/services/njust_session_web.dart`）：`_ensureProxySession()` 改为返回一个共享的
in-flight `Future<void>` —— 成功后才把 `_didInitializeProxySession` 置 true；失败时清空句柄
（下次请求重试）并补一条诊断日志。冷启动并发只会发出**一次** `POST /session`。

---

## 附：出站域名与请求头（供你们核对日志/白名单）

- **出站域名**：`bkjw.njust.edu.cn`、`ids.njust.edu.cn`、`ehall2.njust.edu.cn`、`yjs.njust.edu.cn`
  （全部匹配你们的 `*.njust.edu.cn`；我们不请求裸域，也不请求 IP 形式的目标）。
- **我们会放进信封的请求头**：来自各调用点，实际出现的是
  `Content-Type`、`Accept`、`Accept-Language`、`User-Agent`、`Referer`
  （与你们白名单一致；即使我们多塞，你们丢弃即可）。
- **我们不设置的**：`Cookie`、`Set-Cookie`（后者天然不会有）、`X-Proxy-Token`
  （你们文档提到 CF 版可选 Token，**我们未实现，开启会让所有请求失败**，请勿在未同步的情况下开启）。
- **代理地址来源**：`assets/runtime_config.json` 的 `proxyBaseUrl`
  （当前 `https://proxy-service.njust.store/`），端点即 `<base>/__proxy__/session` 与 `<base>/__proxy__/request`。
- **开关**：编译期 `--dart-define=WEB_USE_PROXY=false` 可临时直连（仅供诊断，直连会撞 CORS）；默认**走代理**。
