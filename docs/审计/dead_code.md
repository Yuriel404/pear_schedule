# 梨课程（njust_schedule）死代码 / 遗留物审计报告

- **审计对象**：`F:\Github\schedule`，分支 `feat/employment-info`（工作区有在途改动：87 个 `M`、9 个 `D`、47 个 `??`，属正常开发，不是本报告要处理的问题）
- **审计范围**：`lib/` 395 个 dart + `test/` 185 个 + `tool/` 12 个 = **592 个 dart 文件**全量静态解析；另查 `pubspec.yaml`、`.gitignore`、`docs/`、根目录与 `tool/` 文件清单
- **排除项**：`harmonyos_app/`（内含 `.tools/` 共 16,656 个 SDK dart 文件，另有 196 个已跟踪的副本文件，单独在第 4 节评估）
- **方法**：完整 import/export/part 图（含条件导入的所有分支）+ 从 `lib/main.dart`/`test/`/`tool/` 出发的可达性闭包 + 全仓标识符词频（剔除注释）+ 声明块跨度分析；**未运行** `flutter analyze`/`test`/构建，**未**执行任何改变 git 状态的命令
- **关于 `flutter analyze` 的 3 条 lib 告警**：`lib/views/campus_cats_page.dart` **确实不存在**（`Test-Path` = False，全仓 grep `campus_cats_page|CampusCatsPage` = 0 命中）。`.tmp_analyze_baseline.txt`（陈旧的 analyze 输出，46 行）第 22–24 行仍记录该文件的 3 条告警，是分析器缓存/旧基线里的幽灵记录，可忽略。该基线共 34 条问题 = lib 3 条（幽灵文件）+ 根目录 `_tmp_*` 11 条 + `tool/_syjx/` 20 条，后两者都在 gitignore 覆盖的本地脚本里。

---

## 1. 结论摘要

1. **死代码规模很小**：395 个 lib 文件里只有 **5 个不可达文件、约 128 行**，且全部是同一处历史遗留（Web 代理配置/引导的旧条件导入三件套）；`lib/main.dart` 是 Flutter 入口，无 import 属正常，不是死文件。
2. **未使用的公共 API 极少**：严格按「>30 行」标准为 **0 项**；按「顺手清理」口径只有 5 个 2–19 行顶层函数（合计约 39 行）确实全仓 0 引用，另有 1 个 stub 常量是**刻意保留**（删了反而触发 analyzer 告警）。
3. **`flutter analyze` 的 lib 告警是幽灵**：`lib/views/campus_cats_page.dart` 已不存在，旧基线 `.tmp_analyze_baseline.txt` 过期；其余约 30 条来自根目录 `_tmp_*.dart` 坏脚本与 `tool/_syjx/` 探针（都被 gitignore 覆盖，不是正式代码）。
4. **依赖基本健康**：27 个运行时依赖（含 2 个 SDK 包，第三方 25 个）里只有 **`cupertino_icons`、`webview_flutter` 两个 0 引用**（建议删除，后者原调用方 `mentor_web_bridge*` 已在本分支删除）；其余全部有实际使用，`shelf`/`shelf_static` 仅 `tool/web_server.dart` 使用（dev 依赖合理）。
5. **TODO/FIXME 债务为 0**：lib 内 `TODO` 7 处全是业务字段名 `HOW_TODO` 的子串，`FIXME`/`HACK`/`XXX` 各 0 处；中文「临时/暂时/兼容/待办」共 199 行次命中（同一行可能命中多个词），绝大多数是产品文案（「待办」是功能名）或合理的历史兼容说明。
6. **重复/过时**：`harmonyos_app/lib` 是 lib 的**半旧副本**（196 个文件；131 个同名文件已与 lib 分叉，lib 另有 201 个文件未同步过去）；`docs/Web代理.md` 等 2 篇文档仍在描述本报告建议删除的 3 个死文件。
7. **仓库遗留文件偏多**：根目录 153 个未跟踪/被忽略文件共 **26.59 MB**（64 张截图、71 个日志、2 个 zip 等），另有 `_tmp_rs`（26.6 MB，含 cookies.json）/`_tmp_sdenv`（54.49 MB）/`_tmp_shots`（4.07 MB）/`.tmp_diag`（2.69 MB）/`build`（3.56 GB）等本地产物；`tool/` 下 15 个未跟踪脚本/抓取页面。
8. **在途改动是干净的**：9 个已删除的 mentor 相关文件在 lib/test/tool 中 **0 残留引用**，可随分支提交；当前 47 个未跟踪项中，12 个 lib 文件 + 6 个 test 文件 + 10 篇 docs + `tool/free_classrooms.py` 是应提交的正式文件，其余是本地垃圾。

---

## 2. 确认无引用的 lib 文件（死文件）

**判定方式**：对 592 个 dart 文件建立 import/export/part 图（`import ... if (dart.library.io) ...` 会把两个分支的 URI 都算入；测试与 `tool/` 作为根参与可达性），死文件 = 从 `lib/main.dart`、全部 `test/*.dart`、全部 `tool/*.dart` 出发都不可达的 lib 文件。全量结果仅 5 个：

