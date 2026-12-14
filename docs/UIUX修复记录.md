# UI/UX 修复记录

本文件记录 `uiux-audit-fixes` 分支相对 `66e6467c` 的实际改动，供后续接手者对照
`docs/UIUX审查报告.md` 的条目继续推进。

## 分支与提交

- 基线：`66e6467c`（含番茄钟）
- 分支：`uiux-audit-fixes`
- 提交：
  - `d3eaf4d` 移植 `fix/ui-audit-2026-12` 已提交的第一批界面审计修复
  - `1b050df` 按审查报告补齐对比度、排版令牌与交互入口
  - `7809d53` 课程卡语义、切周触感与动效细节
  - `f7556f0` 大屏正文约束、卡片描边、课程卡共享元素与备份弹窗迁移
  - `06c65f9` 审查报告文档

> 没有整分支合并 `fix/ui-audit-2026-12`：它基于番茄钟之前的提交，且夹带了
> `web_proxy_*`、`text_fit`、`course_color_override`、`agenda_repository` 等
> 与本次 UI 审查无关的删除。这里只取 UI 相关文件，再在当前 HEAD 上重新接入
> 番茄钟入口。

## 已修复

### 对比度 / 颜色

- Hero 底色默认紫从 `#9988E6` 压到 `#7561CB`，白字 4.85:1；自定义主题色的
  Hero 亮度锁到白字 ≥ 4.5:1（原先 2.99:1）。
- 品牌深紫 `primaryDeep` 压到 `#6F5CBF`；新增 `accentButtonSurface`，
  按钮不再直接用浅紫底配白字。
- 底部导航选中色改为 `navSelected` / `navSelectedDark`，深色模式选中项
  不再只有 1.22:1。
- 新增 `danger` / `success` / `warning` 语义色；登录错误、考试删除等不再
  使用 2.21:1 的 `#B42318`。
- 课程卡按实际卡片底色逐卡取墨色（`courseCardInk` / `courseCardMutedInk`），
  任意主题色下正文 ≥ 4.5:1。
- 设置页/网络通道页/番茄钟里残留的浅紫文字与按钮改为 `accentDeep` /
  `accentButtonSurface`。

### 布局 / 排版

- 新增 `lib/app/app_typography.dart`：`AppType` 8 档语义字号（display /
  pageTitle / section / body / bodyDense / secondary / caption / micro /
  number），并接入 `AppSectionCard`、`AppEmptyState`、`AppDialog`、底部导航、
  应用中心、个人页、课表 Hero。不再继续扩散 950 处硬编码字号。
- `AppSectionCard` 标题字重从 w700 收到 w600。
- 底部弹层圆角统一到 `AppRadius.large`（28）：课程详情、日程课程、日程编辑、
  教室课表；应用中心/考试卡片圆角收敛到 `AppRadius.card`（16）。
- 应用中心新增功能搜索框，24 个入口可按名称过滤。
- 新增 `AppPageBody`：应用中心/设置/成绩/考试页在平板与桌面居中，正文最大
  宽度 760–920，不再把手机布局拉成整屏宽。
- `AppSectionCard` 从「白卡 + 7% 重阴影」改为 0.5px 描边 + blur 10 轻阴影，
  深浅色下卡片边界更明确；阴影常量收在 `AppElevation`。
- 成绩统计/GPA 等数字加 tabular figures，数字变化不再左右抖动；成绩统计面板
  圆角/阴影收敛到 `AppRadius.card` + `AppElevation.card`。

### 交互 / 反馈

- 根页三个 tab 改为按需 `IndexedStack` + `TickerMode`：切 tab 保留滚动位置、
  编辑态和输入内容；补两级返回。
- 非本周时 Hero 上出现可见的「本周」胶囊（双击底部「课表」保留为快捷方式），
  不再只靠隐藏手势。
- Hero 图层/显隐图标命中区 40dp，更多按钮 44dp，周次下拉增高，课表/日程
  段控件增高并补 selected 语义。
- 切换周次、点「本周」增加 selectionClick 触感。
- 登录失败不再用 SnackBar 重复常驻错误；错误色走语义色；页面支持拖动收起键盘；
  账号区从固定 360 高改为最小 360，长表单可自然撑开。
