# 梨课程 · 交互与可用性审查报告（只读审计）

- 审计对象：`F:\Github\schedule`（包名 `njust_schedule`），当前工作区快照（HEAD `9bcf5df`，lib/ 下有未提交改动，行号以本次静态阅读为准）。
- 方法：read/grep/glob 静态阅读；**未运行** analyze/test/构建，**未修改** lib/、test/、docs/ 下任何文件。
- 标记约定：**【事实】**＝代码可直接证实；**【待真机】**＝需真机/模拟器验证的推测。
- 已有结论去重：`docs/无障碍设计调研报告.md` 已列的触控目标（`course_color_sets_page:318`、`dorm_energy_page:549`）、底部导航选中态语义、课表卡片无语义等，本报告只在“复核仍存在”处引用，不重复展开。

---

## 1. 结论摘要（≤10 条，按严重度）

1. **【P0·事实】Tab 切换会销毁并重建页面状态**：根页用 `AnimatedSwitcher` + `ValueKey(currentIndex)` 承载三个 tab，且全库无 `IndexedStack`/`KeepAlive`（grep 仅 `experiment_page:354` 一处 PageStorageKey）。切走再回来，课表滚动位置、单日视图开关、应用中心“编辑”态全部重置；**登录页正在输入的学号/密码与已生成的二维码轮询也会被销毁**（登录输入只在 `hasSavedCredentials` 时从存档回填）。
2. **【P0·事实】返回键与“双击课表”的导航语义有误**：根页全文件没有 `PopScope`/`WillPopScope`，任意 tab 按系统返回直接退出 App（中途填写的表单随之丢失）；同时双击底部“课表”会在 300ms 内触发“回到当前周”，快速连点切 tab 的用户会被静默改掉正在浏览的周次。
3. **【P1·事实】关键页面没有错误态/重试闭环**：`exams_page` 连错误态和下拉刷新都没有；`scores_page` 无错误态，仅整屏 spinner；`library_page` 错误只有一行灰字无重试按钮；课表页空态/未登录态没有“去登录/重试”按钮，只能靠用户猜到去下拉。同一 App 里另有多页（研讨室、教室课表、电费）是“错误文案+重试按钮”的完整实现，说明能力已有、只是没铺开。
4. **【P1·事实】破坏性操作确认策略不统一**：删除课程/重置调整/清理存储走统一确认框，但**退出登录**（清空已保存凭据与会话）、**清除开学日期**（直接影响周次推算）都是点一下立即执行；删除考试、放弃咨询草稿又用各自的裸 `AlertDialog`，未走统一组件。
5. **【P1·事实】课表手势隐藏且互相竞争**：整张课表外包 `GestureDetector(onHorizontalDragEnd)` 横滑换周（无任何视觉提示）；周视图“长按空档＝新建自定义课程”，单日视图却是“点按空档＝新建日程”；课表页同时叠加 `RefreshIndicator`（纵向）+ 长按 + 横滑 + 课程卡点按，冲突面大（【待真机】实际误触率）。
6. **【P1·事实】一批核心点击区远小于 44/48dp**：课表顶部“叠加/隐藏姓名”两个 16px 图标的可点区域约 18dp、周次栏“更多”按钮 32×32、应用中心“编辑”36dp、登录页“强制登录帮助 ?”32×32、“找回密码”约 30dp、馆藏分页两个箭头无 tooltip。
7. **【P1·事实】深色模式下错误文字对比度不足**：错误红写死 `Color(0xFFB42318)`（登录、备份、WebVPN、失物发布等 5 处），深色卡片/页面底色为 `#322E48`/`#3B3655`，估算对比度约 **2.2:1**，低于 WCAG AA 4.5:1；浅色下同理应改用主题 `colorScheme.error`。
8. **【P1·事实】应用中心未登录拦截只有重复 SnackBar**：8 个入口使用同一句“请先在登录页连接教务系统”，不带“去登录”跳转、且未 `hideCurrentSnackBar`，连点多个入口会排出一条 4 秒×N 的提示队列，反馈滞后于操作。
9. **【P1·事实】登录表单是手写校验**：全库 0 处 `Form`/`TextFormField`/`validator`（grep 证实），登录页输入框无 `textInputAction`/`onSubmitted`/`autofillHints`；失败同时弹 SnackBar 又在内联红字展示，重复打扰。
10. **【P2·事实】长任务与重复提交反馈不完整**：分享课表出图期间只用一个布尔量防重入、不 `setState`、无进度/禁用态，用户点“生成图片”后界面毫无变化；反之登录、预约、发帖等按钮已有“提交中”态（可作正面样板）。

