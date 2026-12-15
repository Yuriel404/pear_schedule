# 梨课程 UI/UX 设计调研与可落地改进建议

> 目标：为 Flutter + Material 3 的中国高校课程表 App 找到可借鉴的成熟设计，并转成「组件/令牌级」改进项。
> 项目侧事实来自代码：`lib/widgets/schedule_grid.dart`、`schedule_card_content.dart`、`schedule_row_height.dart`、`lib/views/schedule_page.dart`、`apps_page.dart`、`settings_page.dart`、`lib/app/app_colors.dart`、`floating_nav_bar.dart`、`course_detail_sheet.dart`、`app_dialog.dart`。

## 0. 方法与可信度说明

- `m3.material.io` 是纯前端渲染站点，`web_fetch` 直连只返回 `<title>`（HTTP 200 但无正文）；本报告改用 `https://r.jina.ai/` 只读代理渲染**同一官方 URL** 后取正文（访问成功，见来源清单）。结论仍以官方 spec 原文为准。
- 数值以 M3 官方 spec + Flutter 官方 API 文档（M3 实现）+ WCAG 2.1 为准；无法在线核实的条目标注「未核实」。
- 项目已有不少做对的地方，**不要回退**：`ScheduleCardContent` 先量后画（不溢出）、`schedule_row_height` 自适应行高封顶 1.7 屏、30s 时间 ticker、`AppColors.textSecondary` 已按 WCAG 调到 6.18:1、`app_dialog` 已按 M3（28dp/560dp/24dp/error 语义）实现。
- `超级课程表 / WakeUp 课程表 / 番茄课程表 / Google Calendar / Apple Calendar` 的官方页在此环境为 SPA 或无可引用文档，**未在线核实**；相关判断只作常识性备注，不作为建议的唯一依据。

## 1. 调研来源清单