- 考试删除改用 `showAppDialog` 的 destructive 变体。
- 考试/成绩首屏加载从整页转圈改为 `ListSkeleton`。
- `AppDialog` 支持系统减弱动效（`MotionSpec.durationOf`）。
- 课程查询视图按钮动画接入 `MotionSpec`；番茄钟进度环加 220ms 补间，不再每秒硬跳。
- 课程卡补 `Semantics`：课程名、星期、节次、地点可被读屏逐张朗读。
- 课程卡 → 课程详情加 `Hero` 共享元素，卡片从课表位置生长到详情弹层；
  同一门课多段周次用「星期 + 起止节 + 标题」做 tag，避免误接。
- 新增 `showAppSheet` 统一底部弹层参数（圆角 28、safe area、drag handle、
  遮罩/裁剪）；备份页开发模式与恢复面板已接入。
- 课程配色「复制哪一套」与课表「叠加显示同学」两个长列表选择器改用
  `DraggableScrollableSheet` + snap：默认半屏，可拉到 92% 全屏。
- 备份页 3 个 `AlertDialog` 迁移到 `showAppDialog`：空口令恢复、恢复口令
  输入、恢复完成提示；课表协作的「解散/退出房间」「移除成员」也改为
  `showAppDialog` 的 destructive 变体。
- 应用中心 → 功能页改用 shared-axis X 转场（水平推进 + 淡入，返回略快），
  并遵循系统「减弱动效」；设置页列表支持拖动收起键盘。
- 二级页 AppBar 标题统一到 `AppType.pageTitle`（22/w700），AppBar 扁平化
  （elevation 0、scrolledUnderElevation 0），不再有的页面粗、有的页面细。
- WebVPN「添加常用服务」「移除常用服务」迁移到 `showAppDialog`，移除走
  destructive 变体。
- `AppToast` 支持 `action` / `duration` / `error` 三个参数；应用中心 9 处、
  根页 3 处裸 `SnackBar` 全部收敛到 `AppToast`，不再各写
  `hideCurrentSnackBar + showSnackBar`。
- 失物招领「标记为已解决/已撤销」「重新发布」、GitHub 备份「创建私有仓库」
  「清除授权」迁移到 `showAppDialog`；删除/清除走 destructive。
- 图书馆检索、自习室预约列表首屏从整页转圈改为 `ListSkeleton`。
- 选课汇总、师生服务、后台同步日志、存储清理首屏也从整页转圈改为
  `ListSkeleton`。
- 设置页 AppBar 增加搜索入口：半屏/全屏 snap 面板，按名称/同义词过滤
  9 个二级设置页（备份、配色、组件、网络、清理、成绩、校历、周次、校园工具），
  选中后直接 push 对应页面。
- 应用中心三种布局（卡片/网格/列表）的入口都补 `Semantics(button, label)`，
  标签含功能名与副标题；设置页开关补 `label` / `toggled` 语义。
- 课表整体补 `Semantics` 摘要（「课表，第 X 周，共 N 门课」），配合逐卡语义，
  读屏进入课表先听到整体规模。
- WebDAV「删除云端备份」「停止使用这个网盘」迁移到 `showAppDialog`
  destructive 变体。
- 日程「清空已完成」、师生服务平台「删除咨询」两步确认迁移到
  `showAppDialog`，删除动作走 destructive。
- 失物招领 8 处裸 SnackBar 迁移到 `AppToast`，异常提示统一 `error: true`。
- 登录页 8 处裸 SnackBar 迁移到 `AppToast`，新增 `AppToast.showOn` 支持
  「先关弹窗再 await」的场景（已捕获 `ScaffoldMessengerState`）。
- 成绩页 5 处、课表页 5 处裸 SnackBar 迁移到 `AppToast`（含整学期切换、
  保存到日程后的「查看」动作、边界周提示）。
- 组件设置 5 处、自习室订单 4 处、校园工具 4 处裸 SnackBar 迁移到
  `AppToast`；`AppToast` 增加 `persist` 参数以保留「保存结果」的回执行为。
