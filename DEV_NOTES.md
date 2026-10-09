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
- **新增 `lib/background/`（Android 后台同步）**：用 WorkManager 在 App 没打开时周期性
  检查新的考试与成绩（**默认关闭**，需用户在「设置 → 隐私」里打开）。设计、调度参数、
  失败分类、去重与生命周期的全部细节与踩坑记录在
  [`docs/BACKGROUND_SYNC.md`](docs/BACKGROUND_SYNC.md)；本文件只记与隐私约定相关的部分
  （见「后台检查与隐私」）。新增依赖 `workmanager ^0.10.10`（要求 Flutter ≥ 3.38，当前
  3.47 满足）。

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

## UI 组件与弹窗

- **新增 MD3 通用弹窗**：`lib/widgets/app_dialog.dart`（`AppDialog` / `showAppDialog`），
  实现 MD3 的圆角（28dp）、层级（6dp，同时给 `surfaceTint`）、响应式宽度
  （`min(560, 屏宽-48)`、不小于 280）、窄屏按钮堆叠规则、emphasized 动效曲线与
  `scopesRoute` 无障碍；测试见 `test/widgets/app_dialog_test.dart`（8 项行为契约）。
- **存量弹窗尚未迁移**：确认框、更新、公告、考试/成绩提醒、开学日期规则与同步、构建信息、
  协议与隐私政策，以及登录页与自定义课程页里的内联弹窗，目前仍是各自的 `AlertDialog`。
  统一迁移的方案、批次与坑（**尤其是 `AppColors` 与 `ColorScheme` 两套色板必须先决策，
  标题字号 17sp 与 `headlineSmall` 也不一致**）记录在
  [`docs/DIALOG_MIGRATION_TODO.md`](docs/DIALOG_MIGRATION_TODO.md)，状态为**未开始**。
- 底部抽屉（`showModalBottomSheet`）不在迁移范围：形态不同，不改成弹窗。

## 数据收集与隐私（约定）

- **默认关闭、必须显式授权**：存档键 `data_collection_enabled`（默认 false）决定 Clarity 与
  Firebase 是否工作。授权的入口只有两个：启动时的政策弹窗、设置 → 隐私 →「数据收集与隐私
  政策」二级页里的开关。
- **政策版本机制**：`SettingsRepository.currentPolicyVersion`（当前 2）配存档键
  `user_agreement_version`，判据是 `needsPolicyConsent = 已同意版本 < 当前版本`。所以
  政策改版后**已同意旧版的老用户也会再看到一次并重新选择**；版本不变则只在首次启动弹一回。
  老存档只有 `user_agreement_accepted` 布尔、没有版本号，读出来是 0，天然满足这一条。
- **弹窗形态：协议正文 + 两个复选框 + 「同意并继续」**。第一个复选框是接受协议，
  **不勾选则按钮禁用**（这才是「明确同意」）；第二个是「参加用户体验改进计划」，
  **可选、默认不勾选**，不勾也能正常使用。两个复选框都从 false 起是硬要求：预勾选在
  《个人信息保护法》与 GDPR 下都等于没有取得同意。协议与数据收集合在一个弹窗里（省掉
  用户连点两次弹窗），但由两个独立复选框表达，不构成捆绑。
- **数据收集的详细说明只在隐私政策网页维护**（`https://m.njust.store/privacy.html`，常量
  `privacyPolicyUrl`）：弹窗里只写一句话 + 一个**行内可点链接**（`Text.rich` +
  `WidgetSpan`，见 `lib/widgets/data_collection_consent.dart`），设置页二级页也只留一个
  「隐私政策」入口。应用内不留第二份文字，免得两处说法迟早对不上——**改政策口径时要同步
  改网页**。
- **设置页入口**：设置首页只有「隐私 → 数据收集与隐私政策 >」一行，其余内容收进二级页
  （数据收集开关 + 隐私政策入口）。曾经把「当前状态 / 修改选择」也放进去，与开关信息
  重复，已删。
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
- **文案约定**：不要用「隐私政策变更」（那描述的是政策文本的更新事件）或「信息收集」
  （术语化、偏负面）。弹窗复选框用「参加用户体验改进计划」，设置页开关用「允许数据收集」，
  按钮用「同意并继续 / 不同意并退出」（而不是「同意 / 拒绝」——后者会让人误以为拒绝就
  不能用应用）。