| # | URL | 讲了什么 | 访问 |
|---|-----|---------|------|
| 1 | https://r.jina.ai/https://m3.material.io/components/navigation-bar/specs | 导航栏 anatomy、颜色角色、状态层（hover 8%/focus 10%/pressed 10%）、3/4/5 项配置、compact 竖排/medium 横排、baseline 已不推荐 | ✅ 成功（代理渲染） |
| 2 | https://r.jina.ai/https://m3.material.io/components/cards/overview | 卡片三变体（elevated/filled/outlined）、内容可含标题/支持文本/按钮/列表、M3 降低 elevation 默认无阴影 | ✅ 成功 |
| 3 | https://r.jina.ai/https://m3.material.io/styles/color/roles | surface container lowest→highest 五级、surface/surface container 分工、outline vs outline variant、error 静态色、snackbar 用 inverse 色、角色配对至少 3:1 | ✅ 成功 |
| 4 | https://r.jina.ai/https://m3.material.io/components/lists/specs | 列表行：label 左 16dp、trailing 右 24dp、target 48dp、分隔线 inset 16/24dp、≥88dp 时顶部对齐、expressive 选中圆角 16dp | ✅ 成功 |
| 5 | https://r.jina.ai/https://m3.material.io/components/dialogs/specs | 对话框：28dp 圆角、宽 280–560dp、四边 24dp、按钮间距 8dp、标题-正文 16dp、正文-按钮 24dp | ✅ 成功 |
| 6 | https://r.jina.ai/https://m3.material.io/components/search/specs | 搜索：搜索栏高 56dp、容器宽 360–720dp、未聚焦 24dp/聚焦 12dp 内边距、docked/full-screen 两种布局 | ✅ 成功 |
| 7 | https://r.jina.ai/https://m3.material.io/components/snackbar/specs | snackbar 用 inverse surface/on surface/inverse primary；单行/双行/带操作变体 | ✅ 成功 |
| 8 | https://r.jina.ai/https://m3.material.io/styles/typography/type-scale-tokens | 15 baseline + 15 emphasized；Major Second 比例（1.125）、基准 14；中文属 medium 语言高度（约高 7%）；固定高度组件按 small 语言高度设计 | ✅ 成功 |
| 9 | https://r.jina.ai/https://m3.material.io/foundations/layout/applying-layout/window-size-classes | 断点：compact <600、medium 600–839、expanded 840–1199、large 1200–1599、XL 1600+；compact 用导航栏、medium+ 用导航栏/导航栏轨；compact 用 bottom sheet、medium+ 用 dialog/menu；中等窗口低密度设置可用双栏 | ✅ 成功（重定向到 breakpoints/overview） |
| 10 | https://r.jina.ai/https://m2.material.io/design/communication/empty-states.html | 空状态：非交互插图 + 标语；标语不要写成 CTA；可用 starter content/教育内容（可关闭）；best match | ✅ 成功（M2 归档页） |
| 11 | https://r.jina.ai/https://developer.android.com/develop/ui/views/theming/darktheme | 深色主题：提供 浅色/深色/跟随系统（推荐默认跟随系统）；避免硬编码颜色，用主题属性；测试通知/小组件/启动页 | ✅ 成功 |
| 12 | https://api.flutter.dev/flutter/material/NavigationBar-class.html | Flutter M3 NavigationBar：目的地、labelBehavior、主题参数、不随 visualDensity 缩放 | ✅ 成功 |
| 13 | https://api.flutter.dev/flutter/material/Card-class.html | Flutter M3 Card 三变体、卡片整体可点进入详情、与 ListTile 组合 | ✅ 成功 |
| 14 | https://api.flutter.dev/flutter/material/SearchBar-class.html | Flutter M3 SearchBar/SearchAnchor：搜索栏 + 搜索视图、leading/trailing 规范 | ✅ 成功 |
| 15 | https://www.w3.org/WAI/WCAG21/Understanding/contrast-minimum.html | 正文对比度 ≥4.5:1，大文本（≥18pt/24px 或 14pt 粗体）≥3:1；中文有等效大字号说明；禁用控件豁免；占位文字计入 | ✅ 成功 |
| 16 | https://raw.githubusercontent.com/JonasWanke/timetable/main/README.md | Flutter 日历组件：多日/周视图、整周吸附（VisibleDateRange.week）、时间轴缩放（最小 15 分钟）、可配置 now indicator（线色/形状）、拖拽事件、时间遮罩、明暗主题 | ✅ 成功 |
| 17 | https://github.com/ClassIsland/ClassIsland（README：https://raw.githubusercontent.com/ClassIsland/ClassIsland/master/README.md） | Windows 课表软件：显示当天/当前课程信息、上课提醒、多周轮换、临时换课、自动主题色、组件化信息 | ✅ 成功 |
| 18 | https://raw.githubusercontent.com/ninocss/UntisPlus/main/README.md | Flutter 校园课表 App：日/周课表、课程详情、进度指示、手势导航、调课/停课/换教室、空闲教室搜索、M3 Expressive、深色/AMOLED、桌面小组件 | ✅ 成功 |
| 19 | https://raw.githubusercontent.com/Etar-Group/Etar-Calendar/master/README.md | 开源日历：月/周/日/议程视图、Material、明暗主题、离线日历、议程小组件 | ✅ 成功 |
| 20 | https://raw.githubusercontent.com/nextcloud/calendar/main/README.md | 日历应用：搜索、提醒、free/busy、任务集成、WebCal | ✅ 成功 |
| 21 | https://raw.githubusercontent.com/yuzhanglong/Flutter-TimeTable/master/README.md | 中文课程表 Demo：首页课表布局参考应用商店课表 App、底部弹出面板、设置拆分为账号/个性化/班级等子页 | ✅ 成功 |
| 22 | https://api.github.com/search/repositories?q=timetable+flutter+in:name,description&sort=stars&per_page=10 | 发现开源课表/日历项目（JonasWanke/timetable、UntisPlus、Flutter-TimeTable 等） | ✅ 成功 |
| 23 | https://m3.material.io/components/navigation-bar/overview 与 https://m3.material.io/components/cards/specs | 官方组件页（直连） | ❌ 仅返回标题（SPA） |
| 24 | https://m2.material.io/design/components/cards.html、https://m2.material.io/design/navigation/settings.html | M2 卡片/设置页 | ❌ 前者 SPA 仅标题；后者 404（M3 无官方 settings 组件页） |
| 25 | https://developer.apple.com/design/human-interface-guidelines/settings | Apple HIG 设置 | ❌ 仅标题（前端渲染） |
| 26 | https://sspai.com/search/post/%E8%AF%BE%E7%A8%8B%E8%A1%A8 | 少数派课程表文章检索 | ❌ 仅标题（SPA） |
| 27 | https://r.jina.ai/https://m3.material.io/styles/color/dark-theme、https://r.jina.ai/https://m3.material.io/foundations/accessible-design/accessibility-basics | M3 深色主题、无障碍基础 | ❌ 页面 shadow DOM 未渲染出正文（改用 #3/#9/#11/#15 支撑同类结论） |
| 28 | https://developer.android.com/develop/ui/compose/components/navigation-bar | Compose 导航栏 | ⚠️ 200 但正文被导航截断，仅作参考 |
| 29 | https://material-web.dev/components/navigation-bar/ | Material Web 导航栏 | ❌ 404 |

