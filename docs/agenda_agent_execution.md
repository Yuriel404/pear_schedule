# 日程与待办（Agenda）Coding Agent 执行指令书

> **用途**：直接喂给 Coding Agent（Claude Code / Cursor / Codex / Gemini CLI），按阶段将 `feat/todo-schedule`（以分支最新提交为动态基线，当前 `62cd028`）从单机原型升级为完整可用的高校日程与待办服务。
> **执行方式**：按 `P0 -> P1 -> P2` 推进（已完成的 P0-2 前两条与 P0-3 保留不回滚，下一步直奔 P0-1，完成后复核 P0-2/P0-3 并补齐 P0-2 软删除 Undo，再顺序推进 P0-4、P0-5）；每完成一个子任务必须通过静态检查与对应测试后再进入下一项；每个 Phase 结束时暂停并输出阶段验收报告等待人工确认。

## 0. 已拍板架构决策与工程约定（Decisions Log）

以下 12 条已由项目负责人确认，执行过程中直接遵循，无需再次询问：

1. **账号分区与旧数据归属**：首次迁移旧 `agenda_entries_v1` 时，已登录正式学号归当前学号，未登录归 `guest`；登录后若检测到 `guest` 分区非空，弹一次「是否将游客日程并入本账号」确认框（事务将 `account_id` 改为当前学号并按 `id` 去重）；`demoSession` 独立落入 `demo` 分区，不参与旧数据迁移，退出演示或执行 `storageCleanup` 时清空。同步废除旧注释中「日程不按学号分档」的表述。
2. **Web 端（`course.njust.store`）存储双实现**：抽象统一接口 `AgendaRepository`，移动端（iOS/Android）与桌面端（Windows）使用 `DriftAgendaRepository`，Web 端保留 `PreferencesAgendaRepository`（键升级为 `agenda_entries_v2_<accountId>`，补齐软删除过滤与事务化回滚），并编写共享的 `AgendaRepositoryContractTest` 同时验证两个实现，确保行为一致。
3. **包体增长与桌面端支持**：接受引入 `sqlite3_flutter_libs` 带来的 APK 体积增长（约 28 MB -> 32 MB，分架构约 +1.5–2 MB）；Windows 桌面端纳入 Drift 支持，本地通知与桌面小组件在 Web / Windows 端统一走 no-op 平台降级。
4. **「每两周」与「单双周」口径**：P0 重复预设严格按 RFC 5545 `rrule` 的 `FREQ=WEEKLY;INTERVAL=2` 实现，UI 文案统一称「每两周」，不混称「单双周」；按学期教学周奇偶（1–25 周）过滤的「每单周 / 每双周」放到 P1 作为独立校园预设（无开学日期时隐藏）。
5. **待办「完成后按间隔生成下一次」**：采用「保留本次已完成记录（`done = true` + `completed_at = now`），新建一条下一次待办（继承标题、课程、提醒、重复配置）」方案，并支持取消勾选或 Undo 时撤回刚生成的下一次。
6. **`deadline_key` 预留策略**：P0-1 建表与 `AgendaEntry` 模型一次性预留可空字段 `deadline_key`，P0 阶段恒为 `null` 且不开放 UI，P1-2 再上线双日交互，避免二次 Schema 迁移。
7. **过期日程（`event`）与逾期（`todo`）分组口径**：`overdue` 仅包含 `isTodo && !done && date < today`；`today` 收紧为严格 `date == today`；已过去的日程（`isEvent && date < today`）从清单默认视图自然退出（可在时间轴回翻或通过搜索查看），不算逾期也不单独提醒。
8. **软删除覆盖范围**：「清空已完成」与单条删除统一走软删除（写入 `deleted_at`），均支持 4 秒 Undo 撤销与后续同步墓碑。所有常规查询、归档查询及 FTS5 检索在 Repository 层强制附加 `deleted_at IS NULL`（FTS5 通过触发器在软删除时移出索引、撤销时重建）。
9. **代码生成产物入库**：Drift 生成的 `*.g.dart` 提交入库，同时在 `.gitattributes` 添加 `*.g.dart linguist-generated=true` 以在 PR 中折叠 diff。
10. **测试目录规范**：严格跟随项目现有分目录结构（`test/models/`、`test/viewmodels/`、`test/data/`、`test/services/`、`test/widgets/`），不平铺在 `test/` 根目录。
11. **当前执行顺序**：保留分支上已完成的 P0-2（周条同步、死代码/注释清理）与 P0-3（逾期分组与顺延），立即执行 **P0-1**；P0-1 完成后复核 P0-2/P0-3 在新仓储下的兼容性并补齐 P0-2 第 3 条（软删除 + 4 秒 Undo），再顺序执行 P0-4、P0-5。
12. **动态代码基线**：以 `feat/todo-schedule` 分支最新提交（`62cd028` 及后续）为基线，提交信息携带任务编号（如 `feat(agenda): P0-1 ...`），在每个 Phase 结束时一次性同步更新 `docs/日程与待办实现说明.md`。

