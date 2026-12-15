# 架构手册（小型）

面向新维护者的速查手册：分层职责、代码入口、平台差异与关键约定。运行、构建、发布流程见 [README.md](README.md)，不在本文重复。

## 分层总览

按 [Flutter 官方架构指南](https://docs.flutter.dev/app-architecture/guide) 分为四层，依赖方向单向：`View → ViewModel → Repository → Services`。`models` / `data` 是跨层共享的数据对象与静态配置，不依赖任何层。

```text
View（views/、widgets/）       页面、弹窗、布局；不持业务状态
   ↓ 只读 ViewModel 的字段 + 调用其命令
ViewModel（viewmodels/）       页面状态、筛选、计算、用户命令；extends ChangeNotifier
   ↓ 只通过 Repository 抽象取数
Repository（repositories/）    数据接口、缓存、持久化与业务数据组装
   ↓
Services（services/）          教务网络（IDS 登录、教务请求）、存储、平台插件
```

要点：

- **ViewModel 是唯一的业务状态持有者**。View 不直接碰 Repository / Service；新增页面时先写 ViewModel，再写 View。
- **Repository 面向抽象**（`lib/repositories/repository.dart` 等接口文件），测试里用内存替身实现同一接口。
- **Service 按平台拆文件**，见下节命名约定。

## 代码入口

```text
lib/
  main.dart                    启动应用（不等待网络）
  app/app.dart                 应用主题与根界面
  app/app_scope.dart           构造、注入、释放依赖（组合根）
  views/                       页面、路由、弹窗、输入控制器
  widgets/                     可复用界面组件与课表布局
  viewmodels/                  页面状态、筛选、计算、用户命令
  repositories/                数据接口、缓存、持久化与业务数据
  services/                    教务网络、存储、平台插件
  models/                      跨层数据对象
  data/                        课程时刻和颜色等静态配置
test/                          离线回归测试与替身（内存存储、模拟教务服务、HTML 样本）
```

依赖的构造与注入集中在 `app_scope.dart`：改构造函数签名时从这里入手；它也是排查「某服务何时初始化」的起点（Web 代理与会话即在此按需初始化，不阻塞首屏）。

## 平台差异：`_io` / `_web` / `_stub` 后缀

同一能力在不同平台的实现按后缀拆文件，编译期由条件导入（`import ... if (dart.library.io)` / `if (dart.library.js_interop)`）选择：

| 后缀 | 平台 | 例 |
| --- | --- | --- |
| （无后缀） | 抽象接口 + 共享逻辑 | `app_update_service.dart` |
| `_io` | Android / 桌面端 | `app_update_service_io.dart`（真实下载 APK） |
| `_web` | Flutter Web | `app_update_service_web.dart`（方法直接抛异常/不可用） |
| `_stub` | 条件导入的空实现 | `web_proxy_bootstrap_stub.dart` |

新增平台相关能力时沿用该模式：先写无后缀的抽象，再补 `_io` 与 `_web`（必要时 `_stub`），不要在抽象层里写 `Platform.isXxx` 分支。

## 关键约定（改动前必读）

### 1. 远程内容契约：静默失败

公告、更新检测、云端校历（`semester_dates.json`）与 `package_info.json` 都走 `remote_content_service.dart` 拉取 CDN JSON。共同契约：**拉不到、格式不对一律静默**，不产生任何用户可见的错误，不阻塞启动。

### 2. Web 端不做更新检查

Web 端刻意没有「检测版本更新」入口与更新提示（网页刷新即最新，比对版本号只会弹出点了也装不了的更新弹窗）。两个闸口：

- `AppUpdateService.shouldShowApkUpdate`（`app_update_service_web.dart`）为 `false`；
- `NoticeViewModel.checksForUpdates` 为 `false`：**连请求都不发**，不产出 `pendingUpdate` / `availableUpdate`。

新增任何与版本更新相关的提示前，先过 `checksForUpdates` 这道闸，否则会在网页端冒出来。单测 `test/viewmodels/notice_view_model_test.dart` 守护该约定。

### 3. 账号、会话与本地数据分档

- 凭据：学号明文、密码混淆（`credential_obfuscation.dart`）落盘；会话 Cookie 持久化时**绑定学号**（`session_persistence.dart`），换号时旧会话一律作废，防串号。
- 退出登录只清凭据与会话，保留备注、自定义课程、课表/校历/成绩/考试缓存与设置（`account_repository.dart` 的 `logout`）。
- 上一次登录的学号刻意不清：它既是「同一学号重登 vs 换号」的判定依据，也是备注存档与自定义课程**按学号分档**的命名空间（`schedule_repository.dart` 的 `useAccount`，只接受登录流程传入的已认证学号）。
- 换号绝不复用上一个账号的任何会话与缓存；归属未知的旧本地数据按换号处理（宁可重拉，不可串号）。

### 4. 教务网络

- 统一 IDS 登录：学号去空白、剥掉开头的字母前缀后首位为 `9` 走本科教务，其余走研究生教务；门户只由学号决定，调用方传入的身份开关不参与（见 `AccountType.fromStudentId`）。两类账号均支持验证码。
- 本科业务接口统一 `bkjw.njust.edu.cn`，Cookie 按域名隔离，不与 `202.119.81.112:9080` 混用。
- 会话中途失效时，若本地仍保存凭据则静默重登重放请求；用户已手动退出则不重登。
- 诊断日志**原样保留完整响应体**（不做脱敏摘要，也不做体积截断），直连 HTTP 服务也经 `DiagnosticHttpClient` 全量记录；解析结果同时输出摘要与完整字段 JSON，供 `views/diagnostic_page.dart` 与网络诊断页排查。

### 5. Web 代理

Web 端受浏览器同源策略约束，必须经代理访问教务系统（原生端直连即可）。代理是**信封式 RPC**
而非通用反代：浏览器 `POST` 一个 JSON 信封到 `/__proxy__/request`，目标 `method`/`url`/`headers`/`body`
都在信封里，上游 Cookie 只存服务端。协议规范与三份实现（`subprojects/go_proxy`、
`subprojects/cf-proxy`、`tool/web_server.dart`）的逐项对照见 [docs/Web代理.md](docs/Web代理.md)。

改协议等于改三方契约：Go / CF / Dart 本地版三份实现与 `lib/services/njust_session_web.dart` 必须同步改。

### 6. 版本号

`pubspec.yaml` 的 `+编号` 由 `tool/release.dart` 统一管理，不要手改；规则与发布流程见 README「发布与签名」。

### 7. 后台同步（Android WorkManager）

目录在 `lib/background/`，只服务一件事：**App 没打开时，在系统允许的条件下定期检查新的考试与成绩**。

| 文件 | 职责 |
| --- | --- |
| `background_sync_config.dart` | 任务名 `njust_background_sync` 与周期（15 分钟，WorkManager 硬下限） |
| `background_sync_scheduler{,_io,_stub}.dart` | 注册 / 取消与顶层 `callbackDispatcher`（非原生平台是空实现） |
| `background_sync_service.dart` | 编排：开关 → 恢复登录 → 查考试 / 成绩 → 比对 → 通知 → 落盘 |
| `background_sync_state.dart` | 同步状态存档（最近同步时间、结果、失败分类、归属学号），带 schema version |
| `background_sync_controller.dart` | 注册状态机：开 / 关、登录、退出、换号 |
| `background_sync_bootstrap.dart` | 后台 isolate 里装配最小依赖（没有界面，拿不到 `AppScope`） |

四条不许违反的约定：

1. **不重新实现既有能力**：登录与会话恢复用 `NjustJwcService`（含静默重登重放），新增判定用 `ExamScoreAlertService`，通知用 `AppNotificationService`，模型与存档用 `ExamEntry` / `ScoreEntry` 和既有的 `exam_entries` / `score_entries`。前后台共用同一份数据与同一套去重口径，不出现 `BackgroundExamModel`。
2. **失败是结果，不是异常**：`run()` 永远返回 `BackgroundSyncOutcome`，只有网络类失败与超时允许 WorkManager 退避重试；无凭据、需要验证码、会话失效、5xx、解析失败都安全结束，不无限重试，也**不因一次失败停用后台同步**。
3. **空列表不是"没有数据"**：教务返回空列表而本地有数据时判定为异常，不覆盖本地存档、不发通知，避免把历史考试 / 成绩抹掉。
4. **不绕过系统限制**：不用前台 Service、不申请电池优化豁免 / 自启动 / 后台定位、不做高频轮询。`FOREGROUND_SERVICE` 与 `SystemForegroundService` 是 `workmanager` 插件自己合并进 Manifest 的（本应用未开启 dataSync 前台服务），保持插件默认即可。

调度参数、失败分类表、去重举例与真机验证命令见 [docs/后台同步.md](docs/后台同步.md)。

开关是 `SettingsRepository.backgroundSyncEnabled`（键 `background_sync_enabled`，**默认关闭**，与 `dataCollectionEnabled` 完全独立），入口在「设置 → 隐私 → 数据收集与隐私政策」。后台只查用户自己的考试与成绩、只存本机，日志只记 `success` / `session expired` / `network unavailable` 这类分类，绝不含学号、密码、Cookie 与完整列表。

## 测试布局

`test/` 与 `lib/` 镜像分层：`test/models/`、`test/repositories/`、`test/services/`、`test/viewmodels/`、`test/widgets/`、`test/background/`。全部离线运行——内存存储替身、模拟教务服务与真实 HTML 样本；需要真实账号、学校网络或目标设备的行为（登录、连通性、图片选择、APK 安装）不在单测覆盖内。