---

## 2. 问题清单

> 编号按严重度排序；“类别”对应任务书的 8 个检查维度。

| 编号 | 严重度 | 类别 | 页面/组件 | file:line | 问题描述（含关键代码） | 用户影响 | 修复建议 |
|---|---|---|---|---|---|---|---|
| UX-01 | P0 | 导航/状态 | `root_page.dart` | `root_page.dart:703-714`、`:837-878` | tab 内容每次从 `_currentPage()` 新建，`AnimatedSwitcher(child: _TabPage(key: ValueKey<int>(viewModel.currentIndex)))` 在切换动画结束后释放旧页；全库无 `IndexedStack`/`AutomaticKeepAlive` | 切 tab 后滚动位置、单日视图、应用中心编辑态全部丢失；登录输入/二维码轮询被销毁 | 三 tab 改为 `IndexedStack`（或给每页加 KeepAlive + PageStorageKey），保留 `AnimatedSwitcher` 仅做首帧过渡 |
| UX-02 | P0 | 返回/导航 | `root_page.dart` | 全文件无 `PopScope`；`:720-737` | 根页无返回拦截；`_handleNavTap` 中 `isDoubleTap = lastTap<300ms && currentIndex==1` 时 `jumpToCurrentWeek()`，且双击第二下不切换页面 | Android 实体返回键/手势返回在任意 tab 直接退出 App；快速连点“课表”会静默把周次跳回当前周 | 根页加 `PopScope`：非课表 tab 时返回先回课表/首页，再按一次提示退出；双击跳周改到课表页内明确入口（或加长按提示/Toast） |
| UX-03 | P1 | 三态 | `exams_page.dart`、`scores_page.dart`、`library_page.dart`、`schedule_page.dart` | `exams_page.dart:169-186`；`scores_page.dart:276-292`；`library_page.dart:454-466`；`schedule_page.dart:1311-1328`、`:1436-1442` | 上述页面只有 加载/空/成功 三态中的部分：考试页无 `RefreshIndicator`（grep 0 处）、无错误态；成绩页错峰时只显示空列表；馆藏 `_error != null` 只渲染一行 `textSecondary` 文字；课表占位页只有 `RefreshIndicator`，无登录/重试按钮 | 同步失败时用户看到“暂无数据”，没有可点的恢复入口，只能退页重进或杀进程 | 抽统一 `AsyncStateView`（loading/empty/error+retry）并接入四页；课表空态补“去登录”“重新同步”按钮（跳转复用 root 的 tab 切换） |
| UX-04 | P1 | 反馈/确认 | `login_page.dart`、`settings_page.dart`、`exams_page.dart` | `login_page.dart:1753-1766`；`settings_page.dart:218-233`；`exams_page.dart:91-130` | 退出登录 `onPressed: ... onLogout()` 无确认（`account_repository.dart:659-666` 会清空已存凭据/会话）；`清除设置` 直接调 `clearSemesterStartDate`；删除考试用裸 `AlertDialog` 而非 `showAppConfirmDialog`（`schedule_grid.dart:716-721` 是统一写法） | 误触退出后需重输密码；误清开学日期后周次推算错误且无撤销；弹窗样式/语义不一致 | 退出登录、清除开学日期补 `showAppConfirmDialog`（文案说明后果）；考试删除/恢复改用统一组件 |
| UX-05 | P1 | 手势 | `schedule_page.dart`、`schedule_grid.dart` | `schedule_page.dart:1343-1354`；`schedule_grid.dart:1452-1478`、`:1074-1106`；`schedule_page.dart:531-536`、`:1369-1370` | 纵向滚动/下拉刷新外再包一层 `onHorizontalDragEnd` 横滑换周，无提示；周视图空档“长按”建自定义课程、单日视图空档“点按”建日程 | 用户不知道可横滑；想滚动时误换周；两种视图的手势无法迁移 | 横滑入口在周次栏加左/右箭头或首启一次性提示；长按建课改为空档上的“+”角标（可点）或与单日视图统一为点按；真机验证 `onHorizontalDragEnd` 与 `RefreshIndicator`/长按冲突 |
| UX-06 | P1 | 点击目标 | `schedule_page.dart`、`apps_page.dart`、`login_page.dart`、`library_page.dart` | `schedule_page.dart:971-995`、`:998-1032`、`:1093-1106`；`apps_page.dart:148-160`；`login_page.dart:2529-2540`、`:2543-2559`；`library_page.dart:596-611` | 叠加/眼睛图标为 15-16px 图标 + `padding:1` 的 `InkResponse`（有效约 18dp）；“更多”`fixedSize: Size(32,32)`+`shrinkWrap`；应用中心“编辑”`minimumSize: Size(0,36)`；帮助 `?` `constraints: BoxConstraints(minWidth:32,minHeight:32)`；“找回密码”`Padding(vertical:6)`；分页箭头无 tooltip | 手指点不中、误触相邻元素；读屏无法识别分页/清除按钮 | 统一包一层 44/48dp 的 `SizedBox` + `HitTestBehavior.opaque`（可复用 a11y 报告建议的 `accessible_tap_target.dart`）；分页/清除按钮补 tooltip |
| UX-07 | P1 | 无障碍/对比度 | 多处 | `login_page.dart:1526`、`:1696`、`:1713`；`backup_page.dart:915`；`webvpn_page.dart:390`；`lost_found_publish_page.dart:301-302` | `color: Color(0xFFB42318)` 写死错误红，深色模式底色 `AppColors.card=#322E48`（`app_colors.dart:45-57`）时对比度约 2.2:1 | 深色/护眼模式下错误信息难读，WCAG 1.4.3 不达标 | 改用 `Theme.of(context).colorScheme.error`；`errorBorder` 同步取主题色 |
| UX-08 | P1 | 反馈 | `apps_page.dart` | `:768-780`、`:851-864`、`:1015-1027`、`:1042-1053`、`:1087-1098`、`:1122-1133`、`:1155-1167`、`:1242-1254` | 8 个未登录拦截各自 `ScaffoldMessenger.of(context).showSnackBar(...'请先在登录页连接教务系统')`，无 action、无 `hideCurrentSnackBar` | 连续点多个入口后提示排队 4 秒，用户已忘掉刚才点的是哪个；也不知道怎么去登录 | 抽一个 `_requireLogin()`：`..hideCurrentSnackBar()` + `SnackBar(action: '去登录', onPressed: 切到个人 tab)`；或直接显示页内引导卡片 |
| UX-09 | P1 | 表单 | `login_page.dart` 及全库表单 | `login_page.dart:2418-2474`、`:1356-1365`、`:1198-1210`、`:1519-1529` | `_InputField` 是裸 `TextField`：无 `keyboardType`、无 `textInputAction: next/done`、无 `onSubmitted`、无 `autofillHints`；全库未见 Flutter `Form`/`TextFormField`/`validator`（只有业务层的 `postForm` 等），失败 SnackBar 与内联红字同时出现 | 键盘“下一项/完成”无效、密码管理器无法自动填充；同一次失败被提示两遍 | 登录 `Form` + 字段级 `errorText`（或统一内联错误区，去掉 SnackBar）；补 `textInputAction`、`onFieldSubmitted`、`autofillHints: [username, password]` |
| UX-10 | P1 | 三态/导航 | `schedule_page.dart` | `:1231-1234`、`:1311-1328`、`:1436-1442` | 未登录显示“当前未登录，可在应用中添加自定义课程”，空课表显示“请稍后重新同步”，但卡片内只有 `RefreshIndicator`，没有登录/同步按钮 | 新用户不知道去“个人”tab 登录；空态无下一步动作 | 占位页加 `FilledButton`（去登录 / 重新同步），`RefreshIndicator` 仅作补充 |
| UX-11 | P2 | 长任务 | `schedule_page.dart` | `:345-347` | `_sharingSchedule = true;` 后不 `setState`，生成图片/拉起分享期间无进度、按钮不禁用（仅布尔防重入） | 点“生成图片”后界面 1-3 秒无反馈，用户重复点击/以为卡死 | 加 `_sharingSchedule` 的 `setState`，按钮变“正在生成…”禁用态；必要时用 `showDialog` 阻塞式进度 |
| UX-12 | P2 | 首帧/状态 | `login_page.dart` | `:1787-1846` | 个人数据块每次进入新页面实例都 `_items=null`，渲染 `_placeholderItems('加载中…')`（`:1844-1846`），随后被数据替换（受 UX-01 放大：每次切 tab 都重演） | 每次切回“个人”都闪一下“加载中…”，布局虽不变但观感跳动 | 修 UX-01 后自然缓解；`_items` 提升到跨页面存活的状态或缓存占位数据 |
| UX-13 | P2 | 返回/状态 | `study_room_orders_page.dart`、`study_room_page.dart` | `study_room_orders_page.dart:134-143`；`study_room_page.dart:266-275` | `PopScope(canPop:true, onPopInvokedWithResult:(didPop,_){})` 是空实现；自定义返回 `Navigator.pop(_changed)`，系统返回返回 `null`；调用方只在 `changed==true` 时重拉房态 | 取消预约后用系统返回/侧滑返回，返回后房态不刷新，仍显示已占用 | 统一用 `PopScope(canPop:false)` + 在返回前带结果 `pop(_changed)`；或调用方无论 result 都在 `then` 后刷新 |
| UX-14 | P2 | 加载一致性 | `scores_page.dart`、`exams_page.dart`、`library_page.dart` | `scores_page.dart:283-285`；`exams_page.dart:177-179`；`library_page.dart:456-457` | 同为列表加载，失物/导师/实验页用 `ListSkeleton`（`list_skeleton.dart:14`），成绩/考试/馆藏用整屏 `CircularProgressIndicator`；耗时请求（馆藏 0.26s/1.6s，注释 `library_page.dart:509-511`）更易闪 | 页面观感不统一，长请求时白屏转圈像“卡住” | 统一优先使用 `ListSkeleton`；只有全页首次加载允许用 spinner |
| UX-15 | P2 | 表单 | `custom_courses_page.dart`、`agenda_editor_sheet.dart` | `custom_courses_page.dart:643-649`、`:497`、`:1214`；`agenda_editor_sheet.dart:213` | 保存按钮 `onPressed: _submit` 恒可点，未改动时也可点；`_dirty` 只用于退出确认 | 用户会反复“保存”确认是否生效；编辑场景没有“有改动才可保存”的反馈 | “保存课程”按 `_dirty` 禁用；保存成功用 SnackBar 明确反馈 |
| UX-16 | P2 | 隐藏手势 | `apps_page.dart`、`schedule_grid.dart` | `apps_page.dart:358-367`、`:419-426`、`:472-479`；`schedule_grid.dart:1463-1475` | 应用中心长按任意卡片进入编辑态（页头已有“编辑”按钮，长按是隐藏快捷方式）；课表空档长按建课无任何提示（对比：`webvpn_page.dart:249-252` 明写“长按可移除”，`schedule_grid.dart:293-304` 详情里提示“长按拖动调序”） | 读屏/新用户永远发现不了；长按还会与滚动/横滑冲突 | 隐藏操作至少给一次首次提示或 tooltip；长按建课在空档上加静态“+”提示 |
| UX-17 | P2 | 生命周期 | `root_page.dart`、`app.dart` | `root_page.dart:267-277`；`app.dart:56-60` | `RootPage.dispose()` 内继续 `AppScope.of(context)`；`_listenForOpenedBackups()` 在 `await _openedBackups.start()` 后才给 `_openedBackupSubscription` 赋值，中途 dispose 会漏取消（全应用生命周期，风险低） | debug 下 dispose 期访问 InheritedWidget 可能触发断言；极端退出路径下监听泄漏 | dispose 前缓存依赖；赋值前判 `mounted`，并把订阅创建移到同步路径/取消逻辑兜底 |
| UX-18 | P2 | 长任务/取消 | `schedule_page.dart`、`login_page.dart` | `schedule_page.dart:813-842`；`login_page.dart:1726-1739` | 下拉“重新同步”失败只给一句 SnackBar 无 action；`resync` 无取消入口，只有按钮文案“同步中” | 网络差时用户只能等待；失败后要再下拉一次才知道结果 | SnackBar 加“重试”action；同步按钮长按或二次点击可取消（或至少显示已耗时） |