| 文件 | 行数 | 判断依据（搜索内容 / 0 命中） | 建议 |
|---|---|---|---|
| `lib/services/web_proxy_bootstrap.dart` | 2 | 592 文件 import 图中入边 = **0**（无任何 `import/export` 指向它）；文件本身只是 `export '..._web.dart' if (dart.library.io) '..._stub.dart';` 的转发 hub | **删除** |
| `lib/services/web_proxy_bootstrap_stub.dart` | 1 | 唯一引用方 = 上述死 hub（`web_proxy_bootstrap.dart:1`）；`ensureWebProxyReady` 在整个 lib 内**调用点 0** | **删除** |
| `lib/services/web_proxy_bootstrap_web.dart` | 28 | 唯一引用方 = 死 hub（`web_proxy_bootstrap.dart:1`）；`ensureWebProxyReady` 除自身定义外 0 调用；文件第 10 行自述「临时跳过代理配置读取及 `/__proxy__/session` 初始化」——该初始化已无入口 | **删除** |
| `lib/services/web_proxy_config_stub.dart` | 28 | import 入边 = **0**；与活文件 `lib/services/web_proxy_config.dart:6-29` 的 `WebProxyConfig` 类重复，`getWebProxyConfig()` 只返回常量 fallback（活文件 `config.dart:38-81` 已统一实现，且在 `:44` 用 `kIsWeb` 处理非 Web 分支） | **删除** |
| `lib/services/web_proxy_config_web.dart` | 69 | import 入边 = **0**；旧 Web 实现（`BrowserClient` 读 runtime_config），与活文件 `web_proxy_config.dart` 的 `getWebProxyConfig()` 逻辑重复 | **删除** |
| `lib/main.dart` | 33 | 无 import 方——Flutter 入口由工具链直接指定，属正常；可达性根节点 | **保留（非死文件）** |

补充证据：

- **条件导入分支审计**：全仓库共 **19 组** `xxx.dart` + `xxx_io.dart` / `xxx_web.dart` / `xxx_stub.dart` 组合。绝大多数 hub 自己同时 import 两个分支（如 `lib/app/app_reload.dart`、`lib/services/njust_session.dart`、`lib/services/storage_cleanup.dart`…）；`telemetry_gate` 是刻意反向约定（hub 即 Web 实现，`_io` 由使用方 `app.dart:18` 条件导入），属正常。异常的只有：
  - **`web_proxy_config.dart` 对它那对 `_stub/_web` 分支 0 import** → 这对分支成为死文件的直接原因；
  - `web_proxy_bootstrap.dart` 虽然 import 了两个分支，但它自身 0 入边，于是整个 bootstrap 三件套一起死。
- 活文件 `lib/services/web_proxy_config.dart` 的引用方：`lib/services/njust_session_web.dart:12`（后者经 `lib/services/njust_session.dart` 条件导入存活），因此 config 主体是活的，死的是它的两份旧分支。
- 文档仍把死文件当现行实现：`docs/Web代理.md:262-263`、`docs/会话生命周期与错误分类问题梳理.md:26` —— 删文件时请同步更新这两处。

- **「只靠测试续命」的文件 = 0**：单独以 `lib/main.dart` 为根时可达 lib 文件 390 个；把 `test/`、`tool/` 也作为根后仍是 390 个（没有额外的 lib 文件被测试保活）。即不存在「App 已不用、只有测试还在 import」的中间态文件。

**结论**：死文件 5 个 / 约 128 行，占 lib 文件数 1.3%，规模**很小**，且是一次重构（代理配置从「IO/Web 双实现」收敛为「单文件 + `kIsWeb` 判断」）留下的尾巴。

---

## 3. 未使用的公共 API

**判定方式**：解析 lib 内 919 个顶层公开声明（class/enum/mixin/extension/typedef/const/function），统计其名字在「可达代码（lib 可达文件 + test + tool）」中出现次数；若出现次数 = 1（仅声明处），或仅出现在自身声明块内（构造器同名等），判为无引用。已剔除注释中的出现。

| 位置 | 声明 | 行数 | 引用数 | 建议 |
|---|---|---|---|---|
| `lib/widgets/text_fit.dart:106` | `double? resolveSingleLineScale({...})` | 19 | 1（仅声明；全仓 grep 2 命中，另 1 是 `harmonyos_app` 旧副本里的同名声明） | 删除；同文件 `fitCardTextWidth`（`:353`）已被 `course_query_widgets.dart:806/1078` 使用，功能重叠 |
| `lib/views/course_color_sets_page.dart:674` | `Future<void> openCourseColorSetsPage(BuildContext)` | 8 | 1 | 删除；与 `lib/views/settings_page.dart:950` 直接 `builder: (_) => const CourseColorSetsPage()` 的导航写法重复 |
| `lib/app/course_color_shading.dart:120` | `Color secondaryOnDarkCourseSurface(Color)` | 6 | 1 | 删除；同文件 `onDarkCourseSurface` 被 `app_colors.dart:168`、`schedule_share_page.dart:1308`、`day_agenda_view.dart:795` 使用，此变体无人用 |
| `lib/repositories/agenda_repository.dart:288` | `String encodeAgendaForExport(List<AgendaEntry>)` | 4 | 1 | 删除，或接入备份/导出功能（注释称「供备份 / 调试查看」，实际无调用） |
| `lib/models/course_color_override.dart:173` | `bool hasAnyCourseColorOverride(...)` | 2 | 1 | 删除（2 行纯转发，无调用） |