## 2. 可直接采纳的 10 条设计改进

### R1｜课表顶部加「下一节课」摘要（P0）

- **现状**：`schedule_page.dart:1290-1300` 依次堆叠 Hero 渐变卡（`heroSurface #9988E6`）、登录/同步提示、`CourseWeekChangeCard`，首屏网格高度被压缩；Hero 只有「第 X 周 + 日期」，看不到「下一节在哪」。
- **参考**：ClassIsland 以「当天/当前课程信息」为第一信息；UntisPlus 强调 day-at-a-glance + 进度指示；timetable 支持 now indicator。
- **落地**：Hero 底部加一行 32dp 摘要，复用 `_now` ticker：`下一节 14:00 · 高等数学 · 教1-201`；正在上课时改为 `正在上 13:30-15:05 · 物理 · 实验楼302` + 剩余 48min。字号 `bodyMedium 13sp`，颜色 `AppColors.heroOnSurface`（90% 不透明），点击滚动定位到当天对应卡片。Hero 固定高 96dp、左右 16dp、圆角 20dp。令牌：`heroSurface` / `heroOnSurface` / `textTheme.bodyMedium`。
- **依据**：#16、#17、#18、#2

### R2｜设置页从「大卡片堆叠」改为 M3 列表分组 + 搜索 + 危险区（P0）

- **现状**：`settings_page.dart` 每个分组是一张 radius 16 + 阴影白卡，卡内 18sp/w700 标题、13sp 说明、卡间距 16；10+ 个子页（`TodayIndicatorSettingsPage`、`NavBarSettingsPage`…）每页顶部又重复 18sp 标题 + 13sp 说明；无搜索、无危险操作区（「清除设置」只是 OutlinedButton）。
- **参考**：M3 lists 行规格（label 左 16dp、trailing 右 24dp、target 48dp、分隔线 16/24dp、≥88dp 顶部对齐）；breakpoints 明确「中等窗口低密度设置适合双栏」；dialog 规格与 error 语义色。
- **落地**：一级页改 `ListTile` 列表。组标题 `labelLarge 14sp/w600/textSecondary`（上 16、下 8、左右 16）；行高 56（仅标题）/72（标题+副标题）；title `bodyLarge 16sp`、subtitle `bodySmall 12sp textSecondary`；trailing 为 `Switch` 或 `Icon(Icons.chevron_right_rounded, size: 20)`；分隔线 1dp `AppColors.divider`、indent 16、右侧 16；顶部加 44dp 设置搜索框；危险区独立置底（清除缓存/退出登录/删除本地数据），文字 `Theme.of(context).colorScheme.error`，用 TextButton 不用红色 FilledButton，二次确认走 `showAppDialog`；子页删除页内重复大标题（AppBar `titleLarge 22sp` 即可）、每页 ≤7 项；≥600dp 双栏（左 240 分组导航 + 右列表）。
- **依据**：#4、#9、#5、#3

### R3｜首屏网格前只留 1 张 Hero + 1 条提示（P1）