### 2.1 正面样本（不列为问题，供修复时参照）

- 返回拦截：`custom_courses_page.dart:399-404`（脏表单退出确认）、`zxzx_consult_page.dart:251-255`（分区返回先回浏览区）、`zxzx_consult_ask_page.dart:313-317`（提交中禁止返回）。
- 错误+重试：`study_room_page.dart:301-312` / `:762-811`、`classroom_schedule_page.dart:1221-1247`、`dorm_energy_page.dart:568-608`、`lost_found_page.dart:380-400`。
- 防重复提交：`lost_found_publish_page.dart:199`、`:667`，`study_room_book_page.dart:287`、`:476`，`login_page.dart:1432-1443`（loading 时 `onPressed: null`）。
- 危险操作确认（正确样板）：`schedule_grid.dart:716-721`（删课）、`:737-745`（重置调整）、`storage_cleanup_page.dart:66-78`（清理存储）、`agenda_editor_sheet.dart:481-490`（删日程）。
- 生命周期清理（正确样板）：`schedule_grid.dart:153-158`（Timer/ScrollController）、`day_agenda_view.dart:120-124`、`login_page.dart:944-955`、`study_room_book_page.dart:56-62`、`schedule_share_page.dart:144-151`。

---

## 3. 同类交互不一致清单

