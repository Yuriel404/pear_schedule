# 弹窗统一迁移到 AppDialog（待办）

> 状态：**未开始**。本文只记录方案与坑，供后续实施时照着做。
> 相关：[`lib/widgets/app_dialog.dart`](../lib/widgets/app_dialog.dart)（新的 MD3 弹窗组件，已可独立使用）

## 1. 背景

项目里的弹窗是**逐个长出来的**：确认框、更新、公告、考试/成绩提醒、开学日期规则、开学日期同步、
构建信息、协议与隐私政策，再加登录页与自定义课程页里内联的几个。每个都自己写
`AlertDialog` + `backgroundColor` + `titlePadding` + 按钮样式，结果是：

- 同一个「知道了」按钮在不同弹窗里颜色、内边距、圆角各不相同；
- 遮罩点击行为、动效、宽度约束各写各的（有的用默认 `showDialog`，有的自定 padding）；
- 想统一调整一次视觉，要改十几个文件。

`AppDialog` / `showAppDialog` 就是为此抽出来的壳（28dp 圆角、6dp 层级、响应式宽度、
MD3 emphasized 动效、`scopesRoute` 无障碍、按钮堆叠规则）。**但两者视觉体系目前不一致**，
迁移前必须先决策（见第 4 节第 1 条）。

## 2. 目标

1. 所有弹窗共用一套外壳（圆角、层级、内边距、宽度、遮罩、动效、语义）。
2. 调用方只关心「标题 / 内容 / 按钮」，不再重复写样式。
3. 迁移过程中**不改变**任何弹窗的业务行为与文案（纯视觉与结构重构）。
4. 每批迁移后都有可验证的结论（analyze + test + 模拟器截图）。

## 3. 现状盘点

| # | 文件 | 入口函数 | 形态特点 | 迁移难度 |
|---|---|---|---|---|
| 1 | `widgets/app_confirm_dialog.dart` | `showAppConfirmDialog` | 已自建统一确认框（28 圆角 + `AppColors` + 取消/确认） | ★ 低 |
| 2 | `widgets/notice_dialog.dart` | `showNoticeDialog` | 多条公告、`Divider` 分隔、条目内「查看详情」链接、单按钮 | ★ 低 |
| 3 | `widgets/exam_score_alert_dialog.dart` | `showExamAlertDialog` / `showScoreAlertDialog` | 图标在标题左侧、子标题 + 条目列表 + 分值高亮胶囊 + 「其余 N 门」收尾 | ★ 低 |
| 4 | `widgets/semester_start_date_hint.dart` | `showSemesterStartRuleDialog` | 图标在标题左侧、规则两行、单按钮 | ★ 低 |
| 5 | `widgets/semester_sync_dialog.dart` | `showSemesterSyncDialog` | 返回枚举 `SemesterSyncChoice`；**冲突时 3 个按钮**；来源对比行 | ★★ 中（按钮数量） |
| 6 | `widgets/build_info_dialog.dart` | `showBuildInfoDialog` | 可选中复制的文本、内容里**内嵌 Switch**、`ListenableBuilder` 局部重建 | ★★ 中（内容带状态） |
| 7 | `widgets/update_dialog.dart` | `showUpdateDialog` | **StatefulWidget**：安装中状态、下载进度条、结果回显；安装中两个按钮都要禁用 | ★★★ 高（内容 ↔ 按钮联动） |
| 8 | `widgets/data_collection_consent.dart` | `showPolicyDialog` | 两个复选框 + 行内链接（`WidgetSpan`）+ **未勾选则按钮禁用**；内容与按钮共享状态 | ★★★ 高（同上，且已自研） |
| 9 | `views/login_page.dart` | 内联 `showDialog` ×4~5 | 「关于」、诊断日志入口、反馈群、其它说明框 | ★★ 中（散落多处） |
| 10 | `views/custom_courses_page.dart` | `showDialog<CourseBlockData>` | 表单型弹窗，返回自定义数据 | ★★ 中（表单 + 校验） |

**不在本次范围**（不是弹窗，形态本身需要底部抽屉）：
`widgets/schedule_grid.dart`、`widgets/course_query_widgets.dart`、
`views/course_location_page.dart` 里的 `showModalBottomSheet`。

## 4. AppDialog 现状与差距

迁移前需要先补的能力，按优先级排：

### 4.1 视觉令牌不一致（必须先决策）

- 现有弹窗：`AppColors.card(context)`（卡片色，其实是自定义浅紫）、`AppColors.primaryDeep`
  （品牌紫）作为主按钮色、`surfaceTintColor: Colors.transparent`（刻意去掉 M3 紫色蒙层）。
- `AppDialog`：`colorScheme.surfaceContainerHigh`、`colorScheme.primary`、`colorScheme.surfaceTint`。

**两个体系并存 = 迁移后弹窗会「变色」**。三个可选方案：

- **A. AppDialog 改用 `AppColors` 令牌**：视觉零变化、迁移最省事，但等于放弃「严格 MD3 令牌」，
  与上一轮需求（按 MD3 规范做组件）相悖。
- **B. 全站把 `AppColors` 收敛到 `ThemeData`（推荐）**：给主题加
  `ThemeExtension`（例如 `AppBrandColors`），`AppDialog` 与现有弹窗都从主题取色；
  之后逐页删 `AppColors` 引用。改动面最大，但能一次性解决「两套色板」。
- **C. AppDialog 加开关**（`brandColors: true` 时走 `AppColors`）：迁移期过渡用，
  但会留下两条分支，长期是技术债。

**建议**：先做 B 的最小版本——只把 `card / primaryDeep / surfaceTint 策略` 三个值搬进
`ThemeExtension`，`AppDialog` 与 `AppColors` 同时读它；确认无视觉回归后再逐步清理 `AppColors`。