- **现状**：同 R1，Hero、同步提示、`CourseWeekChangeCard`、`ClockSkewWarningCard` 可能同时出现，首屏可见节次被压到 5-6 节。
- **参考**：M3 卡片「一张卡承载一个主题」；surface container 层级用来表达层次而非多层卡片叠加。
- **落地**：网格上方只保留 Hero（96dp）+ 最多 1 条 40dp 提示条；`CourseWeekChangeCard` 收进 Hero 右上「更多」菜单；同步/登录提示改单行 `MaterialBanner` 风格（icon 20 + 13sp + 右侧文字按钮），按优先级只显示一条；Hero 与网格间距 12dp。令牌：`cardSoft` 作提示条底、`accentDeep` 作操作文字。
- **依据**：#2、#3

### R4｜当前时间线升级为「线 + 时间气泡」，并减少今天列的视觉叠加（P1）

- **现状**：`schedule_grid.dart:1427` 已有 `_nowIndicatorTop`（30s ticker、可开关），今天列同时有 tint 底色、进度填充、描边三种视觉；线本身没有时间文字，用户要抬头看时间轴。
- **参考**：timetable 的 `NowIndicatorStyle`（lineColor + 形状可配）；日历类产品的 now line 通常带时间气泡；M3 用 tertiary 做小强调、error 专用于错误。
- **落地**：时间轴侧加 44×18dp 气泡（圆角 9dp、11sp/w600、`accentDeep` 底 + 白字）显示 `HH:mm`；线宽 2dp、左端 6dp 圆点；**不要用 error 红**（红色在本项目是错误语义）；只在「今天列」显示。默认组合=线+气泡，进度底色/描边降为可选（三者同开易糊）；ticker 改 `ValueNotifier<DateTime>` + `AnimatedBuilder` 只重绘指示线，避免每 30s `setState` 重建整张网格。
- **依据**：#16、#3、#17

### R5｜周切换：7 日 chip 条 + 收紧横滑阈值 + 边界反馈（P1）

- **现状**：`schedule_page.dart:1343-1354` 用全屏 `onHorizontalDragEnd`（velocity <250 直接 return）切周；`week_selector.dart` 是 Hero 上的下拉；「整学期」视图直接禁用横滑；表头没有可点的日期条。
- **参考**：timetable 的 `VisibleDateRange.week`（横滑吸附到整周）与 `TimeController`；UntisPlus 的手势导航；M3 compact 单栏、内容优先。
- **落地**：表头下加 7 日 chip 条（高 32dp、圆角 999、间距 6dp、左右 16dp；选中 `accentTint` 底 + `accentDeep` 字，未选 `textSecondary`，今天加 2dp 下划线/圆点），点击进入当天 agenda；横滑阈值 `velocity.abs() > 300 && 位移 ≥24dp`，且手势只绑定网格空白层（卡片 `InkWell` 优先，避免与长按冲突）；到第 1/20 周边界 `HapticFeedback.lightImpact()` 且不切换；整学期视图改为 `SegmentedButton`（整学期/按周）而不是吞掉横向手势。
- **依据**：#16、#9、#18

### R6｜应用中心加搜索、固定网格节奏、常用可管理（P1）

- **现状**：`apps_page.dart` 有 3 种布局；网格按 520/760/1000dp 变 4/5/6/7 列，图标块 48dp、tile padding 6、gap 8、标题 12sp 最多 2 行（按文本量动态测行高）；有「常用」星标与编辑态；**没有搜索**。
- **参考**：M3 search 搜索栏高 56dp、左右 24dp、docked/full-screen 两种布局；M3 breakpoints；常见 App 中心 4 列（手机）/6-8 列（平板）、图标 48、标题 12sp。
- **落地**：顶部加 56dp `SearchBar`（左右 16dp，点击进入 `SearchAnchor` 全屏搜索，搜索服务名/别名/拼音首字母）；手机固定 4 列、600–839 用 6 列、≥840 用 8 列（避免 520dp 处突变）；gap 4/6 → 8/8；标题固定 2 行高（lineHeight 1.2）替代动态测量，保证行对齐；分组标题 `labelLarge 14sp/w600/textSecondary`；「常用」≤8，空时给空状态提示「长按图标加入常用」；编辑态改为**长按进入**并显示星标（当前入口发现性低）。
- **依据**：#6、#9、#4