1. **危险操作确认**：统一 `showAppConfirmDialog`（删课/重置/清理）↔ 裸 `AlertDialog`（`exams_page.dart:91-130` 删/恢复考试、`zxzx_consult_ask_page.dart:135-152` 放弃草稿、`study_room_page.dart:164-210` 改密码）↔ 无确认（`login_page.dart:1753-1766` 退出登录、`settings_page.dart:218-233` 清除开学日期）。
2. **错误页形态**：“错误文案+重试按钮”（`study_room_page.dart:304-311`、`classroom_schedule_page.dart:1221-1247`、`dorm_energy_page.dart:568-608`、`lost_found_page.dart:380-400`）↔ 只有一行灰字无按钮（`library_page.dart:458-465`）↔ 无错误态（`exams_page.dart:169-186`、`scores_page.dart:276-292`）↔ 只有 SnackBar（`schedule_page.dart:813-842`）。
3. **加载形态**：`ListSkeleton`（`lost_found_page.dart:380`、`mentor_info_page.dart:204`、`mentor_roster_page.dart:254`）↔ 整屏 `CircularProgressIndicator`（`scores_page.dart:284`、`exams_page.dart:178`、`library_page.dart:456`）↔ 自定义骨架（`semester_report_page.dart:1656-1657`、`study_room_page.dart:355`）↔ 按钮内省略号（`free_classrooms_page.dart:344`、`login_page.dart:1446-1450`）。
4. **未登录引导**：应用中心 8 处只弹 SnackBar（见 UX-08）↔ 成绩/考试页用页内 `_ScoresPlaceholder`/`_ExamPlaceholder` 静态说明（`scores_page.dart:276-281`、`exams_page.dart:170-175`）——一个要关提示，一个不用，用户学不到统一路径。
5. **SnackBar 策略**：多数页面先 `hideCurrentSnackBar`（`schedule_page.dart:750-755`、`scores_page.dart:160-162`、`storage_cleanup_page.dart:103-112`）；`apps_page.dart` 8 处直接 `showSnackBar`（见 UX-08）会造成排队。
6. **返回按钮**：绝大多数页面用 AppBar 默认返回；`study_room_orders_page.dart:141`、`dorm_energy_page.dart:845` 自绘 `arrow_back`（无 tooltip、返回结果不一致）；`schedule_fullscreen_page.dart:80-88` 用顶部条内“退出全屏”图标——三种形态并存。
7. **成功反馈**：SnackBar（`study_room_book_page.dart:304` “预约成功”、`login_page.dart:3299-3301`）↔ 页面内状态文字（`login_page.dart:3286-3304` 二维码步骤状态）↔ 静默 pop（`zxzx_consult_ask_page.dart:197-199` 发布成功后只 `pop(true)`，列表页靠返回值刷新）。
8. **长按隐藏操作**：有文字提示（`webvpn_page.dart:249-252`、`schedule_grid.dart:293-304`）↔ 无提示（`apps_page.dart:358-367` 长按进编辑、`schedule_grid.dart:1463-1475` 长按建课、`root_page.dart:721-737` 双击课表跳周）。
9. **加载文案**：“同步中/恢复中”（`login_page.dart:1446-1450`）、“查询中”（`free_classrooms_page.dart:344`）、“正在读取目录…”（`webdav_backup_card.dart:537`）、“正在尝试从远程获取最新课表…”（`schedule_page.dart:1241-1260`）——同一语义四套措辞。

