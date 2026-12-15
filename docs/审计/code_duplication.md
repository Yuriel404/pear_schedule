# 梨课程（njust_schedule）冗余代码与重复样式审计报告

- 审计对象：`lib/views/`（56 个文件，47,921 行）+ `lib/widgets/`（56 个文件，15,619 行），合计 63,540 行；另抽查 `lib/app/app.dart`、`lib/data/`、`lib/models/`。
- 方法：只读静态分析（read/grep/glob + 正则聚合统计）。先用「归一化行集交集」和「连续相同行块」筛出候选，再逐块读代码确认；**只把逐字或近逐字（≥3 行连续相同）的重复计入清单**，仅骨架相似的不计入。
- 关键基线：`lib/app/app_colors.dart`（颜色令牌）、`lib/app/app.dart`（ThemeData：InputDecorationTheme / FilledButtonTheme / AppBarTheme）、`lib/app/motion_spec.dart`（动效）、`lib/widgets/app_dialog.dart`、`app_confirm_dialog.dart`、`list_skeleton.dart`、`course_query_widgets.dart`（已有共享件）。
- 本次审计不修改任何源码，不执行 flutter analyze/test。

---

## 1. 结论摘要（按价值排序）

1. **卡片容器是最大冗余**：约 110 处「Container + BoxDecoration + AppColors.card/cardSoft」卡壳，已漂移出 6 种规格（圆角 18×32、16×37、14×15、20×13、24+阴影×10、28+阴影×3）；其中 14 个文件的 5 行卡壳块逐字相同。→ 抽 `AppCard`（flat / elevated）+ `AppSectionCard`，预估 **-350~-450 行**，同时消除"同一张卡在不同页圆角不同"的视觉漂移。
2. **设置页体系整体重复**：`settings_page.dart`（2,473 行）里 9 个二级设置页重复同一套 `ListenableBuilder(settings) + Scaffold + AppBar(透明) + ListView(padding: 16/12/16/16+bottomSafePadding)`；单文件还有 15 处大卡壳、16 处 `fontSize:18/w700` 分节标题。→ `SettingsScaffold` + `SettingsCard`，预估 **-200 行**。
3. **提示条（Toast/SnackBar）各写各的**：全仓 99 处 `showSnackBar`、60 处 `hideCurrentSnackBar`；15 个页面各自实现 `_toast/_snack`，其中 **12 个文件的 4 行实现逐字相同**（`backup_page.dart:101`、`baidu_cloud_backup_card.dart:369`、`github_release_backup_card.dart:462`、`webdav_backup_card.dart:320`、`webvpn_page.dart:104`、`zxzx_consult_page.dart:237`、`zxzx_consult_ask_page.dart:206` 等）。→ `AppToast.show(context, message)`，**-180 行**，并统一 floating/fixed 行为。
4. **确认弹窗没走已有统一件**：已有 `showAppConfirmDialog`（`lib/widgets/app_confirm_dialog.dart:17`，15 处已用），但仍有 **22 处手写 `showDialog<bool>` + AlertDialog**（`schedule_share_page.dart` 单页 5 处手写 AlertDialog，`github_release_backup_card.dart` 2 处…）；另有 7 处 AlertDialog 的 8 行外壳逐字相同（登录页 3 处：`login_page.dart:2073/2155/2744`）。→ 收敛到 `showAppConfirmDialog`/`AppDialog`（P1）。
5. **空态/错误态 7 份私有实现**：`_Placeholder`×3（`experiment_page.dart:620`、`lost_found_page.dart:1072`、`zxzx_consult_page.dart:1724`，后两者 44 行仅差一个 `scrollable` 开关）、`_ErrorView`×3（`course_outline_page.dart:969`、`jiangyin_dorm_energy_page.dart:1843`、`study_room_page.dart:758`）。已有 `QueryEmptyState`（`course_query_widgets.dart:99`）却只被 2 个页面使用。→ `AppPlaceholder`。
6. **搜索框样式复制**：`lost_found_page.dart:242-264` 与 `zxzx_consult_page.dart:729-746` 的 InputDecoration 逐字相同；`mentor_info_page.dart:309-340` 与 `mentor_roster_page.dart:314-345` 的 `_buildSearchField` 29 行逐字相同；`employment_info_page.dart:135`、`library_page.dart` 结构相同。→ `AppSearchField`，**-120 行**。
7. **整段私有组件复制**：`_CardAction` 37 行逐字相同（`lost_found_page.dart:666-702` ≡ `zxzx_consult_page.dart:956-992`）；此外 `_ActionRow`（dorm/jiangyin）、`_StatusChip`、`_Metric`、`_BalanceCard`、`_ModeChip`、`_NoticeCard`、`_EditorCard`、`_FilterChip`、`_Panel`、`_SectionCard`(×5) 各 2~5 份。
8. **样式字面量绕过令牌**：`fontSize:` 1012 处（28 种字号，11.5/12.5/13.5 三个半号共 254 处）；`BorderRadius.circular` 451 处（22 种半径）；`EdgeInsets.*` 783 处；`Color(0x…)` 97 处，其中 **约 30 处是语义色**（红 `0xFFB42318`×12、绿 3 组、橙黄 3 组，散落 14 个文件）；**57 处 AppBar 显式 `backgroundColor: Colors.transparent` 是冗余**（`app.dart:230-238` 主题已全局透明）。
9. **工具函数重复且绕开了 models 层已有实现**：周次压缩 4 份（`WeekSpec.format` 已存在且被 9 处正确复用，但 `schedule_grid.dart:1108`、`classroom_schedule_page.dart:1422`、`course_query_widgets.dart:1310` 又各写一遍）；日期/时间格式化 10+ 份（`agenda_entry.dart:230 formatDateKey` 已存在）；`_describe(Object)` 错误文案提取 3 份（`baidu:384`/`webdav:307`/`github:469`）。
10. **三张云备份卡同构**：`baidu_cloud_backup_card.dart`（23KB）、`webdav_backup_card.dart`（20.6KB）、`github_release_backup_card.dart`（26.4KB）共享 OAuth 订阅、账号行、上传/恢复按钮对、toast、`CloudBackupRestoreSheet` 打开方式与错误占位（逐字相同块 10+ 处）。→ `CloudBackupProviderCard`（P1，预估 -250 行）。