### R7｜底部导航：手机保留品牌胶囊，≥600dp 换 NavigationRail（P1）

- **现状**：`floating_nav_bar.dart` 胶囊高 64dp、圆角 28、边距 12、最大宽 420；支持悬浮/贴底；文件注释明确「真正的平板形态 NavigationRail 还没做」。
- **参考**：M3 navigation bar：compact 竖排、medium 横排，容器 `surface container`、选中指示 `secondary container`、状态层 8/10/10%，3–5 个目的地；breakpoints 建议 compact 用导航栏、medium+ 用导航栏轨。
- **落地**：手机胶囊保留（品牌资产）：左右/底部边距 12→16，选中指示块 64×32、圆角 16、文字 `labelMedium 12sp`，点击 `HapticFeedback.selectionClick()`；≥600dp 用 `NavigationRail`（minWidth 72、labelType all、indicatorColor `secondaryContainer`），内容区 maxWidth 840 居中；不在平板继续放大 420 宽胶囊；**不实现** M3 Expressive 的 flexible nav bar（Flutter 未提供，成本高）。
- **依据**：#1、#9、#4

### R8｜深色模式令牌收敛到 surface container 层级，去重阴影（P1）

- **现状**：`app_colors.dart` 默认紫的深色值硬编码（`#322E48` 页面/`#3B3655` 浅卡/`#302C45` 导航），阴影 `0x22000000`；只有自定义 seed 才走 `colorScheme.surfaceContainerLow/High`。`textSecondary` 已按 WCAG 调过（浅色 6.18/5.69/5.14:1）。
- **参考**：M3 color roles 五个 surface container 层级、outline variant 用于分割线；Android 深色主题建议「浅色/深色/跟随系统，默认跟随系统」、避免硬编码颜色；WCAG 4.5:1。
- **落地**：深色下统一映射：页面 `surface`、卡片 `surfaceContainerLow`、卡片内浅层 `surfaceContainer`、底部导航 `surfaceContainer`、弹窗/菜单 `surfaceContainerHigh`；默认紫也纳入同一映射（可用 `ColorScheme.fromSeed(seedColor: primary, brightness: dark).copyWith(surface: 品牌深紫底)` 保留品牌感）；深色卡片阴影改为 0 + 1dp `outlineVariant` 描边（M3 用色调而非阴影表达高度）；主题设置提供 浅色/深色/跟随系统（默认跟随系统）；加 token 单测：`textSecondary` on `card`/`cardSoft`/`surface` ≥4.5:1、`accentDeep` on surface ≥3:1。
- **依据**：#3、#11、#15

### R9｜抽出统一 `AppEmptyState`，空状态文案与结构规范化（P2）

- **现状**：`schedule_page.dart:1311-1328` 有 `_SchedulePlaceholder`（icon/title/message/onRefresh）覆盖「未登录/暂无课表」；成绩、考试、空教室、应用中心空分组等页面各自实现，详略不一。
- **参考**：M2 空状态：非交互插图 + 标语，标语不要写成 CTA；可用 starter content（示例内容）与可关闭的教育内容。
- **落地**：抽 `AppEmptyState`：96dp 圆底 `placeholderTint` + 48dp icon（`accentDeep`）；标题 `titleMedium 16sp/w600`；说明 `bodyMedium 14sp/textSecondary`、居中最多 2 行；至多 1 个 FilledButton + 1 个 TextButton；上下 padding 32dp。文案规则：标题陈述状态（「还没有课表数据」），按钮用动词（「重新同步」「查看示例课表」）；未登录态给「查看示例课表」只读预览（starter content）。
- **依据**：#10、#2

### R10｜课程详情底部面板向 M3 规格靠拢（P2）