---

## 4. 无障碍问题清单

> 与 `docs/无障碍设计调研报告.md` 重叠的部分只标注“复核仍存在”，不重复给方案。

| 编号 | 严重度 | 问题 | file:line | 证据与影响 |
|---|---|---|---|---|
| A-1 | P1 | 课表课程卡无语义合并/标注 | `schedule_grid.dart:2005-2012` | 课程卡是 `Material > InkWell > Ink`，无 `Semantics(button:true, label:...)`；读屏只能零散读到卡内文字，听不到“星期/节次/地点”的组合播报。a11y 报告 P0-1 项复核仍存在 |
| A-2 | P1 | 底部导航缺选中态语义与按钮角色 | `floating_nav_bar.dart:298-379` | `_NavItem` 自绘 `PressScale`+`Icon`+`Text`，无 `Semantics(selected:)`/`button:true`，标签仅靠子 `Text` 提供；a11y 报告 P0-2 复核仍存在 |
| A-3 | P1 | 图标按钮缺 tooltip/label（抽查 `views+widgets` 85 个 `IconButton`，以下为确认无 tooltip 的实例） | `library_page.dart:596-611`（分页）、`course_query_widgets.dart:238`（清除输入）、`jiangyin_dorm_energy_page.dart:249`、`:264`（年/月步进）、`study_room_orders_page.dart:141`、`dorm_energy_page.dart:845`（自绘返回） | 读屏只念“按钮”，不知功能；分页/步进还无法得知禁用原因 |
| A-4 | P1 | 登录验证码图片本身是可点刷新入口，但无标签/提示 | `login_page.dart:1383-1406` | `InkWell(onTap: refreshLoginCaptcha)` 包 `Image.memory`，无 tooltip/semanticLabel/说明文字；读屏用户不知道图可点、也不知道这是验证码刷新 |
| A-5 | P1 | 深色模式错误红对比度不足 | 见 UX-07 | 估算 2.2:1（`#B42318` on `#322E48`），低于 4.5:1；属 1.4.3 风险点 |
| A-6 | P2 | 大字体重排风险点（【待真机】验证 200% textScaler） | `root_page.dart:644-688`（协议/拒绝页是 `Center>Column` 无滚动）；`schedule_page.dart:569-572`（单日导航行 `SizedBox(height:42)` 内塞日期文本 + “今天” + 两个 IconButton）；`login_page.dart:1341`（账密表单固定高 360 + 内层滚动）、`:3403-3404`（二维码面板固定高 404） | 大字号 / 大显示缩放下可能溢出或需嵌套滚动才可见；`apps_page.dart:292-316` 的“先量后画”可作正确样板 |
| A-7 | P2 | 纯图标状态无文字说明 | `schedule_page.dart:998-1032`（眼睛图标仅 tooltip，隐藏后姓名被 `****` 替换，状态变化无播报）；`apps_page.dart:536-549`（星标仅图标，无“已加入常用”语义） | 读屏/色弱用户无法确认当前状态；建议 `Semantics(toggled:)` + `liveRegion` 播报 |
| A-8 | P2 | 图片语义缺失 | `cached_network_image.dart:116-121`（`Image` 无 `semanticLabel`），登录验证码见 A-4 | 装饰图可接受；但作为信息或功能入口的图（验证码、预览图）需要替代文本 |