**被排除的「疑似死代码」**（避免误删，均确认在用）：

| 项 | 排除理由（证据） |
|---|---|
| `lib/services/diagnostic/diagnostic_level.dart:9` `extension LogLevelLabel` | 名字虽只出现 1 次，但扩展方法被隐式调用：`lib/services/diagnostic/alert_center.dart:78` `if (!level.needsAlert)` |
| `lib/services/network_diagnostic_types.dart:222` `extension NetworkDiagnosticOverallLabel` | 隐式使用：`lib/views/network_diagnostic_page.dart:109` `overall.label`、`:316-317` `result.status.label` |
| `lib/background/background_sync_scheduler_stub.dart:18` `stubBackgroundSyncTaskName` | 刻意保留：`:17` 注释写明「让 stub 与 io 实现一样『用到』公共常量，避免分析器报未使用的 import」。删除会引入新告警，**不要删** |
| `migrateLegacyCourseColorOverrides` / `scopedCourseColorOverrideValue` / `zxzxExtractTotal` | 初筛（仅按词频）曾误报，精查确认在用：`settings_repository.dart:2136` / `schedule_grid.dart:2583` / `njust_jwc_service.dart:5170,5221`（另有测试） |
| `lib/main.dart` | Flutter 入口，不是死代码 |

**方法级补充扫描**：对 919 个顶层声明之外的公开成员方法做同样分析，共 29 个「名字全仓唯一且无引用」的候选，但**最大只有 9 行**（`SemesterSyncPlan.isConsistent` 9 行、`CourseBlockData.weeksWithNote` 7 行、`CourseLocationViewModel.courseLocationCount` 7 行、`ShareCourse.sameSlot` 6 行、`WebVpnService.encodeHost` 5 行……），且其中 `AppPageTransitionsBuilder.buildTransitions`、`AppScope.updateShouldNotify`、`_SchedulePageState.didPopNext` 是 Flutter 框架回调（框架隐式调用），不是死代码。按「>30 行或与其他实现重复」的标准：**不列入清理项**。

---

## 4. 重复 / 过时文件

### 4.1 Web 代理旧三件套（与第 2 节同一批，先删）

```
lib/services/
├─ web_proxy_config.dart         81 行  活（njust_session_web.dart:12 在用）
├─ web_proxy_config_stub.dart    28 行  死 ─┐ 旧「IO/Web 双实现」分支
├─ web_proxy_config_web.dart     69 行  死 ─┘ 与 config.dart 重复实现
├─ web_proxy_bootstrap.dart       2 行  死   条件导出 hub，0 引用
├─ web_proxy_bootstrap_stub.dart  1 行  死
├─ web_proxy_bootstrap_web.dart  28 行  死   原 /__proxy__/session 初始化，0 调用
└─ web_proxy_failure_hint.dart         活（login_view_model/login_page/njust_jwc_service 在用）
```
共 128 行死代码。**替代关系**：配置已收敛到 `web_proxy_config.dart`（内部 `kIsWeb` 分支），失败提示由 `web_proxy_failure_hint.dart` 承担，`ensureWebProxyReady` 初始化流程整体废弃。删除后同步更新 `docs/Web代理.md:261-263` 与 `docs/会话生命周期与错误分类问题梳理.md:26`。

### 4.2 mentor 体系替换的残留（已删干净，只剩垃圾脚本）

- git 中 9 个删除（`D`）：`lib/services/mentor_directory_service.dart`、`mentor_roster_service.dart`、`lib/widgets/mentor_web_bridge{,_native,_stub}.dart`、`test/fixtures/mentor_{profile,roster}_page.html`、`test/services/mentor_{directory,roster}_service_test.dart`。
- 在 592 个 dart 文件中 grep `mentor_web_bridge|mentor_directory_service|mentor_roster_service` = **0 命中**；`test/` 下 grep 两个 fixture 文件名 = 0 命中 → 删除是完整的，可放心提交。
- 唯一残留：根目录三个被 gitignore 的坏脚本 `_tmp_audit.dart:4,7`、`_tmp_dump.dart:4,7`、`_tmp_verify.dart:4,7` 仍 `import 'package:njust_schedule/services/mentor_roster_service.dart'` 并 `const MentorRosterService()`（这也是旧 analyze 基线里 9 条 error 的来源）。**这些是本地垃圾，直接删除**。
- 替代实现：`lib/services/mentor_mirror_service.dart`（未跟踪新文件，被 `app_scope.dart:272`、两个 repository、三个视图使用），`mentor_directory.dart` / `mentor_roster.dart` 模型保留。