- **现状**：`course_detail_sheet.dart` radius 32、拖拽条 44×5、内容 padding 20、最大高 88%；`app_dialog.dart` 已按 M3（28dp/560dp/24dp/error）做得很好；但项目里仍有自绘 bottom sheet（`agenda_editor_sheet.dart` 等）。
- **参考**：M3 dialogs：28dp 圆角、280–560dp 宽、四边 24dp；breakpoints：compact 用 bottom sheet、medium+ 用 dialog/menu；lists 行规格。
- **落地**：详情面板 radius 32→28、拖拽条 44×5→32×4、内容 padding 20→24；面板内信息行统一 `ListTile`（56/72dp）；≥600dp 改用 docked dialog（右侧 360dp 侧栏或居中 dialog），不再全宽底部面板；新弹窗一律走 `showAppDialog`，避免 `AlertDialog`/自绘并存。
- **依据**：#5、#9、#4

## 3. 课表页专项建议

- **信息层级（从上到下）**：Hero 摘要（周次/日期/下一节，96dp）→ 7 日 chip 条（32dp）→ 表头（32-36dp）→ 网格；时间轴列宽 40-44dp，节次编号 11sp，午休/晚休带 12sp label、底色用 `cardSoft`（比网格深一档）。
- **课程卡内容排布**：固定三层：课程名（动态 12-16sp，平板封顶 14sp）→ 教室（11-13.5sp）→ 节次（同教室字号，可关）。现有 `height: 1.42`（紧凑 1.12）要保留——中文按 M3 属 medium 语言高度（约 +7%），行距不能按 Roboto 默认压。标题优先、副行可省；连续多节同一课程只在首格显示完整内容，其余格顶对齐显示课程名 + 左侧 3dp 色条（圆角 2），避免四格重复大段文字。
- **当前时间线**：见 R4。补充：线画在课程卡下层（`Stack` 中置于卡片前），避免 2dp 线横穿文字；仅今天列；「今天列 tint」（8% accent）与「进度填充」二选一，默认只开 tint。
- **周切换与空状态**：见 R5/R9；整学期视图用 `SegmentedButton` + 20 周总览格（1-20 周，当前周 accent 实心、有课周圆点），点击跳周。
- **手势冲突**：保留「长按空白建课」「点卡详情」「长按卡片编辑」；新增「双击今天列回到本周」；**不要**加双击缩放/自由拖拽（见第 5 节）。横滑判定放空白层，卡片 `InkWell` 优先。
- **平板（≥840dp）**：左侧时间轴+网格，右侧 320-360dp 详情栏（选中的课程卡详情直接显示，替代底部面板），而不是把卡片同比放大；列宽上限约 120dp，多余空间做两侧留白。
- **性能注意**：30s ticker 若仍 `setState` 整张网格，建议改为 `ValueNotifier` 局部重绘（时间线 + Hero 摘要两个独立监听），这是长时挂前台时的 jank 来源。

## 4. 应用中心与设置页专项建议

- **应用中心分组**：常用（≤8）/ 学习 / 生活 / 查询 / 其他；组间 16dp、组标题 `labelLarge 14sp/w600/textSecondary`；入口 48dp 图标块 + 24dp icon + 圆角 14 + 12sp 标题；手机 4 列、600–839 6 列、≥840 8 列。
- **应用中心搜索与编辑**：顶部 56dp `SearchBar`，搜索名/别名/拼音首字母；长按进入编辑态（星标常显、可拖拽排序）；空分组不渲染标题；列表布局行 56/72dp、icon 24、trailing chevron 或状态文案；卡片布局只留给「常用」区或平板，避免几十个入口都做成大卡。
- **设置页分组顺序建议**：账号与同步 / 课表显示 / 通知提醒 / 外观与主题 / 应用中心 / 数据与备份 / 隐私与安全 / 关于；每页 ≤7 项、二级页不再套三级页。
- **设置行规范**：开关行 = ListTile + trailing `Switch`（无 chevron）；跳转行 = title + subtitle + trailing `chevron_right` 20；值行 = trailing 12sp `textSecondary` 值文本 + chevron；分隔线只画组内，组间靠 16dp 间距。
- **危险操作**：清除缓存/退出登录/删除本地数据集中置底，`colorScheme.error` 文字按钮 + `showAppDialog` 二次确认（对话框已是 M3 规格，可直接复用）；不要用整行红色背景。
- **平板**：≥600dp 双栏（左 240 分组导航 / 右列表），M3 明确说中等窗口下低密度设置适合双栏；比在手机断点强行加宽卡片更有效。

## 5. 不建议照搬的做法