---

## 2. 重复视觉组件清单

| # | 组件 | 出现位置（file:line） | 重复说明 | 建议收敛到 | 优先级 |
|---|------|----------------------|----------|------------|--------|
| V1 | 大卡壳（radius 24 + shadow blur18/offset(0,10) + padding18） | `background_settings_page.dart:198`、`calendar_export_page.dart:361`、`custom_courses_page.dart:1297`、`exams_page.dart:212`、`exam_score_settings_page.dart:301`、`network_diagnostic_page.dart:82`、`storage_cleanup_page.dart:136,174`、`clock_skew_notice.dart:74`、`exam_editor_dialog.dart:543` | 10 处 9 行装饰块逐字相同（x9 精确块），含 2 个私有类 `_EditorCard` / `_SectionCard` | `AppCard.elevated`（或 `AppSectionCard.elevated`） | **P0** |
| V2 | 设置大卡壳（radius16 + shadow blur18 + padding18） | `settings_page.dart:75,282,325,473,644,692,820,1344,1491,1591,1706,1842,2116,2251,2378`（15 处）；同类：`course_color_sets_page.dart:58`、`network_channel_settings_page.dart:112`、`screenshot_privacy_hint.dart:57` | settings_page 内 15 次完整重复；分节标题 `fontSize:18/w700` 又重复 16 次 | `SettingsCard`（= `AppCard.elevated` + 标题槽） | **P0** |
| V3 | 平卡壳 radius18 | 32 处，代表：`agenda_page.dart:374`、`background_sync_log_page.dart:85`、`backup_page.dart:810`、`baidu_cloud_backup_card.dart:404,461`、`calendar_export_page.dart:410`、`diagnostic_page.dart:441`、`exam_score_settings_page.dart:382`、`experiment_page.dart:240`、`feedback_group_page.dart:56`、`github_release_backup_card.dart:487`、`jiangyin_dorm_energy_page.dart:539`、`lost_found_page.dart:968,995`、`lost_found_publish_page.dart:314`、`scores_page.dart:805`、`zxzx_consult_page.dart:1146`、`edited_courses_section.dart` 等；**其中 14 个文件的「card+radius18+Column」5 行块逐字相同** | `AppCard.flat` + 统一内边距 | **P0** |
| V4 | 平卡壳 radius16 | 37 处（18 处带阴影），代表：`classroom_schedule_page.dart:818`、`course_selection_page.dart:729`、`dorm_energy_page.dart:690`、`exams_page.dart:197`、`free_classrooms_page.dart:237,552,606`、`mentor_profile_page.dart:506`、`mentor_roster_page.dart:416`、`schedule_share_page.dart:1096,1402`、`scores_page.dart:302`、`settings_page.dart:...` | 与 V2 规格只差阴影；卡片圆角 16/18 两套并存是最明显的漂移 | 同上，删掉 16 版本 | **P0** |
| V5 | 平卡壳 radius20 / radius14 | 20：`apps_page.dart:336`、`classroom_schedule_page.dart:61`、`course_outline_page.dart:451,573,619`、`course_selection_page.dart:856`、`dorm_energy_page.dart:389,626`、`free_classrooms_page.dart:76`、`jiangyin_dorm_energy_page.dart:1069,1249`、`semester_report_page.dart:730`、`course_query_widgets.dart:126`；14：`course_location_page.dart:804,877`、`course_selection_page.dart:223,368`、`github_release_backup_card.dart:787,814`、`login_page.dart:716,852`、`mentor_info_page.dart:346`、`mentor_profile_page.dart:426`、`scores_page.dart:866`、`cloud_backup_restore_sheet.dart:278`（共 15 处） | 同一职责又两档圆角 | 并入 `AppCard` 参数 | P1 |
| V6 | 分节卡 `_SectionCard` | `exam_score_settings_page.dart:285`、`jiangyin_dorm_energy_page.dart:1238`、`mentor_profile_page.dart:471`、`semester_report_page.dart:657`、`share_code_page.dart:481` | 5 个同名私有类：圆角 16/18/20、标题 14/15、内边距 16/18 各不相同 | `AppSectionCard`（title/subtitle/child/trailing） | P1 |
| V7 | 分节卡 `_Panel` | `widget_settings_page.dart:604`、`week_change_settings_page.dart:279` | card + 标题 + children 两处同构（另 `classroom_schedule_page.dart:808` 的 `_Panel` 是 cardSoft+border 变体） | 并入 `AppSectionCard` | P2 |
| V8 | 空态/错误态 | `_Placeholder`：`experiment_page.dart:620`、`lost_found_page.dart:1072`、`zxzx_consult_page.dart:1724`；`_ErrorView`：`course_outline_page.dart:969`、`jiangyin_dorm_energy_page.dart:1843`、`study_room_page.dart:758`；`_EmptyState`：`course_selection_page.dart:796` | lost_found 与 zxzx 的 `_Placeholder` 44 行逐字相同（只多 scrollable 分支）；错误态统一是「icon42 + 文案 + 重试按钮」 | `AppPlaceholder`（icon/title/message/action + error/empty 变体） | **P1** |
| V9 | 列表卡片操作行 `_CardAction` | `lost_found_page.dart:666-702`、`zxzx_consult_page.dart:956-992` | **37 行逐字相同** | `AppCardAction`（icon/label/onTap） | **P1** |
| V10 | 搜索框（含清空/搜索后缀） | `lost_found_page.dart:242-264` ≡ `zxzx_consult_page.dart:729-746`；`mentor_info_page.dart:309-340` ≡ `mentor_roster_page.dart:314-345`（29 行逐字）；`employment_info_page.dart:135`、`library_page.dart` 同结构 | 6 个页面重复同一套 InputDecoration（cardSoft 填充、无边框、focus accent 1.2、内边距 vertical:12） | `AppSearchField` | **P1** |
| V11 | 确认弹窗外壳 | 登录页 3 处 `login_page.dart:2073,2155,2744`；`app_confirm_dialog.dart:54`、`cet_ticket_guide_dialog.dart:36`、`semester_start_date_hint.dart:72`、`semester_sync_dialog.dart:52` | 7 处 AlertDialog 共享同一 8 行 prelude（card 底/透明 tint/radius28/padding 三元组），且 `FilledButton accentDeep+Colors.white` 样式重复 6 处 | `showAppDialog` / `showAppConfirmDialog` | **P1** |
| V12 | 状态胶囊 / 指标 / 余额卡等小件 | `_StatusChip`：`course_outline_page.dart:914`、`experiment_page.dart:552`；`_Metric`：`course_selection_page.dart:635`、`experiment_page.dart:581`、`jiangyin_dorm_energy_page.dart:1204`；`_BalanceCard`：`dorm_energy_page.dart:377`、`jiangyin_dorm_energy_page.dart:1054` | 同名同职责私有组件各 2~3 份，字号/圆角/颜色略有出入 | `AppStatusChip`/`MetricTile`/`BalanceHero` | P2 |
| V13 | 底部操作行 / 切换胶囊 / 通知卡 | `_ActionRow`：`dorm_energy_page.dart:489`、`jiangyin_dorm_energy_page.dart:1427`；`_ModeChip`：`agenda_page.dart:676`、`jiangyin_dorm_energy_page.dart:1279`；`_NoticeCard`：`dorm_energy_page.dart:674`、`share_code_page.dart:528`；`_EditorCard`：`custom_courses_page.dart:1288`、`exam_editor_dialog.dart:534` | 前两组几乎逐行相同；后两组只是包壳方式不同 | `AppActionRow`/`AppModeChip`/`AppNoticeCard`（可先合并有实际二份的） | P2 |
| V14 | 筛选 chip 两种实现 | `course_location_page.dart:336`（手写 Container 胶囊）、`zxzx_consult_page.dart:1523`（InputChip） | 同一职责「条件胶囊+删除」，实现完全不同；全仓 ChoiceChip 25 处、InputChip 4 处、FilterChip 8 处 | `AppFilterChip` + `chipTheme` | P2 |