### 4.3 `harmonyos_app/lib`：lib 的半旧副本（重复但别删）

| 指标 | 数值 |
|---|---|
| 已跟踪 dart 文件 | 196（lib 为 395） |
| 两边同路径文件 | 194 |
| 内容完全一致 | 63 |
| 内容已分叉 | 131（如 `njust_jwc_service.dart`、`schedule_page.dart`、`settings_repository.dart`、`app.dart`…） |
| lib 有、副本没有 | 201 |
| 副本独有 | 2（`widgets/alert_channel_card.dart`、`widgets/background_sync_card.dart`） |

结论：这是鸿蒙端独立包（自带 pubspec、OHOS 插件），**不能当死文件删**，但它已经落后主仓约半年量级的迭代（131 个同名文件分叉），手工同步成本高且容易出语义漂移。建议单独排期评估同步机制（脚本生成/只保留平台差异层），至少在上游合入前核对 `njust_jwc_service.dart` 等大文件。

### 4.4 同名但**不是**重复的文件（确认可保留）

- `lib/models/course_category_catalog.dart`（选课页，解析远端 `xxk.json`）与 `lib/services/course_category_catalog.dart`（学期报告，读本地 `assets/course_categories.json`）：两边文件头注释 `models/...:16-19`、`services/...:20-22` 明确说明是刻意分开的两份数据源，**不是重复**。
- 全 lib 无内容完全相同的文件（md5 两两比较：0 组）。

### 4.5 目录层面的重复

- 根目录同时存在 `tool/` 与 `tools/`：`tools/` 下只有 1 个已跟踪脚本 `controller_relay_login.py` + 未跟踪的 `__pycache__/`，其余全在 `tool/`。命名极易混淆，建议把 `tools/controller_relay_login.py` 并入 `tool/` 后删除 `tools/`（只是建议，未执行）。

### 4.6 过期基线 / 一次性脚本（应清理，详见第 7 节）

- `.tmp_analyze_baseline.txt`（12.7 KB）：46 行的旧 analyze 输出 —— 既包含幽灵文件 `campus_cats_page.dart:33/104/348` 的 3 条 lib 告警（第 22-24 行），又包含 9 条「`_tmp_audit.dart`/`_tmp_dump.dart`/`_tmp_verify.dart` import 已删除的 `mentor_roster_service.dart`」error（第 11-21 行）。
- `.tmp_test_baseline.txt`（357 KB）：旧 `flutter test` 输出。
- 根目录 `_tmp_audit.dart`（58 行）/`_tmp_dump.dart`（35 行）/`_tmp_verify.dart`（28 行）：引用已删除服务，已无法编译。

---

## 5. pubspec 依赖核对表

统计口径：`package:<name>/` 的 **import 处数**（不是文件数），分 lib / test / tool 三列；`lib` 列为 0 且 `test/tool` 也仅 0 的才是未使用。

### 5.1 dependencies