---

## 5. 建议优先修复的 8 项（附理由与改动面）

1. **Tab 状态保活（UX-01）**：改动集中在 `root_page.dart`（约 30 行，`IndexedStack` + 保留转场），收益最大——一次性解决课表滚动/单日视图、应用中心编辑态、登录输入与二维码轮询被销毁、个人页“加载中…”闪烁（UX-12）。风险：三页同时常驻带来的内存与首次构建开销，需真机确认冷启动耗时。
2. **根页返回策略 + 移除双击跳周的副作用（UX-02）**：只改 `root_page.dart`；`PopScope` 做“先回首页、再次返回到桌面”的两级返回，并给“回到当前周”一个显式入口（周次栏菜单/长按提示）。改动小、直接影响“误退出”投诉。
3. **三态闭环统一（UX-03/UX-10/UX-14）**：新增一个 `AsyncStateView`（loading 用 `ListSkeleton`，error 带 retry，empty 带主 CTA），接入 `exams/scores/library/schedule` 四页；应用中心的未登录拦截复用同一组件的“去登录”action（UX-08）。改动面 4-5 个页面 + 1 个新组件，可独立合入。
4. **危险操作确认收敛（UX-04）**：退出登录、清除开学日期补 `showAppConfirmDialog`；`exams_page` 的裸 `AlertDialog` 改为统一组件。改动小（3 个文件），但能消除“误触即丢凭据/开学日期”的不可逆体验。
5. **点击目标与语义补齐（UX-06 + A-3/A-4/A-7）**：按 a11y 报告方案新增 `accessible_tap_target.dart`，先修课表顶部两个图标（18dp）、周次栏“更多”（32）、应用中心“编辑”（36）、登录帮助（32）/找回密码（30）、馆藏分页（无 label）；同时给验证码图加语义。改动 6-8 处，风险低、可回归测试断言 48dp。
6. **深色模式错误色主题化（UX-07）**：把 5 个文件里的 `Color(0xFFB42318)` / `errorBorder` 换成 `colorScheme.error`，并补一条深色截图冒烟。改动极小，直接消除一个可量化的 WCAG 失败项。
7. **课表手势收敛（UX-05/UX-16）**：先做“可见入口/一次性提示”（周次栏左右箭头、空档“+”提示），再做真机手势冲突测试；若仍冲突，考虑把横滑换周改为 `PageView` 或仅允许在表头/非课程区滑动。改动面 `schedule_page.dart` + `schedule_grid.dart`，需真机验证，建议排在中优先级。
8. **登录表单与反馈（UX-09/UX-11）**：登录补 `Form`/字段级错误/键盘动作/自动填充，失败提示二选一；分享课表出图加 `setState` 进度与禁用态。改动 `login_page.dart` + `schedule_page.dart`，可与注册/找回密码的后续迭代一起做。

