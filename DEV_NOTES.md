# 开发说明（DEV NOTES）

> **面向开发 / 维护的记录，不面向用户。**
>
> App 内「软件日志」与 GitHub Release 页展示的都是 [`RELEASE_NOTES.md`](RELEASE_NOTES.md)
> ——那里**只写用户可见的已发布特性**（新增 / 优化 / 修复 + 安装说明）。凡是"用户看不
> 见、只与工程实现有关"的内容（方案取舍与回退、目录与脚本调整、CI、构建细节等）一律
> 记到本文件，不要混进 RELEASE_NOTES。
>
> 对应关系：
>
> | 文件 | 受众 | 去向 |
> | --- | --- | --- |
> | `RELEASE_NOTES.md` | 用户 | App 内「软件日志」全文、GitHub Release 说明 |
> | `DEV_NOTES.md`（本文件） | 开发者 / 维护者 | 仅仓库内，不出现在 App 与发布页 |

---

# v1.1.8

## 工程与目录

- **DNS 韧性改造整体放弃并回退（非用户可见变化）**：本版开发期间曾尝试多 IP 竞速 /
  熔断 / DoH 可选优先 / IPv6 开关（含设置页「网络」分组），实测暴露 Dart 平台硬限制
  ——一旦设置 `HttpClient.connectionFactory`，`HttpClient` 便不再做 TLS 升级（曾导致
  登录报「400 plain HTTP sent to HTTPS port」），且 `ConnectionTask` 为 final class，
  https 永远无法自选 IP。评估自建 HTTP 层与 CONNECT 隧道代理两条替代路后决定**整体
  移除、回退原生 `HttpClient`**：`network_dns*.dart` / `network_socket_factory_io.dart`
  / 设置项与「网络」分组均已删除，结论记录在 `docs/DNS_RESILIENCE_TODO.md`。**最终网络
  层与 v1.1.7 一致**，对用户没有网络行为变化，因此不写进 RELEASE_NOTES。
- 附属项目归入 `subprojects/`，发布输入入库 `release/`；任务稿归位 `docs/`。

## 发布 / 构建

- **`release/package_info.json` 的 sha256 由工具自动写入**：`tool/release.dart` 构建出
  APK 后计算 SHA-256，写进版本指针源副本（`version` / `versionCode` / `sha256`，保留
  `notes`）并回读校验；本地与 CI 同一套逻辑，不再手写、也不在 CI 里另写脚本（CI 只做
  独立对账）。`--no-package-info` 可关闭。指针**不写 `downloadUrl`**：地址由 App 内置
  模板按版本名拼接，确有特例时再手工加。
- **versionCode 规则**：**同一个 versionCode 不得分配给两个不同版本**（脚本分配前查
  历史，撞号直接失败）；编号本身**允许跳号**。此前文档里"必须逐次递增 / 不跳号"的表述
  已改。
- **App 内发布说明的生成**：`tool/gen_release_notes.dart` 把 `RELEASE_NOTES.md` 内联
  成 `lib/data/release_notes.dart`（已入库）；`tool/release.dart` 构建前自动调用。
  改了 RELEASE_NOTES 后本地也可单独 `dart run tool/gen_release_notes.dart` 刷新。
- **`release.yml`**：打 `v*` 标签即自动构建（arm64-only）并创建 GitHub Release，Release
  说明取 `RELEASE_NOTES.md`；新增"核对 package_info.json 的 SHA-256 与产物一致"这一步。

## 发布说明文件的维护

- v1.1.4 及更早版本的发布说明原先只在 App 内维护，现已补录进 `RELEASE_NOTES.md`
  （旧条目保持原样，未改写），使其成为**用户可见内容的唯一来源**。

## 数据收集与隐私（约定）

- **默认关闭、必须显式授权**：存档键 `data_collection_enabled`（默认 false）决定 Clarity 与
  Firebase 是否工作；`data_collection_asked` 只记录「问没问过」，两者分开，所以点过
  「暂不开启」的用户不会被反复弹窗。首次询问挂在启动流程（`root_page`），**独立于使用协议
  弹窗**——已同意过协议的老用户不会重走协议分支，必须单独触发，否则他们永远看不到询问。
- **遥测接入点**：`lib/app/telemetry_gate.dart`（Web 等平台空实现）与
  `telemetry_gate_io.dart`（Android / iOS 真实实现），取代原先的 `clarity_wrapper*`、
  `firebase_bootstrap*`。未授权时 **Clarity 连初始化都不发生**（不创建 `ClarityWidget`），
  授权后动态插入，撤销时 `Clarity.pause()`。
- **踩坑：不要移除 `FirebaseInitProvider`**。曾用 `tools:node="remove"` 想做到「未授权连
  初始化都没有」，结果采集反而回到默认开启——采集开关是 FirebaseApp 初始化时读取并生效的，
  FirebaseApp 不存在时 Analytics 退回默认 `true`（实测 VERBOSE 日志
  `App measurement collection enabled`）。
- **踩坑：manifest 的采集开关不足以关掉 Analytics**。`firebase_analytics_collection_enabled`、
  `firebase_crashlytics_collection_enabled`、`firebase_data_collection_default_enabled`
  三条全设 false 之后，FA 日志依旧 `collection enabled`。**唯一可验证的关闭方式是 Dart 侧
  显式调用** `setAnalyticsCollectionEnabled(false)` / `setCrashlyticsCollectionEnabled(false)`
  （`telemetry_gate_io.dart` 的 `_setCollectionEnabled`）。三条 meta-data 仍然保留，作为
  声明式保险。验证方法：读
  `shared_prefs/com.google.android.gms.measurement.prefs.xml` 的 `measurement_enabled=false`
  与 `shared_prefs/com.google.firebase.crashlytics.xml` 的 `firebase_crashlytics_collection_enabled=false`。
- **已知窗口**：原生 SDK 在 Dart 之前就会初始化（`FirebaseInitProvider` → 插件注册），
  Dart 侧的关闭动作约在启动后 1~2 秒执行；这段窗口内 Analytics 可能记录本地事件，但
  `measurement_enabled=false` 使其不会上传。要彻底消除得在原生 Activity 里提前关闭，
  当前未做（收益小、且要引入原生代码）。
- **隐私政策**：外链 `https://m.njust.store/privacy.html`，常量在
  `lib/widgets/data_collection_consent.dart`，设置页「隐私 → 隐私政策」用系统浏览器打开。
  同一张卡片还提供一个**显式的「关闭数据收集」按钮**：开关之外再给一个一眼能找到的撤回入口。
- **文案约定**：不要用「隐私政策变更」（那描述的是政策文本的更新事件）或「信息收集」
  （术语化、偏负面）。统一用「允许数据收集」；首次弹窗标题「帮助我们改进梨课程」，
  按钮「允许 / 暂不开启」（而不是「同意 / 拒绝」——后者会让人误以为拒绝就不能用应用）。