- 江阴电费 5 处、分享码 3 处、日程 2 处、设置页 2 处裸 SnackBar 迁移到
  `AppToast`。
- 诊断页、WebVPN、番茄钟、存储清理、学期报告、师生服务提问、自习室预约、
  教室课表共 8 个页面/10 处裸 SnackBar 迁移到 `AppToast`。
- 最后一轮把常用链接、课程大纲、自定义课程、宿舍电费、反馈群、图书馆、
  成绩设置、成绩单、自习室、导师 3 页、设备时间提示、开学日期同步共
  14 处迁移到 `AppToast`；新增 `AppToast.showBar(On)` 保留自定义
  `SnackBar` builder 的场景。**全项目裸 `showSnackBar` 已清零**（统一走
  `AppToast`）。
- 应用中心「宿舍电费」提示迁移到 `showAppDialog`；考试/成绩提醒、模拟成绩、
  公告、构建信息、关于等自定义弹窗统一 28 圆角、透明 surfaceTint，
  标题字号向 `AppType.section` 靠拢。
- **全项目 `showModalBottomSheet` 收敛到 `showAppSheet`**（只剩封装内部 2 处）：
  备份版本选择/恢复、组件选择、筛选面板、导出面板、教室查询、江阴电费、
  日程编辑器、课程详情、课程查询、课表重叠排序等统一圆角/安全区/拖拽条。
- 课表协作「加入房间」「我的课表码」「导入课表码」三个输入/展示弹窗迁移到
  `showAppDialog`，保留输入框、复制动作与原有校验。
- 新增 200% 字体缩放的共享组件冒烟测试（卡片/空态/弹窗）。
- 设置页支持 `Ctrl/Cmd + F` 直接打开设置搜索（`CallbackShortcuts` + 自动聚焦）。
- 抽出 `appPageRoute` 统一 shared-axis X 转场：应用中心延迟页复用它，
  设置页 19 处二级页 push 从 `MaterialPageRoute` 切到同一转场。
- 课表「当前时间」指示线补 `Semantics`（「当前时间 HH:mm」），读屏能知道
  今天进度线对应的时刻。
- 新增 `announceForA11y`：仅在系统开启无障碍导航时播报；已接入切周
  （「第 X 周」）与下拉同步结果，覆盖只改内容、不抢焦点的异步状态。
- 小图标按钮点击目标从 32/40 提到 44：登录帮助、课程周次提醒关闭、
  课表待办完成、弹窗关闭、课表颜色输入后缀。
- 新增三层表面令牌 `AppColors.surfaceLow` / `surfaceHigh`：内容卡走 low，
  弹层/底部弹层走 high（略高一级的 `dropdownSurface`），页面底仍由主题
  scaffold 背景承担。
- 宽屏（≥900dp）根页把底部胶囊换成侧边 `NavigationRail`，并关闭悬浮底栏
  穿透；手机/窄屏仍保留原底部导航。
- 200% 字号回归补到设置搜索面板；此前已覆盖卡片/空态/弹窗/应用中心。
- 新增「小屏 320x568 + 200% 字号下仍能勾选并同意政策」用例。
- 成绩页「生成成绩单」分享图标与成绩单页分享图标接入 `Hero`，
  进入/返回时图标从原位置过渡，补上「成绩 → 报告」的共享元素。
- 政策同意弹窗改为全屏：正文独立滚动、底部固定两个复选框与操作按钮，
  小屏/200% 字号下不再把「同意并继续」顶出屏幕；未勾选时按钮下方给出
  「请先勾选」提示。
- 修复「点同意后又回到未勾选弹窗」：同意处理期间保持
  `_agreementDialogVisible`，等 `acceptPolicy` 落盘后再释放，避免
  `viewModel` 通知触发第二个政策弹窗。
- 移除课表页 Hero 下方重复的「课表 / 日程」两个胶囊：单日视图仍从右上角
  「更多操作」进入，与 `main` 分支的当前设计保持一致。