## 1. 不可破坏的架构红线

在修改任何代码前，先通读以下现状文件以对齐上下文：`lib/models/agenda_entry.dart`、`lib/models/agenda_schedule_link.dart`、`lib/repositories/agenda_repository.dart`、`lib/viewmodels/agenda_view_model.dart`、`lib/widgets/day_agenda_view.dart`、`lib/widgets/agenda_editor_sheet.dart`、`lib/views/agenda_page.dart`、`lib/views/schedule_page.dart`、`lib/widgets/schedule_grid.dart`、`lib/app/app_scope.dart`。

**以下 6 条红线严禁破坏：**

1. **保持统一模型**：日程（`event`）与待办（`todo`）继续共用 `AgendaEntry`，禁止拆分成两套割裂的表与 ViewModel。
2. **保持课程解耦口径**：课程关联继续只存 `courseKey`（`code:<课程号>` 或 `name:<课名>|<教师>`）与 `courseTitle` 快照；教务删课或改课后历史条目不得丢失。
3. **保持跨零点与日期校验口径**：跨零点日程继续以 `endMinute > 1440`（上限 `2880`）表达并在次日切出 `carry-<id>` 块；`parseDateKey` 必须继续拒绝 `2026-02-31` 等自动进位的非法日期。
4. **零数据丢失迁移**：从 `SharedPreferences`（键 `agenda_entries_v1`）迁移至新存储时必须幂等、可重入，且迁移成功后保留旧键备份至少 7 天，禁止直接清空旧数据。
5. **账号严格隔离**：所有读写、提醒排程、搜索、小组件数据均必须绑定 `accountId`（正式学号 / `guest` / `demo`），并接入 `app_scope.dart` 的 `storageCleanup`。
6. **禁止静默降级或伪造测试**：不要跳过 `dart analyze` 警告，不要用空测试占位，涉及系统权限（通知/精确闹钟）必须提供明确的降级路径与 UI 引导。

## 2. Agent 工作协议（每个子任务强制循环）

1. **先读后改**：定位该子任务涉及的所有文件与调用点，列出变更文件清单。
2. **小步实现**：只实现当前子任务范围，不顺手重构无关模块。
3. **补齐测试**：新增核心逻辑（迁移、双实现契约、逾期、重复展开、提醒窗口裁剪、跨零点）必须配单元测试；关键交互配 Widget 测试。
4. **本地门禁**：每次提交前依次执行：
   * `dart run build_runner build --delete-conflicting-outputs`（若修改了 Drift 表结构，并将生成的 `*.g.dart` 一并提交）
   * `dart analyze`（要求 0 error、0 新增 warning）
   * `flutter test`（相关测试全部通过）
5. **汇报格式**：每完成一个子任务，输出「改动文件 / 核心实现 / 测试结果 / 遗留风险」四行摘要。

## 3. 依赖与数据表契约（在 P0-1 一次性落位）

### 3.1 推荐新增依赖（`pubspec.yaml`）