| 包名 | 版本约束 | 引用数 (lib/test/tool) | 判断 |
|---|---|---|---|
| `flutter` | sdk | 236/64/0 | 保留（UI 基础） |
| `flutter_localizations` | sdk | 1/0/0 | 保留：`lib/app/app.dart:5` import，`:177-179` 用 `GlobalMaterialLocalizations` 等 delegate |
| `cupertino_icons` | `^1.0.8` | **0/0/0** | **可删**：全仓 0 个 `CupertinoIcons` 引用；lib 里出现的 `CupertinoPageTransitionsBuilder`（`motion_spec.dart:66`）、`GlobalCupertinoLocalizations`（`app.dart:179`）来自 Flutter SDK，不需要该字体包 |
| `http` | `^1.5.0` | 32/42/0 | 保留（HTTP 基础） |
| `html` | `^0.15.6` | 12/1/2 | 保留（`library_opac_service.dart` 等解析 HTML） |
| `encrypt` | `^5.0.3` | 1/0/0 | 保留：`njust_jwc_service.dart:6` |
| `shared_preferences` | `^2.5.3` | 10/4/0 | 保留 |
| `image_picker` | `^1.1.2` | 3/0/0 | 保留（`image_picker_service.dart:2` 等） |
| `url_launcher` | `^6.3.1` | 8/0/0 | 保留 |
| `package_info_plus` | `^8.1.3` | 4/0/0 | 保留（`app_metadata_service.dart:3` 等） |
| `path_provider` | `^2.1.5` | 8/0/0 | 保留（各 `*_io.dart`） |
| `open_filex` | `^4.7.0` | 3/0/0 | 保留（`app_update_service_io.dart:6` 等） |
| `share_plus` | `^12.0.2` | 10/0/0 | 保留 |
| `web` | `^1.1.1` | 2/0/0 | 保留：`web_file_download_web.dart:4`、`app_reload_web.dart:1`（另存为 Blob 方案） |
| `crypto` | `^3.0.7` | 5/3/1 | 保留：`exam_info_service.dart:5`、`github_release_backup_service.dart:6` 等（pubspec:62 注释说明用途） |
| `flutter_local_notifications` | `^22.3.1` | 1/1/0 | 保留：`notification_service.dart:3` |
| `workmanager` | `^0.10.10` | 1/0/0 | 保留：`background_sync_scheduler_io.dart:2`（pubspec:65-67 注释与实现一致） |
| `clarity_flutter` | `^1.10.0` | 1/0/0 | 保留：`telemetry_gate_io.dart:4` |
| `qr_flutter` | `^4.1.0` | 3/0/0 | 保留（登录二维码等） |
| `pointycastle` | `^3.9.1` | 8/0/0 | 保留：`backup_service.dart:6-10` 直接 import（非仅传递） |
| `flutter_blue_plus` | `^1.34.5` | 1/0/0 | 保留：`ble_transfer_service.dart:7`，`FlutterBluePlus` 用于 `:173/199/207` 扫描 |
| `flutter_ble_peripheral` | `^3.1.0` | 1/0/0 | 保留：`ble_transfer_service.dart:6`，`FlutterBlePeripheral` 用于 `:55` 广播 |
| `permission_handler` | `11.3.0`（刻意锁定，见 pubspec:74-76） | 2/0/0 | 保留：`ble_transfer_service.dart:8`、`widget_settings_page.dart:5` |
| `file_picker` | `^10.2.4` | 1/0/0 | 保留：`backup_page.dart:4` |
| `excel2003` | `^1.0.0` | 1/0/1 | 保留：`schedule_xls_parser.dart:3`（App 内导入课表）+ `tool/inspect_xls.dart:6` |
| `video_player` | `^2.14.1` | 1/0/0 | 保留：`background_video_surface_io.dart:4` |
| `webview_flutter` | `^4.14.1` | **0/0/0** | **可删**：无 `package:webview_flutter` import，无 `WebViewWidget`/`WebViewController`/`WebView` 符号（lib/test/tool/harmonyos_app 全 0），`android/` 源码 0 命中；原使用者 `lib/widgets/mentor_web_bridge*` 已在本分支删除，由 `MentorMirrorService`（纯 HTTP 镜像）替代。删除后 `flutter pub get` 会自动去掉 `webview_flutter_android`/`webview_flutter_wkwebview` 传递依赖并重生成插件注册表 |

### 5.2 dev_dependencies

| 包名 | 版本约束 | 引用数 (lib/test/tool) | 判断 |
|---|---|---|---|
| `flutter_test` | sdk | 0/185/0 | 保留（185 个测试文件 import） |
| `flutter_lints` | `^6.0.0` | 0 | 保留：`analysis_options.yaml:24` `include: package:flutter_lints/flutter.yaml` |
| `flutter_launcher_icons` | `^0.14.3` | 0 | 保留：`pubspec.yaml:96-104` 的生成配置在用（无 dart import 属正常） |
| `shelf` | `^1.4.2` | 0/0/2 | 保留：`tool/web_server.dart:7-8`（pubspec:92-94 注释写明仅该脚本使用） |
| `shelf_static` | `^1.1.3` | 0/0/1 | 保留：`tool/web_server.dart:9` |

**小结**：可删 2 个直接依赖（`cupertino_icons`、`webview_flutter`），无其他冗余；`permission_handler` 的 11.3.0 锁定是 pubspec:74-76 说明过的构建环境约束，不算问题。删除 `webview_flutter` 前建议跑一次全平台 `flutter pub get` 并提交更新后的 `pubspec.lock`/插件注册文件（本报告未执行）。

---

## 6. TODO / FIXME 统计与值得处理的条目

**扫描范围**：592 个 dart 文件（lib/test/tool）。**大小写敏感**统计（避免把 `toDouble` 里的 `toDo`、`xxx` 当标记）：

| 标记 | lib 命中 | test/tool 命中 | 说明 |
|---|---|---|---|
| `TODO` | 7 行 | 7 行 | **全部是业务字段名 `HOW_TODO` 的子串**，不是待办注释 |
| `FIXME` | 0 | 0 | — |
| `HACK` | 0 | 0 | — |
| `XXX`（整词） | 0 | 0 | 初筛的 1 条是 `xxx` 占位符/URL 片段，非标记 |
| `workaround` | 0 | 0 | — |

7 处 `TODO` 明细（全部为 `HOW_TODO` 字段相关的文档/字符串）：`lib/models/zxzx_consult.dart:299,343,344,406`、`lib/services/njust_jwc_service.dart:5302,5347`、`lib/views/zxzx_consult_ask_page.dart:18`；对应测试 `test/models/zxzx_consult_test.dart` 7 行同理。**lib 内真实 TODO/FIXME/HACK = 0**。