## 后台检查与隐私（约定）

- **与「数据收集」是两件事，不要混为一谈**：后台检查查的是用户**自己的**考试与成绩，
  数据只进本机、不上传；数据收集是匿名使用统计与崩溃上报。两组开关相互独立
  （`background_sync_exam_enabled` / `background_sync_score_enabled` 与
  `data_collection_enabled`），关掉其中一个不影响另一个。
- **界面上也必须分开摆（勿改回）**：提醒方式与后台检查在
  「设置 → 提醒 → 考试与成绩提醒」（`views/exam_score_settings_page.dart`），
  数据收集与隐私政策在「设置 → 隐私 → 数据收集与隐私政策」。曾经把前两者塞进隐私
  二级页，结果是用户以为"查自己的考试与成绩"也是在上报数据，且那两张卡片是 `const`
  子 widget、父级重建时被 Flutter 跳过 rebuild，开关点了界面不刷新——两点都要避免。
- **同样默认关闭、按 opt-in 处理**：后台联网属于“用户没看着的时候替他发请求”，
  必须本人打开才算同意（两个开关各自独立，打开其中一项就只查那一项）。都不查时后台
  任务一个请求都不发（在 `BackgroundSyncService` 的第二步就退出）。
- **未同意协议时不发任何教务请求**：后台直接读存档键
  `user_agreement_accepted`（`SettingsRepository.userAgreementAcceptedKey`）。
- **后台日志只记分类**：`success` / `session expired` / `network unavailable` /
  `timeout` / `disabled` / `signed out`，不含学号、密码、Cookie、完整考试与成绩列表。
- **退出登录会连带清掉与账号相关的同步状态**（同步时间戳 + 已读记录），换号时先清再注册，
  杜绝 A 的“已提醒过”串到 B 名下。
- **待办：隐私政策网页尚未补充「后台检查」说明**。按上面的约定，详细说明只在网页维护
  （`privacyPolicyUrl`），需要产品确认文案后同步更新——改口径时不要只在应用内改。
- **提醒是「考试 / 成绩」×「弹窗 / 系统通知」四个开关，不要合并**：
  `alert_exam_popup_enabled` / `alert_exam_notification_enabled` /
  `alert_score_popup_enabled` / `alert_score_notification_enabled`（默认都开），
  分别控制"查到之后怎么告诉你"，与后台检查的两个开关互不绑定。
  旧版的两个全局开关（`alert_popup_enabled` / `alert_notification_enabled`）只在四个
  新键缺失时作为兜底、不再写入，迁移见 `_restoreAlertPref`。
- **「已弹窗」与「已通知」必须分开存档**：`*_seen_keys` 与 `*_notified_keys`
  （见 `lib/services/exam_score_alerts.dart`）。共用一套会导致后台一发通知就把前台弹窗
  吞掉——用户只看到通知栏一条，进 App 反而什么都没有。正确行为是**通知发一次、
  进 App 再贴脸弹一次**；基线（`seedBaseline`）与清理（`reset`）都要同时处理这两份。
- **后台运行日志独立于诊断日志**：`BackgroundSyncRunLog`（滚动 30 条，只记结论）+
  设置 → 提醒 →「考试与成绩提醒」→「检查记录」。诊断日志默认关闭且面向网络排查，
  回答不了"后台到底跑没跑"。
  排查时不要干等 15 分钟，设置页的「立即检查一次」跑的是同一套代码、写同一份日志。
- **开发包会额外发一条「后台同步记录」通知**（通道 `background_sync_trace`、id 3705）：
  判据是 `kDebugMode` 或版本名含 `-dev`（dev 包版本名形如 `1.1.8-dev.<日期>.<短哈希>`），
  **正式包永远不发**。只要后台跑了一次就发，无论有没有新增、成功还是失败，正文形如
  `14:32 · 抓到 考试 3 / 成绩 12 · 新增 1 · 4.2s`。它不受「发送系统通知」开关影响
  （那是用户功能开关），但受系统通知权限约束。加这条是因为后台是否真的被系统调度、
  抓到了什么，光靠 adb 抓日志太麻烦。