### 4.2 排版令牌差异

现有弹窗标题统一 `fontSize: 17 / w700`；`AppDialog` 用 `textTheme.headlineSmall`（默认 24sp）。
直接迁移会让所有弹窗标题明显变大变粗。**要么**把项目 `TextTheme.headlineSmall` 调整到
17sp/700，**要么**给 `AppDialog` 加 `titleStyle` 参数。建议前者（主题里统一一次）。

### 4.3 图标位置

现有 #3 / #4 是「图标在标题左侧」（`Row(Icon, Text)`），`AppDialog` 是「图标居中/左对齐在标题上方」。
迁移时需二选一：
- 给 `AppDialog` 增加 `iconLeading: true`（图标进标题行左侧）；
- 或统一改成上方图标（视觉会变，需要产品确认）。

### 4.4 内容 ↔ 按钮联动（关键缺口）

`AppDialog` 是 `StatelessWidget`，`content` 与 `actions` 是两段独立配置，无法表达
「勾选了复选框才允许点确认」或「安装中两个按钮都禁用」。影响 #7（更新）与 #8（协议）。

补法（二选一）：
- **加 `showAppDialogBuilder`**：只复用遮罩/动效/外壳，`builder` 里由调用方用
  `StatefulBuilder` 包一个 `AppDialog`，把状态同时喂给 `content` 与 `actions`；
- 或把 `AppDialog` 改成接受 `Widget Function(BuildContext, StateSetter) contentBuilder`
  与 `List<AppDialogAction> Function(...) actionsBuilder`。

**建议第一种**：不动 `AppDialog` 的声明式 API，另开一个入口，两个场景各取所需。

### 4.5 其它小项

- **行内链接**：#8 里已手写 `Text.rich` + `WidgetSpan` + `GestureDetector`，迁移时可提成
  公共 helper（`buildInlineLink`），避免 #9 的多处说明文案再写一遍。
- **可选中文本**：#6 用 `SelectableText`，`content` 传 Widget 已支持，无需改。
- **多按钮排布**：`AppDialog` 的堆叠阈值是「可用宽度 < 320」，而 #5 有 3 个按钮
  （「使用教务处日期 / 使用云端校历日期 / 保留本地设置」）。需实测：宽屏横排时是否会挤压换行，
  必要时把阈值提到 360 或让调用方显式选择堆叠。
- **`Flexible` + 内容自带滚动**：#2/#3 的 content 自带 `SingleChildScrollView`，
  而 `AppDialog` 内部也会包一层。迁移时要去掉调用方那层，否则嵌套滚动。
- **`barrierDismissible`**：现有弹窗全部不可点遮罩关闭（默认 false）；
  `showAppDialog` 默认也是 false，但**退出登录确认**之类可能需要 true，迁移时逐个确认。

## 5. 迁移批次（建议按风险从低到高）

### 第一批：纯展示 + 单按钮（风险最低，用来验证外壳）
1. `notice_dialog.dart`
2. `exam_score_alert_dialog.dart`（考试 + 成绩两个入口）
3. `semester_start_date_hint.dart`

验收：文案/条目/高亮完全不变；`analyze` + 现有测试通过；模拟器截图与迁移前对比（深浅色各一张）。

### 第二批：带返回值与开关
4. `app_confirm_dialog.dart`（确认框，注意它当前是「统一确认」的事实标准，
   迁移后要么删掉它、要么让它内部调用 `showAppDialog`）
5. `build_info_dialog.dart`（内嵌 Switch + `ListenableBuilder`）
6. `semester_sync_dialog.dart`（枚举返回值 + 3 按钮）

### 第三批：内容 ↔ 按钮联动
7. 先补 `showAppDialogBuilder`（见 4.4）
8. `update_dialog.dart`（安装中禁用两个按钮 + 进度条）
9. `data_collection_consent.dart`（复选框 + 链接 + 禁用按钮）
   - 注意：这里同时是合规文案的栖身处，**只改外层容器，不动文案与复选框语义**。

### 第四批：散落的内联弹窗
10. `views/login_page.dart`（4~5 处）
11. `views/custom_courses_page.dart`（表单型；若改造成本高，可只统一外壳）

## 6. 每批验收清单

- [ ] `flutter analyze` 0 issue
- [ ] `flutter test` 全绿（现有断言文案/按钮的测试若因结构变化失败，逐条确认是「测试实现细节」还是「真的改变了行为」）
- [ ] `flutter build apk --debug --target-platform android-x64` + `adb install -r`（保留数据）
- [ ] 模拟器截图：浅色 + 深色各一张，与该弹窗迁移前的截图对比
- [ ] 交互复核：遮罩点击、返回键、按钮禁用态、超长内容滚动
- [ ] 无障碍复核：TalkBack 下标题被播报（`scopesRoute`/`namesRoute`）

## 7. 明确不做
- 不把 `showModalBottomSheet` 的场景改成弹窗（形态不同，用户预期也不同）。
- 不引入第三方弹窗库。
- 不在迁移过程中顺手改文案（文案改动与结构重构分开提交，便于回滚）。

## 8. 风险
- **视觉回归**：色板（4.1）与标题字号（4.2）是最大的两处，必须先决策再动手；否则 10 个弹窗里
  会出现「一半新一半旧」的过渡期。
- **测试脆弱**：现有测试大量使用 `find.text('知道了')` 之类的断言，结构变化本身不该影响它们，
  但若包了一层 `AppDialog` 导致出现两个同名文本（例如标题与语义标签），需要排查。
- **订单感**：一次性改 10 个文件难以 review，务必**分批提交**，每批一个 commit 并写清验证结论。