> 卡壳规格统计（Container + BoxDecoration + AppColors.card/cardSoft 扫描）：约 110 处；圆角分布 16:37、18:32、14:15、20:13、24+阴影:10、28+阴影:3。另有 `BorderRadius.circular(999)` 胶囊 33 处、圆形/小圆角 chip 若干不计入。

---

## 3. 样式字面量统计表

| 表达式 | 出现次数 | Top 文件 / 分布 | 建议 |
|--------|---------:|-----------------|------|
| `fontSize:` | **1012**（`TextStyle(` 1040） | login 50、semester_report 48、settings 46、jiangyin 41、schedule_share 37、zxzx 33、schedule_grid 30；字号 28 种：12(199)、13(154)、11.5(134)、12.5(87)、14(85)、11(78)、15(47)、16(34)、13.5(33)、18(33)、17(17)、10.5(18)… | 新建 `AppTextStyles`（sectionTitle 15/w700、cardTitle 13/w700、body 12.5、caption 11.5…）。高频组合已固定：13/w700×16、15/w700×15、14/w700×13、18/w700×9、16/w700×8、12/w600(secondary)×13。**先替换重复最多的 6 个组合（约 61 处）** |
| `BorderRadius.circular(` | **451**，22 种值 | 12×77、16×63、18×62、14×59、999×33、10×28、20×19、8×16、24×12、28×12、22×11…；Top：login 28、settings 25、schedule_grid 22、classroom 22、semester_report 19 | `AppRadii`：card 18、small 12、field 14、pill 999、sheet 24/28。卡壳统一后此项自动下降约 150 处 |
| `EdgeInsets.*` | **783**（all 117 / symmetric 250 / only 163 / fromLTRB ~253） | all 值：18×33、14×20、12×17、16×10、10×9、24×6；`fromLTRB(14,14,14,14)`×8 | `AppSpacing`（4/8/12/16/18/24）+ 卡片内建 padding；页面级 `16,12,16,16+bottomSafePadding` 重复 21 处（settings 10 处）可抽 `AppPageBody` |
| `Color(0x…)`（views+widgets） | **97** | login 14、schedule_grid 12、course_color_sets 10、app_color_picker 10、library 9、network_diagnostic 6、score_report 5、classroom 4、diagnostic 4 | 拆开看：①色板/图表/选择器常量（app_color_picker 9、course_color_sets 10、schedule_grid 12 等）合理保留；②**约 30 处语义色应入令牌（14 个文件）**：`AppColors.danger`（`0xFFB42318`×12：`backup_page:915`、`baidu:545`、`diagnostic:432`、`github:581`、`login:1526/1696/1713`、`lost_found_publish:301-302`、`network_diagnostic:474,487`、`webvpn:390`）、`success`（`0xFF2E9E6B`×5 + `0xFF3E9C67`×3 + `0xFF2E7D32`×3）、`warning`（`0xFFB26A00`×5）、`orange`（`0xFFE0742F`×2：`lost_found:640`、`zxzx:932`） |
| `Colors.white` | 57（23 文件） | login 12、agenda/background_settings 各 5、schedule_grid 4、app_color_picker 4、zxzx 2、semester_report 2… | 抽查多为彩色底上的前景色/进度色（如 `background_settings_page.dart:256` 预览文字、`semester_report_page.dart:489` 按钮内 spinner），**不建议机械替换**；仅新增 `AppColors.onAccent` 供 FilledButton 用 |
| `AppBar(backgroundColor: Colors.transparent)` | **57（38 文件）** | settings 10、dorm 3、teacher_schedule/course_color_sets/employment/custom/zxzx/diagnostic/lost_found/campus_tools 各 2 | **纯冗余**：`app.dart:230-238` 与 `:282-290` 的 AppBarTheme 已设透明，删掉即可（P2，机械修改、风险低） |
| `BoxDecoration(` / `BoxShadow` | 301 / 45 | schedule_grid 21、settings 20、login 17、semester_report 13、schedule_share 12 | 随 `AppCard`/`AppSectionCard` 收敛 |
| `InputDecoration(` 自定义 border/fillColor | 46（全部 56 处中的 46 处、12 个文件） | jiangyin 9/9、backup_page 4/4、custom_courses 3/3、schedule_share 3/3、webdav 3/3、share_code 3/3；`border(Colors.transparent, 0)` 局部 helper 3 个文件 6 处（`lost_found_publish:273`、`zxzx_consult_ask:216`、`zxzx_consult:723`） | 主题已有 `InputDecorationTheme`（`app.dart:212-229/264-281`）；抽 `AppInput.field/search/` 变体，删除透明边框覆写 |
| `FilledButton.styleFrom(backgroundColor: …)` | 42；其中 `accentDeep + Colors.white` 6 处（`storage_cleanup:217`、`app_confirm:80`、`cet_ticket:109`、`semester_start_date_hint:118`、`semester_sync:111,133`） | — | 在 `filledButtonTheme` 增加 accent 变体或 `AppButtons.filled`，避免每处重写前景色 |
| `TextButton.styleFrom(foregroundColor: …)` | 25 | — | 同 `AppButtons.text`（P2） |
| `Duration(milliseconds:)` / `Curves.*` | 14 / 3 | 220ms×2、300ms×2，其余 60/120/240/250/320/350/800/900/1800/2200 各 1 | MotionSpec 覆盖率已很高，剩余多为定时器/特殊节奏，**P2 低优先** |
| `withValues(alpha:)` | 126 | 分散 | 保留（低价值） |