**中文关键词行数（lib，含注释与用户文案；单位=命中行次，同一行可能命中多个词）**：`临时` 70、`待办` 66、`暂时` 41、`兼容` 21、`遗留` 1。

- `待办` 全部是功能名（日程/待办模块），不是技术债；
- `暂时` 基本是用户可见错误文案（「暂时打不开…」）；
- `兼容` 是刻意的旧数据/旧页面兼容（账号混淆格式、学期存档布尔字段、远端通知字段别名、WebDAV 服务端格式等），属于设计，不宜清；
- `临时` 多为「临时文件」「临时直连诊断开关」「临时调课」等实现名词或产品语义。

**真正值得处理的条目**（均非代码 TODO，而是过时说明/垃圾文件）：

| 位置 | 内容 | 建议 |
|---|---|---|
| `lib/services/web_proxy_bootstrap_web.dart:10` | 「临时跳过代理配置读取及 `/__proxy__/session` 初始化」——所在文件已是死文件 | 随该文件删除（第 2/4 节） |
| `docs/Web代理.md:261-263`、`docs/会话生命周期与错误分类问题梳理.md:26` | 仍把 `web_proxy_config_web.dart`、`web_proxy_bootstrap_web.dart` 描述为现行实现 | 删除死文件后同步改文档 |
| `.tmp_analyze_baseline.txt:22-24` | 幽灵文件 `campus_cats_page.dart` 的旧告警 | 删除该基线文件 |
| 根目录 `_tmp_audit.dart:4,7` / `_tmp_dump.dart:4,7` / `_tmp_verify.dart:4,7` | 引用已删除的 `mentor_roster_service.dart`，已是坏脚本 | 删除（第 7 节） |
| `lib/services/web_network_options.dart:2`、`lib/services/njust_session_web.dart:542` | `--dart-define=WEB_USE_PROXY=false` 的诊断直连开关说明 | 保留（设计开关，非债务） |
| `pubspec.yaml:73-76` | `permission_handler` 锁定 11.3.0 的原因（compileSdk 37 未正式） | 保留，升级 SDK 后再放开 |

---

## 7. 仓库遗留文件清理清单

**现状**：`git status --short` 共 143 项 = 87 `M` + 9 `D` + 47 `??`；其中 47 个未跟踪项按目录：root 6、`docs/` 10、`lib/` 10（对应 12 个文件，含 `analytics/` 目录）、`test/` 6、`tool/` 15。

### 7.1 应该提交的正式文件（当前未跟踪）