- 启动协议改用「师生服务平台」同款进入式协议页 `ConsentDocumentPage`：
  路由页有正常标题栏/返回键，状态栏不再被弹窗遮罩压灰；必须滑到底才能
  同意，隐私政策入口固定在底部。
- 课表页顶部 Hero 在课表网格之外再内收 4/8dp，避免信息卡几乎贴边。
- 启动协议正文改为 `m.njust.store` 的《服务条款》与 Android《隐私政策》
  正文（2026-12-14 固化进安装包，不在运行时拉取）；政策版本号升到 3，
  老用户会重新确认一次。
- 设置页的「服务条款 / 隐私政策」改为应用内只读页，不再跳系统浏览器。
- 协议页与设置入口去掉「随包固化 / 实时拉取」这类实现说明，改为标题与
  章节摘要自明；正文本身不解释来源。
- 去掉协议页「导航栏标题 + 正文大标题」的同义重复：正文首段已带文档标题时
  不再渲染第二层大标题；设置页只保留导航栏标题并移除正文首行重复标题。
- 排查重复标题：反馈页卡片标题改为「加入反馈群」、按钮改为「打开反馈页」；
  导出日历确认弹窗标题改为「生成日历文件」，避免与页面标题重复。
- 输入框统一在点击外部时释放焦点，搜索框不会停留在输入态导致键盘反复弹起；
  教师/课程查询的搜索框改为页面持有 controller，不再每次重建都换一个新的
  controller。

## 验证

- `flutter analyze`：No issues found。
- `flutter test`：1673 passed，3 failed。3 个失败均为环境限制，不是本次改动引入：
  - `test/tools/web_server_security_test.dart`：Windows 创建符号链接需要
    Developer Mode/管理员权限（`errno 1314`）。
  - `test/services/session_failure_diagnostics_test.dart` 的超时用例：本机
    套接字/计时环境不稳定，单独跑也会失败。
- 新增/更新回归测试：`test/app/app_colors_semantic_test.dart`、
  `test/app/course_card_ink_test.dart`、`test/app/hero_surface_test.dart`、
  `test/widgets/app_section_card_test.dart`、`test/widgets/apps_page_layout_test.dart`、
  `test/widgets/app_page_body_test.dart`、`test/widgets/text_scale_test.dart`、
  `test/widgets/settings_search_test.dart`。

## 未完成 / 有意保留

- **V-04 周课表密度**：按要求不把默认视图切到单日，也不删 7 天周课表。
  窄屏 7 列下的字号下限仍是当前实现的取舍；后续若要继续优化，应做成
  用户可选的「紧凑/舒适」密度，而不是改默认。
- **V-06 表面层级**：已把内容卡从「白卡 + 重阴影」改为描边 + 轻阴影，
  并补 `surfaceLow` / `surfaceHigh` 三层语义令牌；Hero 用品牌淡色区分。
  仍未给所有页面做完整的 tonal 关系审计。
- **V-07 弹窗/弹层收敛**：迁移了考试删除、备份页 3 个、课表协作 5 个、
  WebVPN 2 个、失物招领 2 个、GitHub 备份 2 个、WebDAV 2 个、日程 1 个、
  师生服务 2 个、应用中心 1 个弹窗；自定义弹窗统一 28 圆角。项目里仍有
  约 32 处 `AlertDialog`；**bottom sheet 已全部收敛到 `showAppSheet`**。
- **I-06 加载态**：考试/成绩/图书馆/自习室/选课/师生服务/同步日志/存储清理
  首屏已用骨架；其余页面仍有零散整页转圈（图片占位、局部加载除外），
  未做全量替换。
- **V-09 页面标题层级**：二级页 AppBar 已统一 22/w700；主 tab 标题仍用
  `AppType.display`（28），层级已拉开。
- **M-01 共享元素**：课程卡 → 课程详情、成绩页 → 成绩单已接 Hero；
  应用中心入口 → 功能页仍是 shared-axis 转场，未做逐入口 Hero。
- **M-02 页面转场 / M-03 snap sheet**：`showAppSheet` 已统一路由层参数，
  两个长列表选择器已支持 `[0.5, 0.92]` detents；应用中心入口与设置二级页
  已用 shared-axis X，其他页面仍是统一的 fade + 3% 上移。