---

## 4. 复制粘贴逻辑清单

| # | 逻辑 | 出现位置 | 重复说明 | 建议 | 优先级 |
|---|------|----------|----------|------|--------|
| L1 | Toast / SnackBar 弹出 | 15 个页面自定义 helper：`agenda_page:595`、`backup_page:101`、`baidu:369`、`diagnostic_page:71`、`dorm:295`、`github:462`、`jiangyin:464`、`lost_found_publish:255`、`schedule_share:167`、`semester_report:303`、`webdav:320`、`webvpn:104`、`widget_settings:215`、`zxzx_ask:206`、`zxzx:237`；另有 42 处内联 `..hideCurrentSnackBar()..showSnackBar` 链（全仓 `hideCurrentSnackBar` 60 处、`showSnackBar` 99 处） | 12 个文件的 4 行实现逐字相同；`showSnackBar` 99 处、`hideCurrentSnackBar` 60 处 | `AppToast.show(context, msg)`；保留 `AppTheme.snackBarTheme` 的 floating 开关即可 | **P0** |
| L2 | 确认对话框 | 22 处手写 `showDialog<bool>`：`agenda_page:522`、`backup_page:440`、`dorm:238`、`github:258,430`、`jiangyin:442`、`lost_found:108,813`、`schedule_share:250,388,439,539`、`score_report:125`、`study_room_orders:56`、`webdav:230,273`、`webvpn:124,182`、`zxzx_ask:135`、`zxzx:156,202`、`agenda_editor_sheet:478` | 已有 `showAppConfirmDialog` 只用 15 处；`schedule_share_page` 一页 5 处 | 全部改用 `showAppConfirmDialog`（文本/危险色参数化） | **P1** |
| L3 | 设置二级页脚手架 | `settings_page.dart:795-2473` 内 9 个 `*SettingsPage`（DataPrivacy:795、TodayIndicator:1320、LocationDisplay:1467、NavBar:1560、AppCenter:1676、Theme:1818、TimelineGrid:2092、CourseCard:2227、ScheduleSync:2353） | `ListenableBuilder(AppScope.settings)`×9、`ListView(padding 16/12/16/16+bottomSafe)`×10、大卡壳×15、`AppBar(透明)`×10 | `SettingsScaffold(child)` + `SettingsCard(title, description, child)` | **P1** |
| L4 | 云备份卡三件套 | `baidu_cloud_backup_card.dart` / `webdav_backup_card.dart` / `github_release_backup_card.dart` | 逐字相同块：toast(`:369/:320/:462`)、`_describe(Object)`(`:384/:307/:469`)、上传/恢复按钮对(`baidu:554-561`≡`github:609-616`)、恢复 sheet 调用(`baidu:314`≡`webdav:191`≡`github:400`)、头像 errorBuilder(`baidu:655-657`≡`github:673-675`)、card 壳(`baidu:461`/`github:487`/`webdav:334`) | `CloudBackupProviderCard`（provider 抽象 + 账号区/按钮区/进度/toast 共用），3 文件预计各减 60~100 行 | **P1** |
| L5 | 导师目录两页 | `mentor_info_page.dart` / `mentor_roster_page.dart`（17.2KB / 17.1KB） | `_buildSearchField` 29 行逐字相同（309-340 / 314-345）；`_buildErrorCard` ~25 行几乎相同（342 / 347）；`_buildHeader` hero 卡同构；均含 skeleton→缓存→错误 的同一套加载状态机 | 抽 `MentorSearchField`/`MentorErrorCard`/`MentorHeroHeader` 三件；页面结构可保留（数据粒度不同） | P1 |
| L6 | 空态/错误态渲染 | 见 V8；另 `QueryEmptyState`（`course_query_widgets.dart:99`）只被 2 页用 | 同一「加载失败/无数据/未登录」三种态在 10+ 页面各写一遍 | `AppPlaceholder`（含 `error/empty/locked` 变体 + retry） | **P1** |
| L7 | 发布表单页 | `lost_found_publish_page.dart` 与 `zxzx_consult_ask_page.dart` | 精确块：toast(`256/207`)、InputDecoration 四行(`297/236`)、选图 OutlinedButton.icon 9 行(`634/484`)、提交 FilledButton 8 行(`665/594`) | `PublishFormScaffold`（标题/正文/图片/提交），两页各留字段差异 | P2 |
| L8 | 登录页弹窗外壳 | `login_page.dart:2073`（校园网）、`:2155`（邮箱）、`:2744`（单点会话） | 三个 AlertDialog 共享 8 行 prelude + 「图标+标题 Row」+「关闭 TextButton」 | 抽 `AppInfoDialog`（或复用 `AppDialog` with icon） | P2 |
| L9 | 设置行样式 | `settings_page.dart:875 _buildSwitchRow`（cardSoft+r12+Switch）；全仓 `Switch(` 16、`SwitchListTile(` 6 | 各设置页开关行结构不同（有的自绘、有的 SwitchListTile） | `AppSwitchRow(title, subtitle, value, onChanged)` | P2 |
| L10 | apps_page 未接入提示 | `apps_page.dart` 内 13 处 `ScaffoldMessenger` 链（`:755`、`:855`、`:1018`、`:1045`、`:1089`、`:1101`、`:1124`、`:1136`、`:1158`、`:1170`、`:1245`、`:1257`、`:1277` 等） | 「研究生系统暂未接入…」「请先设置开学日期」「入口已预留」反复出现 | `_showUnavailable(String label)` 一个方法收口，-30 行 | P2 |
| L11 | 手写异步状态机 | 15 个页面同时具备 `bool _loading/_busy` + `String? _error` + `Future<void> _load/_fetch`：`backup_page`、`baidu`、`dorm_energy`、`employment_info`、`experiment`、`github`、`jiangyin`、`library`、`lost_found`、`mentor_info`、`mentor_profile`、`mentor_roster`、`study_room_orders`、`webdav`、`zxzx_consult` | 每处 60~150 行的 try/catch/finally+setState 状态机；已有 `lib/viewmodels/` 但只覆盖部分页面 | 中期引入 `AsyncViewModel`/`AsyncValue` 基类（先做 2 个试点，不建议一次性迁移） | P2 |
| L12 | 加载态三种做法 | `ListSkeleton` 7 个页面使用（好）；裸 `CircularProgressIndicator` 61 处 / 36 文件；`StudyRoomSkeleton` 1 文件 | 同类列表页有的用骨架、有的用转圈 | `AppLoading`（统一尺寸/语义）或按页接骨架 | P2 |