| 阶段 | 包名 | 用途 |
| --- | --- | --- |
| P0 | [drift](https://pub.dev/packages/drift) + `drift_flutter` + `sqlite3_flutter_libs` + `drift_dev` + `build_runner` | iOS / Android / Windows 响应式 SQLite 持久化、类型安全查询流、Schema 迁移与 FTS5 检索 |
| P0 | [flutter_local_notifications](https://pub.dev/packages/flutter_local_notifications) + `timezone` | iOS / Android 本地定时通知与点击深链（Web / Windows 走 no-op） |
| P0 | [rrule](https://pub.dev/packages/rrule) | RFC 5545 重复规则解析与区间展开 |
| P2 | [home_widget](https://pub.dev/packages/home_widget) | iOS WidgetKit / Android Glance 桌面小组件数据桥接（Web / Windows 走 no-op） |

### 3.2 Drift 四表结构（`lib/data/agenda_database.dart`）

| 表名 | 必备字段 | 索引与约束 |
| --- | --- | --- |
| `agenda_entries` | `id (TEXT PK)`, `account_id (TEXT)`, `kind (TEXT)`, `title (TEXT)`, `note (TEXT)`, `location (TEXT)`, `date_key (TEXT NULL)`, `deadline_key (TEXT NULL)`, `start_min (INT NULL)`, `end_min (INT NULL)`, `all_day (BOOL)`, `priority (INT DEFAULT 0)`, `done (BOOL DEFAULT FALSE)`, `course_key (TEXT)`, `course_title (TEXT)`, `rrule (TEXT NULL)`, `exdates_json (TEXT DEFAULT '[]')`, `created_at (INT)`, `updated_at (INT)`, `completed_at (INT NULL)`, `deleted_at (INT NULL)`, `version (INT DEFAULT 1)` | 联合索引 `(account_id, date_key, deleted_at)`、`(account_id, course_key, done)`；建立 FTS5 虚表索引 `title, note, location, course_title`（触发器保证 `deleted_at IS NOT NULL` 时移出索引） |
| `agenda_reminders` | `id (TEXT PK)`, `entry_id (TEXT FK)`, `offset_minutes (INT NULL)`, `absolute_at (INT NULL)`, `os_notification_id (INT)`, `fired (BOOL DEFAULT FALSE)` | 外键级联删除；单条目支持多条提醒 |
| `agenda_subtasks` | `id (TEXT PK)`, `entry_id (TEXT FK)`, `title (TEXT)`, `done (BOOL DEFAULT FALSE)`, `sort_order (INT)`, `updated_at (INT)` | 外键级联删除；单条目上限 20 条 |
| `agenda_recurrence_overrides` | `entry_id (TEXT FK)`, `instance_date_key (TEXT)`, `override_title (TEXT NULL)`, `override_start_min (INT NULL)`, `override_end_min (INT NULL)`, `override_location (TEXT NULL)`, `done (BOOL NULL)`, `completed_at (INT NULL)`, `cancelled (BOOL DEFAULT FALSE)`, `updated_at (INT)` | 复合主键 `(entry_id, instance_date_key)` |

## 4. Phase 0（P0）：可用闭环与工程债清零

> **阶段目标**：补齐持久化可靠性、多端兼容存储、账号隔离、逾期可见性、准时提醒与周期重复，并清零现有代码债。完成后即可作为「本地完整可用版」发版。

### Task P0-1：存储层升级（Drift + Web 双实现）与账号隔离（下一步立即执行）

* **目标文件**：新增 `lib/data/agenda_database.dart`、`lib/data/agenda_database.g.dart`、`lib/data/agenda_legacy_migrator.dart`、`lib/repositories/drift_agenda_repository.dart`、`lib/repositories/preferences_agenda_repository.dart`；重构 `lib/repositories/agenda_repository.dart` 为抽象接口；修改 `lib/models/agenda_entry.dart`（预留可空 `deadlineKey`、软删除 `deletedAt`、`updatedAt`、`version`）、`lib/app/app_scope.dart`、`.gitattributes`。
* **具体要求**：
  1. 在 `AgendaRepository` 接口上提供统一 CRUD、批量软删除（含「清空已完成」）、恢复软删除、`Stream` 监听及游客数据合并方法 `mergeGuestIntoAccount(String targetAccountId)`。
  2. 非 Web 平台使用 `DriftAgendaRepository` 实现四表与 FTS5 触发器；Web 平台使用 `PreferencesAgendaRepository`（按 `agenda_entries_v2_<accountId>` 分键存储，写盘失败回滚内存，查询过滤 `deletedAt == null`）。
  3. 实现 `AgendaLegacyMigrator`：首次打开且非 `demo` 分区时，若存在旧键 `agenda_entries_v1` 且未迁过，已登录则归入当前学号、未登录归入 `guest`；写入全局迁移标记 `agenda_legacy_v1_migrated`，保留旧键备份 7 天不立即删除。
  4. `demoSession` 强制使用 `accountId = 'demo'`，不读取也不迁移 `agenda_entries_v1`，退出演示或触发 `storageCleanup` 时清空 `demo` 分区。
  5. 登录正式学号后若检测到 `guest` 分区存在未删除条目，弹一次「是否将游客日程并入本账号」确认框，确认后事务迁移并按 `id` 去重。
  6. 在 `app_scope.dart` 的 `storageCleanup` 中登记清理回调（清除对应分区数据与挂起通知）；在 `.gitattributes` 添加 `*.g.dart linguist-generated=true`。
* **验收标准**：`test/data/agenda_repository_contract_test.dart` 同时通过 Drift（内存库）与 Preferences 双实现；`test/data/agenda_legacy_migrator_test.dart` 覆盖坏 JSON、跨零点、幂等重入与 `demo` 隔离；切号 A/B/guest/demo 零串号。

### Task P0-2：既有 Bug、死代码清理与软删除 Undo（前两条已完成，P0-1 后补第 3 条并复核）

* **目标文件**：`lib/views/agenda_page.dart`、`lib/widgets/day_agenda_view.dart`、`lib/viewmodels/agenda_view_model.dart`。
* **具体要求**：
  1. **周条双向同步（已完成，P0-1 后复核）**：监听 `selectedDate` 变更，跳日或切回时间轴时同步滚动周条至目标周。
  2. **清理死代码与注释（已完成，P0-1 后复核）**：修正 `selectedDayTimedEntries` / `selectedDayAllDayEntries` 注释、移除 `_buildBlock` 不可达死分支、补充跨零点文案差异注释，并清除「不按学号分档」旧注释。
  3. **软删除与 4 秒 Undo（P0-1 后补齐）**：单条删除与「清空已完成」均改为软删除并弹出 4 秒带「撤销」按钮的 Snackbar，点击撤销恢复 `deletedAt = null` 并重排提醒。
* **验收标准**：删除单条或清空已完成后 4 秒内点击撤销可完整恢复，且不会在检索/归档中出现已软删除条目。

### Task P0-3：逾期独立分组与一键顺延（已完成，P0-1 后按最终口径复核）

* **目标文件**：`lib/viewmodels/agenda_view_model.dart`、`lib/views/agenda_page.dart`、`lib/widgets/schedule_grid.dart`。
* **具体要求**：
  1. 复核 `buildGroups()` 口径：`overdue` 严格为 `isTodo && !done && date < today`；`today` 严格为 `date == today`；已过期日程（`isEvent && date < today`）不进入 `overdue` 也不留存在 `today`（从默认清单视图自然退出）。
  2. 清单视图 `已逾期 (N)` 使用警示红色调，标注「已逾期 X 天」，右侧提供「全部顺延至今天」单事务批量更新与可撤销提示。
  3. 课表页 `_CourseTodoDot` 在存在逾期未完成待办时实心点优先显示警示红。
* **验收标准**：`test/viewmodels/agenda_view_model_test.dart` 验证昨日待办进 `overdue`、昨日日程不进 `today` 也不进 `overdue`、一键顺延后全部归入 `today`。

### Task P0-4：滚动窗口本地提醒排程引擎

* **目标文件**：新增 `lib/services/agenda_reminder_scheduler.dart`、`lib/widgets/reminder_permission_banner.dart`；修改 `lib/widgets/agenda_editor_sheet.dart`、`lib/app/app_scope.dart`。
* **具体要求**：
  1. 封装 `AgendaReminderScheduler`，在 iOS / Android 上基于 [flutter_local_notifications](https://pub.dev/packages/flutter_local_notifications) 与 `timezone` 排程本地通知；Web / Windows 平台走 no-op 实现不报错。
  2. **规避 iOS 64 条上限**：鉴于 iOS [UNUserNotificationCenter](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter) 仅允许单 App 挂起 64 条本地通知，排程器实现「7 天滚动窗口」，按触发时间升序仅排程未来 7 天内的前 **56 条**（预留 8 条余量），每次 App 回到前台、切换账号、条目增删改或勾选完成时触发全量差量对账重排。
  3. **适配 Android 14 权限策略**：Android 14+ 的 [SCHEDULE_EXACT_ALARM](https://developer.android.com/about/versions/14/changes/schedule-exact-alarms) 默认拒绝；未获精确闹钟权限时自动降级为非精确提醒（`inexactAllowWhileIdle`），并在日程页顶部显示一次性可关闭的 `ReminderPermissionBanner` 引导跳转系统设置。
  4. 编辑器新增提醒选择器：支持「无 / 准点 / 提前 5 分钟 / 提前 15 分钟 / 提前 30 分钟 / 提前 1 小时 / 提前 1 天」及多提醒挂接；勾选完成、软删除或切号时自动取消关联系统通知。
  5. 点击系统通知通过 Payload 携带 `entryId` 深链跳转并高亮对应条目。
* **验收标准**：`test/services/agenda_reminder_scheduler_test.dart` 构造 120 条未来提醒，断言实际提交系统的挂起数 `<= 56` 且严格按时间升序；完成待办与软删除后对应通知被取消。

### Task P0-5：RFC 5545 重复规则引擎

* **目标文件**：新增 `lib/services/agenda_recurrence_engine.dart`、`lib/widgets/recurrence_picker_sheet.dart`；修改 `lib/viewmodels/agenda_view_model.dart`、`lib/widgets/agenda_editor_sheet.dart`。
* **具体要求**：
  1. 引入 [rrule](https://pub.dev/packages/rrule) 解析 `agenda_entries.rrule`，P0 预设为：「不重复 / 每天 / 工作日 / 每周 / 每两周（`INTERVAL=2`）/ 每月 / 自定义」（文案明确写「每两周」，不混称「单双周」）。
  2. **按区间惰性展开**：查询单日或某周时，在内存中展开该区间内的重复实例，过滤 `exdates_json`，并合入 `agenda_recurrence_overrides` 的单次修改/完成/取消状态。禁止预先往数据库写入无限条实例。
  3. **编辑与删除作用域弹窗**：修改或删除重复条目的某一次实例时，弹窗选择「仅修改本次（写 override / exdate）」「修改本次及此后（截断旧系列 `UNTIL` + 新建系列）」「修改整个系列」。
  4. **待办「完成后按间隔生成下一次」**：勾选完成时保留本次已完成记录（`done = true`），并事务新建一条按间隔顺延的新待办；取消勾选或 Undo 时自动撤回刚生成的下一次条目。
* **验收标准**：`test/services/agenda_recurrence_engine_test.dart` 覆盖每周/每两周展开、单次覆写、单次取消、跨零点重复次日切片、闰日与「完成后生成下一次」及其撤销闭环。

> **Phase 0 结束门禁**：执行 `dart analyze` + `flutter test`，同步更新 `docs/日程与待办实现说明.md`，汇总 P0 全部变更与测试报告，等待人工确认后再启动 Phase 1。

## 5. Phase 1（P1）：效率体验与 UI/UX 全面升级

> **阶段目标**：对齐 TickTick、Todoist 与 Structured 的高效排程体验，消除课间高频录入与时间轴操作的摩擦。

### Task P1-1：视觉四态编码与触控热区无障碍修正

* **目标文件**：`lib/widgets/day_agenda_view.dart`。
* **具体要求**：
  1. **四态视觉区分**：课程块维持实心底色；普通日程维持浅底 + 3px 左侧竖条；时间块待办维持白底 1px 描边 + 左侧勾选圈；带 `deadlineKey` 的硬性截止或考试在顶部全天区以警示红边框高亮置顶。
  2. **触控热区达标**：将 `kAgendaMinBlockHeight` 从 `24` 调整为 `28`，并在块点击区与待办勾选圈外层包裹透明热区扩展，确保实际可点击区域满足 [Apple HIG（44×44pt）](https://developer.apple.com/design/human-interface-guidelines/buttons) 与 [Material Design 3（48×48dp）](https://m3.material.io/foundations/designing/structure)。
  3. **短时块信息层级**：高度 `28–44px` 时采用单行横向排布「`HH:MM` + 标题」，不再丢弃时刻；高度 `>= 48px` 时显示「时刻 + 标题（最多 2 行）+ 地点/课程胶囊」。
* **验收标准**：15 分钟短块既能一眼看到开始时刻，又可单手准确点击与勾选；深浅色模式下文字对比度 `>= 4.5:1`。

### Task P1-2：零摩擦快捕（Quick Add）、双日截止与校园单双周预设

* **目标文件**：新增 `lib/widgets/agenda_quick_add_sheet.dart`；升级 `lib/widgets/agenda_editor_sheet.dart`、`lib/views/agenda_page.dart`、`lib/services/agenda_recurrence_engine.dart`。
* **具体要求**：
  1. **快捕替代两段菜单**：单击 FAB 直接弹出贴合键盘顶部的 `AgendaQuickAddSheet` 并自动聚焦标题输入框；下方横向快捷胶囊支持一键切换「待办/日程、今天/明天/下周一、关联课程、优先级、提醒、重复」，回车即保存；点击「展开详情」或长按 FAB 进入完整表单。
  2. **启用 `deadlineKey`（执行日与截止日分离）**：借鉴 [Todoist Deadlines](https://www.todoist.com/help/todoist/features/introduction-to-deadlines-in-todoist-uMqbSLM6U)，待办支持同时设置 `dateKey`（计划哪天做）与 `deadlineKey`（硬性截止日），时间轴在执行日展示时间块，在截止日顶部区展示截止提醒。
  3. **优先级与子任务**：支持 P1–P4 四级优先级（清单支持按优先级/时间排序）；编辑器支持增删改排子任务（上限 20 条），列表与时间轴卡片展示 `已完成/总数` 进度微标。
  4. **校园单双周预设**：在已设置开学日期的前提下，重复选择器追加「每单周（教学周）/ 每双周（教学周）」校园预设，展开时结合教学周奇偶过滤；无开学日期时隐藏。
* **验收标准**：从点击 FAB 到保存一条带日期与提醒的待办不超过 3 次点击。

### Task P1-3：拖拽排程、边缘调时长与全局收件箱抽屉

* **目标文件**：`lib/widgets/day_agenda_view.dart`、新增 `lib/widgets/unscheduled_inbox_sheet.dart`、`lib/views/agenda_page.dart`、`lib/views/schedule_page.dart`。
* **具体要求**：
  1. **时间轴块长按拖拽**：长按任意日程/待办块 `300ms` 触发触觉反馈浮起，纵向拖动按 15 分钟步进吸附（慢速或微调 5 分钟），顶部实时悬浮显示起止时刻气泡，松手写库并重排提醒。
  2. **底部手柄拉伸时长**：选中块底部显示拖动手柄，向下/向上拉伸调整 `endMinute`（允许拖过 24:00 自动进入跨零点态）。
  3. **全局未安排收件箱**：将现有仅在时间轴显示的静态横条升级为可展开的半高抽屉 `UnscheduledInboxSheet`（时间轴、清单、课表日视图均可一键唤起），支持将未安排待办直接拖入当日时间轴空档或一键「排入今天下一个空档」。
  4. **清单滑动手势**：清单行支持右滑完成/顺延 1 天、左滑软删除（带 4 秒撤销）。
* **验收标准**：长按拖拽与拉伸在 60fps 下流畅无卡顿，松手后重叠分列 `_layoutColumns` 实时重排。

### Task P1-4：全文检索、筛选归档与双页面导航收敛

* **目标文件**：新增 `lib/views/agenda_search_page.dart`；重构 `lib/views/schedule_page.dart` 与 `lib/views/agenda_page.dart`。
* **具体要求**：
  1. 在日程页 AppBar 增加搜索入口，移动端/桌面端基于 Drift FTS5 索引（Web 端基于内存子串匹配）实现标题、备注、地点、课程名检索，严格排除 `deleted_at IS NOT NULL`，支持按「类型 / 课程 / 优先级 / 状态（未完成/已完成/已归档）」筛选。
  2. 已完成超过 30 天的待办自动归入「已归档」，不拖慢主清单渲染，但可通过搜索找回。
  3. 将 `SchedulePage` 的 `_dayMode` 状态持久化至偏好设置，抽离共享的日导航头部组件，统一课表日视图与日程页的日期切换与未安排抽屉入口。
* **验收标准**：2,000 条历史数据下 FTS5 检索响应 `< 50ms`；重启 App 后课表页保持上次视图模式。

> **Phase 1 结束门禁**：执行全量 `dart analyze` + `flutter test` + 真机/模拟器手势走查，同步更新 `docs/日程与待办实现说明.md`，汇报后等待确认进入 Phase 2。

## 6. Phase 2（P2）：生态触达与多端同步

> **阶段目标**：打通锁屏/桌面高频触达与跨设备数据一致性，达到成熟商业产品完整度。

### Task P2-1：桌面与锁屏小组件

* **目标文件**：新增 `lib/services/agenda_widget_bridge.dart` + iOS WidgetKit / Android Glance 原生扩展代码（Web / Windows 走 no-op）。
* **具体要求**：
  1. 接入 [home_widget](https://pub.dev/packages/home_widget)，每次数据库事务提交或跨天时，异步写入一份精简 JSON（今日剩余课程 + 最近 5 条待办 + 逾期数）。
  2. 提供 `2×2`（下节课 + 最近 1 条待办）与 `4×2`（今日时间轴概览 + 快捷新增入口）两种尺寸。
* **验收标准**：App 内勾选待办后桌面小组件在 2 秒内刷新；点击小组件条目直达对应详情。

### Task P2-2：iCalendar（`.ics`）导入导出与系统日历桥接

* **目标文件**：新增 `lib/services/ics_codec.dart`、`lib/services/system_calendar_bridge.dart`。
* **具体要求**：
  1. 支持将当前学期日程与待办导出为标准 RFC 5545 `.ics` 文件（含 `VEVENT`、`RRULE`、`EXDATE`、`VALARM`）以及导入外部 `.ics`。
  2. 提供可选开关，将带时刻日程单向写入系统日历（iOS [EventKit](https://developer.apple.com/documentation/eventkit) / Android CalendarProvider），以独立日历分组名（如「校园日程」）隔离避免污染用户个人日历。

### Task P2-3：本地优先多端增量云同步

* **目标文件**：新增 `lib/services/agenda_sync_service.dart`（抽象 `AgendaSyncApi` 接口，先实现本地契约与 Mock 测试，再对接后端）。
* **具体要求**：
  1. 同步协议基于 `updated_at` 游标增量拉取 + 本地脏队列批量推送；删除通过 `deleted_at` 软删除墓碑传播，30 天后服务端与端侧按窗口 GC。
  2. 冲突策略采用字段级 Last-Write-Wins（比较 `version` 与 `updated_at`），同步合并完成后自动触发 `AgendaReminderScheduler.rescheduleAll()` 与桌面小组件刷新。
  3. 全功能保持离线可用，弱网或断网下队列持久化待联网后指数退避重试。

## 7. 最终交付质量门禁（Agent 提交前自检）

* [ ] `dart analyze` 输出 0 error、0 新增 warning。
* [ ] `flutter test` 100% 通过，且测试文件严格归位至既有分目录：
  * `test/data/agenda_repository_contract_test.dart`（Drift 与 Preferences 双实现共享契约）
  * `test/data/agenda_legacy_migrator_test.dart`（坏 JSON、跨零点、幂等重入、`guest`/`demo`/学号隔离）
  * `test/services/agenda_recurrence_engine_test.dart`（每两周、单次覆写/取消、跨零点重复、闰日、完成后生成下一次与撤销）
  * `test/services/agenda_reminder_scheduler_test.dart`（120 条截断至 56 条、完成与软删除取消、Android 14 降级、Web/Windows no-op）
  * `test/viewmodels/agenda_view_model_test.dart`（逾期独立分组、过期日程不留「今天」、一键顺延、软删除 Undo、账号切换）
  * `test/widgets/day_agenda_view_test.dart`（重叠分列、28px 短块横排与 44pt/48dp 热区、周条双向同步）
* [ ] 每个 Phase 结束时同步更新 `docs/日程与待办实现说明.md` 与 `docs/日程与待办设计.md`，确保文档与最新代码完全一致。