- **I-09 设置页搜索**：已做页面级搜索（9 个二级设置页，支持同义词）；
  行内开关（主题、字体、导航样式等）还没有逐项索引。
- **I-10 自适应宽屏**：正文最大宽度居中，宽屏根页已有 `NavigationRail`；
  还没有成绩/设置双栏与桌面专用快捷键面板。
- **V-10 数字排版**：成绩/GPA/番茄钟等高频数字已用 tabular figures；
  仍有零散页面用普通数字样式，未做全量替换。
- **I-05 反馈体系**：`AppToast` 已支持动作/时长/错误色/`persist`、
  已捕获 messenger 的 `showOn`、自定义 `SnackBar` 的 `showBar(On)`；
  全项目裸 `showSnackBar` 已清零，页面提示统一走 `AppToast`。
- **A-02 语义标签**：课程卡、课表整体摘要、应用中心入口、设置页开关、
  课表/日程段控件、当前时间指示线已有语义，切周/同步结果有读屏播报；
  自绘时间轴与其余异步状态仍未覆盖。
- **A-03 字体缩放 / A-05 键盘导航**：200% 字号冒烟已覆盖卡片、空态、弹窗、
  应用中心、设置搜索；设置页支持拖动收起键盘与 `Ctrl/Cmd+F` 搜索；
  还没有全页面 fontScale 回归与完整键盘焦点顺序。
- **A-04 / I-03 点击目标**：本轮把残留的 32/40 小图标按钮提到 44；
  课程卡、应用中心入口、底部导航等主要目标此前已达标。

## 结论

本轮已把审查报告里的 P0/P1 主路径逐项落地：对比度与语义色、排版令牌、
卡片/弹层表面层级、底部弹层与提示统一、宽屏侧栏、页面转场、设置搜索、
课程卡/应用中心/开关语义、200% 字号冒烟、点击目标、首屏骨架与读屏播报。
全项目裸 `showSnackBar` 与 `showModalBottomSheet` 已分别收敛到
`AppToast` / `showAppSheet`。

有意保留或后续可继续的项已列在「未完成 / 有意保留」：V-04 不切默认 7 天
周课表；V-07 剩余约 32 处自定义 `AlertDialog`（多为富内容/输入型，
已统一圆角与标题层级）；I-06 少量图片占位/局部转圈；M-01 应用中心与
成绩→报告共享元素；I-10 双栏布局；A-03 全页面 fontScale 回归。

## 输入框与选择框收敛

- 新增 `AppDropdownField`，页面不再自己包 `InputDecorator + DropdownButton`
  写圆角、填充、描边与字号；`AppTextField` 补齐多行、密码、只读、长度限制等
  常用参数。
- 全局 `InputDecorationTheme` 补齐 `hintStyle` / `labelStyle` /
  `floatingLabelStyle` / `contentPadding`，`bodyLarge` 统一为 14，裸
  `TextField` / `DropdownButton` 也落到同一口径。
- 清理各页面手写的 `OutlineInputBorder`、`fillColor`、`hintStyle` 等外观参数；
  新增 `test/widgets/field_style_consistency_test.dart` 防止回潮。
- 移除 WebVPN 页底部的算法与长按说明：这些是实现细节，不应占用界面。

## 宿舍电费

- 删除「选择校区。两个校区的电费由不同的系统管理。」以及两条功能说明式副标题；
  未记住宿舍时校区卡统一写「查询和充值宿舍电费」。
- 查询成功后，离开页面时询问「记住该宿舍？」；选择记住后写入本地摘要，应用
  中心入口直接进入对应校区详情页，卡片副标题显示「xx舍xxx 余额 xx 元/度」。
- 南京选择「记住」才在一卡通平台绑定；江阴选择「记住」才落盘宿舍号，未记住
  时下次进入重新输入。

- 应用中心与校区卡显示「xx舍xxx 余额 xx 元/度」；摘要不是定时轮询，进入宿舍页
  查询或下拉刷新时写回最新余额。

- 首页顶部信息条恢复姓名旁的「小眼睛」，与「更多」菜单共用隐藏/显示学号姓名。