---

## 5. 重复工具函数清单

| 职责 | 重复实现位置 | 建议 | 预估减少 |
|------|--------------|------|----------|
| 周次压缩文案（`1-5,7` → `第1-5、7周`） | | 已有正解 `WeekSpec.format`（`lib/models/week_spec.dart:64`，被 9 处正确复用）；重复实现：`schedule_grid.dart:1108-1132`（25 行）、`classroom_schedule_page.dart:1422-1439`（18 行）、`course_query_widgets.dart:1310-1327`（18 行 `formatWeeksLabel`） | 只保留 `formatWeeksLabel(List<int>)` 与 `WeekSpec.format(Set<int>)` 两个出口（前者加"第…周"外壳），删除另 3 份 | -60 行 |
| 节次区间文案（`第 8-10 节`） | `course_query_widgets.dart:1303 sectionRangeLabel`；`schedule_grid.dart:771 _formatSectionRange`、`:777` 又拼一个 `N-M节`；`course_override.dart:247 _sectionLabel`；`classroom_course_entry.dart:58 sectionLabel`；`course_location_filter.dart:58 sectionGroupLabel` | 收敛到 models 层单一 `sectionRangeLabel(start,count)`（含 `第 N-M 节` / `N-M节` 两种格式参数） | -20 行 |
| 日期/时间格式化（yyyy-MM-dd、HH:mm） | `settings_page.dart:629`、`share_code_page.dart:220,756`、`jiangyin_dorm_energy_page.dart:2028-2034`、`agenda_editor_sheet.dart:543`、`build_info_dialog.dart:127`、`webdav_backup_card.dart:628`、`classroom_schedule_page.dart:1361`、`network_diagnostic_page.dart:499`、`cloud_backup_restore_sheet.dart:402`；models 已有 `agenda_entry.dart:230 formatDateKey`；全仓 `padLeft(2,'0')` 38 处 | models 层补 `formatDateYmd` / `formatHm` / `formatDateTime`，页面全部复用；`formatDateKey` 直接使用 | -120 行 |
| 时钟↔分钟换算 | 已有 `lib/data/schedule_time_format.dart`（parseClockMinutes/formatClockMinute/formatClockRange）+ `models/section_clock.dart`；仍有 `jiangyin:2033 _formatClock`、`schedule_grid:788 _formatClockRange` 自行拼接、`share_code:756 _formatTime` | 统一走 `schedule_time_format` 三函数 | -20 行 |
| 异常文案提取 | `baidu_cloud_backup_card.dart:384`、`webdav_backup_card.dart:307`、`github_release_backup_card.dart:469` 三份相同 `error.toString().replaceFirst('Exception: ', '')` | 入 `lib/services/` 或 utils：`describeError(Object)` | -10 行 |
| 颜色透明/浅色派生 | `withValues(alpha:)` 126 处（0.13/0.15/0.18/0.55…）散落；无 `AppColors` 派生函数 | 低优先：只在 `AppCard`/`AppStatusChip` 内部收敛常用 alpha | P2 |
| 搜索防抖/筛选状态 | 各列表页 `_query` + `setState` 手写（lost_found、zxzx、mentor×2、employment、library） | 随 `AppSearchField` 一起提供受控回调即可，不必单独抽 | 随 V10 |