---

## 6. 需真机验证的推测（不计入事实清单）

1. 课表页 `onHorizontalDragEnd` 与 `RefreshIndicator`/长按建课/课程卡点按的实际冲突率（`schedule_page.dart:1343-1354`、`schedule_grid.dart:1452-1478`）；低端机长按 500ms 与横滑判定的误触。
2. 系统字号 200% + 显示缩放 1.3 时：`root_page.dart:644-688` 协议页、`schedule_page.dart:569-572` 单日导航行、`login_page.dart:3403-3404` 二维码面板是否溢出/截断。
3. 键盘弹出时：登录页（根 Scaffold 默认 `resizeToAvoidBottomInset` + 固定 360 内层滚动）、`study_room_page.dart:164-210` 的 `AlertDialog`（content 未包滚动）是否遮挡“登录”按钮。
4. 深色模式下课程卡、Hero、`placeholderTint` 叠加文字的实际对比度（`app_colors.dart:112-147` 的减淡/反解算法在极端自定义 seed 下的表现）。
5. `schedule_page.dart:1241-1260` “正在尝试从远程获取最新课表…”与 `root_page.dart:827-832` 顶部 2px 进度条能否让用户感知“正在刷新”，首帧是否会先闪“暂无课表数据”。

---

*报告生成：2026-12-11，基于当前工作区只读静态阅读；未执行 analyze/test/构建，未修改代码与 git 状态。*