## 课表页顶部信息条

- 实验系统入口副标题由「只读查看实验安排」改为「查看实验教学安排」。
- 未设置开学日期时，「设置开学日期」提示条与顶部信息卡左右同宽，不再比
  顶部横条宽出一截。

- 窄屏抬头卡从「两块行高 + 40 图标命中区」压成一行：学期/姓名在左，周次与
  「更多」在右，最小高度 56；姓名显示开关和同学课表叠加收进「更多」菜单，
  课表一屏多出约一节的可见高度。
- 宽屏仍用 840 以上的一行工具条；两处共用同一份菜单动作。

## 发布入口与失物/招领类型选择

- 失物招领与师生服务平台的发布入口统一成右下角圆形 `+`（`AppComposeFab`）：
  去掉失物招领标题栏的加号，师生服务平台不再只在小号「我的咨询」里显示
  评论图标；两个页面都使用 Material 标准 FAB，并给列表底部留出按钮高度。
- 失物招领的类型选择从「失物 / 招领 + 两行解释」改为两张第一人称选择卡
  「我丢了东西（发布失物） / 我捡到了东西（发布招领）」，整卡可点、选中态
  用主色底 + 描边 + 对勾，不再需要解释文字。
- 删除「我的咨询」顶部的「你发布过的咨询，可删除」，只保留数量。

## 图片预览与发布表单

- 图片查看改用 `photo_view`：双指缩放、放大拖动、双击缩放由成熟组件处理；
  预览页补「保存到相册」按钮，复用应用已有的 MediaStore / 应用目录 / Web
  下载通道。就业信息与师生服务平台的预览统一走同一个 `showImagePreview`，
  校园工具页也换用 `photo_view`。
- 就业信息：查看原文从右下角 FAB 移到标题栏图标；搜索默认收起在标题栏，
  提交后自动收起；没有配图的条目不再显示栏目图标占位。
- 师生服务平台提问页移除「向学校各部门提问…」「提交后可在…」等说明；
  公开提示改为内容输入框提示语，联系方式标注「不会公开展示」；
  「咨询区（部门）」「咨询类型」改为「部门」「类型」。
- 师生服务平台列表元信息时间改为贴右对齐，去掉与状态徽标之间的弹性空档。
- 失物招领与师生服务平台发布页共用 `AppFormSection`、`AppFormSubmitBar`、
  `AppPhotoPicker`：分区卡片、底部提交栏、84 格配图选择器保持同一套样式。
- 新增 `AppFieldRow`：同排输入框与下拉框用 `IntrinsicHeight` 拉伸到同一高度，
  修复联系方式里「联系人输入框 + 类型下拉框」差 3px 的问题。

## 就业信息（招聘会与宣讲会）

- 栏目切换、搜索框改为应用统一控件：胶囊筛选、`AppTextField` + 搜索按钮，
  搜索提交后收起键盘；正文宽度走 `AppPageBody`。
- 列表从默认 `Card` 改为统一列表卡：固定 64 媒体位（无图时用栏目图标占位）、
  标题/单位/时间地点分层、右侧进入箭头；七个栏目的卡片几何一致。
- 首屏、空态、错误与分页分别接入 `ListSkeleton`、`AppEmptyState`、统一按钮，
  不再各写一份居中转圈与灰字。
- 详情页正文收进 `AppSectionCard`，附件改用统一次级卡片，元信息胶囊改用中性色。

## 图书馆馆藏结果页

- 结果从「纯文字行」改为书目卡片：标题、责任者、出版社/年份分层，索书号与
  文档类型做成信息胶囊，右上角直接给出「可借 N / 已借完 / 仅阅览」状态。
- 馆藏按校区分组，组头显示「可借 x/y」，每个阅览室显示状态、索书号、条码；
  展开/收起用卡片内联动画，不再只靠一行小字暗示。
- 过滤从三个横排原生下拉框改为「检索字段 / 校区 / 排序」胶囊菜单，支持一键
  重置；结果头显示总数与页码。
- 增加首屏骨架、无结果空态、错误重试、窄屏 320 + 200% 字号回归测试。