---

## 6. 建议的共享组件/令牌清单

| 新增名称 | 职责 | 预估替换处数 | 预估减少行数 | 优先级 |
|----------|------|-------------:|-------------:|--------|
| `AppCard`（flat / elevated / soft，参数 radius/padding/shadow） | 所有卡片容器底座 | ~110 | **-300~-400** | P0 |
| `AppSectionCard`（title/subtitle/trailing/child） | 分节卡；替换 `_SectionCard`×5、`_Panel`×2、设置大卡壳×15 | ~22 | -150 | P0 |
| `AppToast.show(context, message)`（+ `AppToast.error`） | 统一 SnackBar；替换 15 个 helper + 42 处内联链 | ~57 | **-180** | P0 |
| `SettingsScaffold` / `SettingsCard` / `AppSwitchRow` | 设置二级页脚手架与设置行 | ~30（9 页 + 16 卡 + 开关行） | -200 | P1 |
| `AppPlaceholder`（empty/error/locked + retry/action） | 空态/错误态 | ~12 | -200 | P1 |
| `AppSearchField`（hint/controller/onChanged/onSubmitted/clearable） | 搜索输入框 | 6 | -120 | P1 |
| `AppConfirmDialog` 统一入口（把 22 处手写收口） | 确认弹窗 | 22 | -250 | P1 |
| `CloudBackupProviderCard` + `CloudBackupProvider` 抽象 | 百度/WebDAV/GitHub 三卡共用账号/上传/恢复/进度/toast | 3 | -250 | P1 |
| `AppStatusChip` / `AppFilterChip` / `MetricTile` / `BalanceHero` / `AppActionRow` / `AppModeChip` / `AppNoticeCard` / `AppCardAction` | 小件收敛 | ~20 | -200 | P2 |
| `AppTextStyles`（sectionTitle/cardTitle/body/caption/label；6~8 个预设） | 收敛 fontSize 高频组合 | 先替换 60+，最终覆盖 1012 处 | -0（可读性/一致性收益） | P1 |
| `AppRadii` + `AppSpacing` | 圆角/间距令牌 | 451 / 783 处中的重复部分 | 随 `AppCard` 自动 -150 | P1 |
| `AppColors.danger/success/warning/orange/onAccent` | 语义色令牌 | ~30 | ~-30（并修复深浅色/自定义主题下对比度） | **P0（低风险高收益）** |
| models 层 `formatWeeksLabel/formatDateYmd/formatHm/sectionRangeLabel` | 格式化工具 | 20+ | -200 | P1 |