| 类别 | 文件 | 说明 |
|---|---|---|
| lib 新功能代码（12 个） | `lib/app/app_reload{,_io,_web}.dart`；`lib/services/analytics/{analytics_client,analytics_config,analytics_event}.dart`；`lib/services/exam_info_{key_codec,service}.dart`；`lib/services/graduate_login_page.dart`；`lib/services/mentor_mirror_service.dart`；`lib/widgets/mentor_time_note.dart`；`lib/widgets/schedule_card_content.dart` | 全部已被 import 图引用（可达），是在途功能，应随分支提交。注意 `graduate_login_page.dart` 是**页面职责的类但放在 services/**（`njust_jwc_service.dart:43` 在用），位置可再斟酌 |
| test 新测试（6 个） | `test/models/exam_entry_override_test.dart`；`test/services/{analytics_event,exam_info_service,graduate_login_page,mentor_mirror_service}_test.dart`；`test/widgets/schedule_card_content_test.dart` | 与上面新功能配套 |
| docs（10 篇） | `docs/人生审批清单设计.md`、`docs/会话生命周期与错误分类问题梳理.md`、`docs/使用统计设计.md`、`docs/延迟加载失败与引导脚本缓存修复.md`、`docs/无障碍设计调研报告.md`、`docs/研究生系统功能缺口与学期报告接入.md`、`docs/空闲教室共享数据设计.md`、`docs/空闲教室接口.md`、`docs/鸿蒙移植环境与进度记录.md`、`docs/药大拾间 功能与实现调研.md` | 仓库已有 52 篇 tracked docs，这些是新设计/调研文档，属正式文件 |
| tool（1 个） | `tool/free_classrooms.py`（927 行） | 正式工具：文件头 docstring `:1-18` 说明用法，`:10` 指向 `docs/空闲教室接口.md`（也是未跟踪文档，应成对提交） |
| 已删除的 tracked 文件（9 个） | 见 4.2 | 已确认 0 残留引用，可随分支提交删除 |

### 7.2 已被 gitignore 的本地垃圾（可安全删除，不影响仓库）

| 位置 | 规模/内容 | 建议 |
|---|---|---|
| 根目录截图 | `.tmp_s1.png`…`.tmp_s52.png`、`.tmp_now3.png` 等 64 张 png | 删除 |
| 根目录日志/输出 | 71 个 `*.log`（`_tmp_b*.log`、`_tmp_zx.log` 2.4 MB、`_tmp_build*.log`、`build_*.log`、`flutter_run*.log` 等）、5 个 txt（含 `_tmp_log_1793761819384.txt` 3.0 MB、`_tmp_zxzx_log2.txt` 2.3 MB）、5 个 xml（UI dump） | 删除；根目录文件类垃圾合计 **26.59 MB** |
| 根目录临时 dart（3 个） | `_tmp_audit.dart`、`_tmp_dump.dart`、`_tmp_verify.dart`（121 行，引用已删服务） | 删除（旧 analyze 的 9 条 error 来源） |
| `_tmp_rs/` | 2,524 文件 / 26.6 MB：`cookies.json`、`cookies2/3.json`、`challenge_cookie.txt`、`challenge.html`、`get_challenge.js` 等 | 删除（含登录态材料，按 .gitignore 既有安全原则不应留在机器上） |
| `_tmp_sdenv/` | 8,134 文件 / 54.49 MB（node 运行环境） | 删除 |
| `_tmp_shots/` | 21 文件 / 4.07 MB（联调截图） | 删除 |
| `.tmp_diag/` | 13 文件 / 2.69 MB | 删除 |
| `build/` | 18,255 文件 / 3.56 GB | `flutter clean`（gitignore 已覆盖，仅占磁盘） |

### 7.3 未跟踪且**未被** gitignore 的本地文件（需决策）

| 文件 | 大小 | 判断 | 建议 |
|---|---|---|---|
| `.tmp_analyze_baseline.txt` | 12.7 KB | 陈旧 analyze 基线（含幽灵文件告警 + 坏脚本报错） | 删除 |
| `.tmp_test_baseline.txt` | 357 KB | 陈旧 test 输出 | 删除 |
| `.tmp_ui_live.xml`、`.tmp_ui_login.xml` | 22.1 / 10.9 KB | 本地 UI 层级 dump | 删除并补 ignore |
| `docs.zip`、`tool.zip` | 372 KB / 1.27 MB | 目录打包副本（内容与工作区重复；若有独有内容请先核对） | 删除并补 ignore |
| `tool/_d.html`、`tool/_w.html` | 2.4 KB / 56 B | 抓取的校内页面（按 .gitignore:74-77 的原则，此类可能含 Cookie/正文，不入库） | 删除并补 ignore |
| `tool/_hunk_edit.py` | 3.3 KB | 本地补丁辅助脚本 | 移入临时目录或补 ignore |
| `tool/_probe_*.py`（10 个） | 共约 19.8 KB | 一次性探测脚本（`_probe_after_ticket`、`_probe_sso_chain*`、`_probe_vpn_*` 等）。注意仓库**已跟踪**多份 `*_probe.py`（如 `tool/cas_client_probe.py`），需要作者统一口径 | 二选一：整理成正式工具提交，或补 ignore（见 7.4 的 `!` 例外） |
| `tool/scan_air_sensor.py` | 4.8 KB | 局域网空气传感器扫描，与本 App 无关 | 删除或补 ignore |
| `tool/free_classrooms.py` | 35 KB | 正式工具 | **提交**（见 7.1） |
| `tool/.cas_session*.json`、`.ecard_session.json*`、`.free_classroom_session.json`、`.yff_session.json`、`exam_info_key.local` | 共约 6 KB | 会话缓存/密钥，**已 gitignore** | 保留在本地可用，但不要提交；不使用时删除 |
| `tools/__pycache__/` | 若干 pyc | Python 缓存，其中 `*.pyc` 已被忽略、目录未显式忽略 | 补 `__pycache__/` 规则（见 7.4） |

> 注：`.codeartsdoer/` 自带 `.gitignore`（内容 `*`）已自我忽略；`.workbuddy*`/`.codebuddy` 已被现有规则覆盖；`_tmp_rs`/`_tmp_sdenv`/`_tmp_shots`/`_tmp_audit`（本报告目录）由 `/.gitignore:75 /_tmp_*` 覆盖。

### 7.4 `.gitignore` 建议补充规则

现有 `/.tmp_*.png`、`/.tmp_s*.png` 只覆盖图片，遗漏了 `.tmp_*.txt` / `.tmp_ui_*.xml`；建议合并为：

```gitignore
# 根目录本地临时文件（替代现有 /.tmp_*.png 与 /.tmp_s*.png 两条）
/.tmp_*
# 目录打包副本（docs.zip / tool.zip）
/*.zip
# Python 本地缓存
__pycache__/
# tool/ 下一次性探测脚本与抓取的校内页面（含 Cookie/正文，按本文件既有原则不入库）
/tool/_probe_*.py
# 已在库中的正式探测脚本，保留跟踪（若决定把 _probe_*.py 全部 ignore，请先确认这一条）
!/tool/_probe_channel_sites.py
/tool/_*.html
/tool/_hunk_edit.py
/tool/scan_air_sensor.py
```

补充说明：

- **不要**忽略 `tool/free_classrooms.py`（应提交）。
- `_tmp_rs`、`_tmp_sdenv`、`_tmp_shots`、`_tmp_*.dart`、`_tmp_*.log` 已被现有 `/_tmp_*` 与 `*.log` 覆盖，无需重复添加。
- 若决定把 `tool/_probe_*.py` 全部作为「本地脚本」处理，需注意 `tool/_probe_channel_sites.py` 是**已跟踪**文件——.gitignore 不影响已跟踪文件，但建议加 `!` 例外或把它挪进正式脚本目录，避免以后误删/误忽略。

### 7.5 其他结构性问题（不算垃圾，供规划参考）

1. 根目录同时有 `tool/` 与 `tools/`（`tools/` 仅 1 个 tracked 脚本），建议合并（4.5）。
2. `harmonyos_app/lib` 与 `lib` 的 131 个分叉文件需要同步策略（4.3）。
3. `lib/services/graduate_login_page.dart` 是页面职责却放在 services/，与 `lib/views/` 的分层约定不一致。
4. 本报告与被引用的审计脚本都写在 `_tmp_audit/`（已被 `/_tmp_*` 忽略），不会弄脏工作区。

---

## 附录 A：审计口径与可复现脚本

本报告的全部数据由以下只读脚本生成（均在 `_tmp_audit/`，gitignore 覆盖）：

| 脚本 | 作用 | 关键产物 |
|---|---|---|
| `_tmp_audit/audit.py` | import 图、可达性、顶层声明、词频、TODO、依赖、重名、残留引用 | `reach3.json`、`unused_api3.json`、`pkg3.json`、`todo3.json`、`cn3.json`、`residual3.json` |
| `_tmp_audit/followup.py` | 仅从 App 入口可达性（排除 test 保活）、条件导入三件套分组 | 控制台输出（结论：仅 web_proxy 三件套 0 分支 import；无「只有测试引用的 lib 文件」） |
| `_tmp_audit/methodscan.py` | 类成员方法级死代码扫描 | `dead_methods.json`（29 个候选，均 ≤9 行） |
| `_tmp_audit/drift.py` | `harmonyos_app/lib` 与 `lib` 的逐文件 md5 对比 | 控制台输出（4.3 的数字） |

**口径/局限**：

- 仅静态分析，未运行 `flutter analyze`/`test`/构建；`flutter analyze` 的 3 条 lib 告警按「文件不存在」判定为幽灵记录。
- "引用"指 dart 源码中的 import/export/part 与标识符出现（已剔除注释），不含反射/字符串动态加载（本仓库无此类机制；资源文件另计）。
- 词频法对「扩展方法的隐式调用」天然不敏感，因此第 3 节对两个 extension 做了人工复核并排除。
- 行数为文件物理行数（含空行）；`main.dart` 无 import 是入口约定，不算死文件。

## 附录 B：关键证据索引（file:line）

- 死文件：`lib/services/web_proxy_bootstrap.dart:1-2`、`web_proxy_bootstrap_web.dart:9-11`（`ensureWebProxyReady`）、`web_proxy_config_stub.dart:26-28`、`web_proxy_config_web.dart:36-68`、活文件 `web_proxy_config.dart:38-81`（`:44` `kIsWeb` 分支）。
- 未使用函数：`lib/widgets/text_fit.dart:106-124`、`lib/views/course_color_sets_page.dart:674-681`、`lib/app/course_color_shading.dart:120-125`、`lib/repositories/agenda_repository.dart:288-291`、`lib/models/course_color_override.dart:173-174`。
- 误判排除：`lib/services/diagnostic/alert_center.dart:78`（`level.needsAlert`）、`lib/views/network_diagnostic_page.dart:109,316-317`（`overall.label`/`status.label`）、`lib/background/background_sync_scheduler_stub.dart:17-18`（刻意保留常量的注释）。
- 依赖：`pubspec.yaml:49`（cupertino_icons）、`:80`（webview_flutter）、`:92-94`（shelf/shelf_static）、`:96-104`（flutter_launcher_icons 配置）、`analysis_options.yaml:24`（flutter_lints include）、`lib/main.dart` 入口。
- 幽灵文件：`.tmp_analyze_baseline.txt:22-24`（`campus_cats_page.dart:33/104/348`）；该文件共 34 issues（`lib/` 3、根 `_tmp_*` 11、`tool/` 20）。
- 残留引用：`_tmp_audit.dart:4,7`、`_tmp_dump.dart:4,7`、`_tmp_verify.dart:4,7`（引用已删除的 `mentor_roster_service.dart`）；lib/test/tool 的 592 个 dart 文件中 0 命中。
- 过时文档：`docs/Web代理.md:261-263`、`docs/会话生命周期与错误分类问题梳理.md:26`。
- 鸿蒙副本：`harmonyos_app/lib/**`（196 tracked）vs `lib/**`（395；131 同名分叉、201 缺失）。