1. **M3 Expressive 的 flexible navigation bar / expressive lists**：Flutter M3 尚未提供，项目已有品牌胶囊 + 自定义列表，照搬会出现两套导航语言。参考 #1 中「baseline 不推荐」只适用于 Android 端，不代表 Flutter 能直接落地。
2. **Google/Apple Calendar 式自由时间轴 + 拖拽建课/双指缩放**：中国高校按「节次」排课，拖到 8:37 无意义；双指缩放会与固定节次网格、`scheduleRowHeightMode` 冲突。
3. **Apple Settings 式白卡分组 + 大圆角 + 右箭头**：与 M3 列表/项目现有卡片体系冲突，iOS 味重，且在深色下增加阴影层级。
4. **AMOLED 纯黑 + 高饱和课程色**：纯黑上大面积高饱和色块对比过强，色弱用户不友好；用 M3 tonal 色 + 降低饱和 + 左侧 3dp 色条。
5. **把课程卡做成强投影浮起**：M3 卡片默认低 elevation/无阴影，项目已用 `shadow` 很克制；再加投影会和 Hero、弹层抢层次。
6. **首页堆学习统计/番茄钟/倒计时等增长模块**：目标场景是「看下节课在哪、查成绩、查考试」的高频短时，模块堆叠会稀释核心信息（ClassIsland 反而把「当前课程」做成第一信息，可借鉴的是收敛不是扩张）。
7. **底部导航加第 5 项或叠加 FAB**：M3 建议 3–5 个目的地，项目 4 个正好；悬浮胶囊上再压 FAB 会遮挡。
8. **所有弹窗统一改成 BottomSheet（或反之）**：M3 按断点选，compact 用 bottom sheet、medium+ 用 dialog/menu。

## 6. 需要真机确认的假设清单

1. `textScale 1.3 / 2.0`（系统大字）下，课程卡标题/教室行数是否仍成立（中文行高比 Roboto +7%，`schedule_row_height` 的 1.42/1.7 封顶是否够）。
2. 平板 600–839dp 切 `NavigationRail` 后，现有「悬浮胶囊/贴底」设置项是否需要隐藏或迁移，避免两套导航同时出现。
3. 横滑切周（现 velocity 250 全屏包裹）与课程卡长按、课程内滚动的手势竞争；改 300 + 24dp 后是否误触减少。
4. 悬浮胶囊遮挡最后一行课程（`floatingNavBarCoverHeight`）在 3 键/手势导航、横屏、平板上的实际高度。
5. 深色默认紫硬编码值与自定义 seed 切换时是否出现「两套深色」（nav/card 色差接近 2% 的问题）；`outlineVariant` 描边替代阴影后的层次是否够。
6. 应用中心 4 列在 360dp 小屏、固定 2 行标题后是否截断；12sp 单行是否需要 tooltip/详情页。
7. 时间气泡 44×18 与课程卡重叠时 11sp 白字可读性；2dp 线穿过深色卡片时的对比度。
8. `SnackBar`/提示条在悬浮导航上方是否被遮挡（需用 `floatingNavBarInset` 计算 bottom margin）。
9. 平板双栏（课表详情栏 320-360、设置左导航 240）在 840dp 最小 expanded 下是否够用；不够则先单栏。
10. 系统「高对比度文字」「减弱动画」开启时，token 与 `MotionSpec` 动效是否按预期降级。
11. R1 的「下一节」摘要依赖节次时间表：跨午休/晚休、单双周、临时调课/停课、考试周的边界情况需真机验证。
12. 30s ticker 改 `ValueNotifier` 后，长时挂前台（30 分钟以上）的帧率与内存是否改善（用 DevTools 对比）。
13. 应用中心搜索的拼音首字母匹配是否需要引入额外数据（现只有 label/alias），先确认数据源再排期。

---

**结论**：最值得先做的是 R1（下一节课摘要）+ R2（设置页 IA）+ R4（时间线）+ R6（应用中心搜索）+ R8（深色 token 收敛），均为令牌/组件级改动，不引入重型 UI 框架；R5/R7 涉及手势与平板形态，建议在真机确认后随平板适配一起做。