合计预估：**可安全删除/收敛约 1,500~1,900 行（占 lib/views+widgets 的 2.5%~3%）**，且视觉漂移点从 6 套卡壳/22 种圆角/28 种字号收敛到 2~3 套规格。

---

## 7. 不建议动的部分（避免后续误改）

1. **`AppColors` 默认紫值不要动**（`app_colors.dart:8-10` 的 `primary/primaryDeep/primaryTint`）：这是刻意保留的 1.1.8 品牌色，文件内注释已说明为何不能用 `colorScheme.primary`。本次"收敛"只针对 views/widgets 里散落的色值，不碰这份令牌。
2. **`lib/widgets/schedule_grid.dart`（3,414 行 / 151KB）的布局与时间轴逻辑不要为了行数合并**：课表重叠层、行高自适应、节次坐标是复杂领域逻辑；只允许把内部卡片的 `BoxDecoration` 替换为 `AppCard`。
3. **`lib/widgets/course_query_widgets.dart` 是既有正确示范**（"别人的课"两类查询共用结果面板/只读课表/周次筛选，3 个页面 import）：继续扩展它，而不是重写或再抽一层。
4. **`lib/app/motion_spec.dart` 与现有动效**：已集中时长/曲线，未收敛的仅 14 处 `Duration(milliseconds:)`（多为定时器、特殊节奏），继续改动收益低。
5. **数据型色值不算样式字面量**：`data/course_color_sets.dart`、`theme_preset_colors.dart`、`app_color_picker.dart` 的 HSV 常量、`score_report_page.dart` 的报表专用配色、`library_page.dart` 的暖色提示族（`0xFFFFD8A8` 等）属于内容/图表数据，不要硬塞进语义令牌。
6. **`login_page.dart` 的登录业务不要合并**：3,822 行/32 个私有类虽大，但 QR 登录、单点会话、IDS 失败提示各自独立；只合并 3 个弹窗外壳与 `_InfoTile/_SelectInfoTile` 分隔行。
7. **`Colors.white` 57 处不要机械替换**：抽查多为紫色 Hero/实心按钮上的前景色、spinner 色，语义正确；替换成 `onPrimary` 反而可能在自定义主题下变色。
8. **半号字号（11.5/12.5/13.5，共 254 处）不要先全局整数化**：直接改数值会造成大范围视觉回归；应先建 `AppTextStyles` 映射（视觉值不变），再逐页替换调用点。
9. **"高相似度但不是复制"的页面不要合并**，本报告已做逐块排除：`course_location_page` ↔ `teacher_schedule_page`（行集交集 52%，但连续相同块只有 ListenableBuilder 脚手架和列表尾）、`classroom_schedule_page` ↔ `free_classrooms_page`（58%，共享的是查询页通用外壳）、`settings_page` ↔ `widget_settings_page`（89% 交集来自 `SizedBox`/通用参数行）、`zxzx_consult_page` ↔ `zxzx_consult_ask_page`（51%，只共享 toast/卡壳）。只抽小部件，不合并页面。
10. **静态数据与文案文件**（`data/release_notes.dart` 40KB、`services/demo_data.dart` 等）不是重复代码，不动。

---

## 附：审计方法与局限

- 计数口径：正则匹配 + `Get-Content -Raw` 聚合，按文件统计；重复块用「去掉缩进后连续 ≥3 行（≥18 字符）完全相同且出现在 ≥2 个文件」判定，随后逐块 `read` 源码确认。
- 行集交集（如 52%/58%/89%）只用于缩小候选范围，**未直接作为重复结论**；上表所有条目均有逐字块或逐行读码证据。
- 未覆盖：`lib/services/`、`lib/viewmodels/` 内部重复（超出本次 views/widgets 范围）；未运行 analyze/test，类型级重复（如两份几乎相同的 model 转换器）可能仍存在。
- 行数预估为粗估（按"删除的重复块 - 新增共享件"计），用于排优先级，不作为验收指标。
