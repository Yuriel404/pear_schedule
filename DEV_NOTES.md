# 开发说明（DEV NOTES）

> **面向开发 / 维护的记录，不面向用户。**
>
> App 内「关于 → 更新日志」与 GitHub Release 页展示的都是 [`RELEASE_NOTES.md`](RELEASE_NOTES.md)
> ——那里**只写用户可见的已发布特性**（新增 / 优化 / 修复 + 安装说明）。凡是"用户看不
> 见、只与工程实现有关"的内容（方案取舍与回退、目录与脚本调整、CI、构建细节等）一律
> 记到本文件，不要混进 RELEASE_NOTES。
>
> 对应关系：
>
> | 文件 | 受众 | 去向 |
> | --- | --- | --- |
> | `RELEASE_NOTES.md` | 用户 | App 内「更新日志」全文（按版本折叠）、GitHub Release 说明 |
> | `DEV_NOTES.md`（本文件） | 开发者 / 维护者 | 仅仓库内，不出现在 App 与发布页 |

---

# v1.2.2（开发中）

## 课表协作与换号隔离

- 协作数据按学号分档：`peer_schedule_snapshots`（导入的同学课表）、
  `share_room_session` / `share_room_cache`（房间身份与缓存）的键改为
  `<base>::<学号>`，未登录用 `guest`。换号后新账号看不到旧账号的房间与同学课表，
  也不会把新课表传进旧房间；换回原账号时数据仍在。旧版单份全局键在确定账号后
  一次性迁入该学号并删除全局键（`account_scoped_storage.dart`）。
- 课表页的叠加勾选 `visible_peer_ids` 仍是全局列表，但每次重读当前账号的同学
  快照都会把不在当前分档里的 id 裁掉，换号后旧勾选不会叠到新账号课表上。
- 模拟成绩 `score_simulations` 同样按学号分档；登录换号后重新 `restore()`，
  不再把 A 的模拟分数显示在 B 的成绩页上。
- 换号时在途的旧同步结果作废：课表 / 成绩 / 考试仓库新增请求代次，换号或清
  远程缓存时递增；旧请求返回后不再写入当前账号，也不会占着 `_isRefreshing`
  把新账号的刷新挡掉。
- 二维码登录的换号判断此前在登录成功后才读 `lastLoginStudentId`（已是新学号），
  现改为登录前记录，换号时才正确清远程缓存。
- 分享码导入自定义课程的去重指纹加入周次（`ShareSchedulePayload.importDedupKey`）：
  WakeUp 同一门课同一时段拆成前后半学期两段时，第二段不会再被误判为重复而丢掉。

## 云端账号（账号中心）暂时停用

- 本版本用 `lib/services/account_center_feature.dart` 的 `kAccountCenterEnabled` 开关关闭
  auth2 / verify 云端账号：默认 `false`，可用 `--dart-define=ENABLE_ACCOUNT_CENTER=true` 临时打开。
  门控范围：登录页账号中心入口、设置页「账号」分组与目录项、登录后自动建号、启动恢复与
  Web 回调处理、原生 OAuth 通道监听、回前台刷新用户中心声明、分享服务令牌提供者、
  生态应用守卫。控制器、OAuth、设密、学籍引导等实现代码全部保留，后续恢复只动开关。
- 停用期间分享写入（分享码 / 房间）拿不到用户中心令牌，服务端会返回登录提示；匿名读取不受影响。
- verify 会话：持久化 `campus-login` 返回的 `expiresAt`，过期或服务端 401 时用学校票据重新
  `campus-login`；`setPassword` 遇 401 续期后重试一次，不再需要退出重登。
- 账号中心入口改为 `https://auth2.njust.store/login/njust-group?from=%2Faccount`：
  Casdoor 的 `/login` 固定是 built-in 组织，`/account` 未登录会被带过去；组织登录页加 `from`
  可在登录后跳回 `/account`，无需改服务端或反代。
- Windows 桌面端原生回调通道与线上 Web 旧包两处缺口未处理，恢复云端账号前补齐。
- 详见 `docs/云端账号停用与登录态续期.md`。

## 日程与待办

- 模型只有一个 `AgendaEntry`，用 `kind` 区分日程与待办，不拆两个类：两类条目
  进入同一条时间轴，共用一套排序与序列化比维护两套更省事，也避免字段各写一遍
  之后口径漂移。
- 存档键 `agenda_entries_v1`，**不按学号分档**。日程是用户自己写的内容，未登录
  也要能用，换号时不应消失；它也不参与清除远程缓存与存储清理。
- 单日视图是新写的 `DayAgendaView`，不复用 `ScheduleGrid`。周课表的 3400 行里
  绑定的是 7 列布局、午休格子、重叠错位、底部遮挡那一整套；单列时间轴只需要
  「分钟换算成像素」和「重叠分列」两件事，独立实现约 600 行，改动面更小，也不
  会和正在并行修改的 `schedule_grid.dart` 冲突。
- 课程联动只做读取：`agenda_schedule_link.dart` 按开学日期与周次筛出当天课程，
  身份键复用 `courseKeyOf` 的口径（课程号优先，否则课名加教师），条目只存键与
  课名快照，课程被删除后条目仍可显示。
- 单日视图与周课表的手势分工：外层 `GestureDetector` 只监听横向拖动并切换日期，
  时间轴内部只做垂直滚动，两者不抢手势。
- 到点提醒本轮未做。`AppNotificationService` 现有能力只有即时通知，定时排程还
  需要时区初始化与排程结果确认，属于独立改动，见
  `docs/日程与待办设计.md` 第 8 节与第 10 节。

## 成绩学分页整理

- 补考 / 重修与综测口径从统计面板移进「统计与综测规则」弹窗（面板标题右侧问号），
  面板不再常驻说明文字；弹窗逐条列出勾选规则、综测口径与默认不勾选范围。
- 课程编号与教师名合并为一行，编号在教师名之后；`CourseCodeLink` 新增 `showIcon`
  开关，成绩页传 `false` 去掉书本图标，其它列表仍保留图标提示可看大纲。
- 学期卡片内的「成绩统计」默认展开（`_statsExpanded = true`），仍可手动收起。
- 成绩页的两个原生 `AlertDialog`（模拟成绩编辑、成绩单分享确认）迁移到
  `showAppDialog`；模拟成绩因为主按钮要随输入合法性启用 / 禁用，新增
  `showAppDialogBuilder` 复用同一套遮罩、动效与语义，弹窗本体由内部 State 构造。
## 「关于」改成整页，更新日志独立一页

- 原来是 `login_page.dart` 里的 `AlertDialog`：420 宽、58% 屏高的框里塞了赞助码、
  版本号、四个按钮、折叠的更新日志和感谢名单，更新日志展开后还自带第二层滚动。
  现在拆成 `views/about_page.dart`（概要 + 入口 + 声明）与
  `views/changelog_page.dart`（更新日志），均从账号页右上角进入，路由名 `/about`
  与 `/about/changelog`。
- 更新日志**默认全部折叠**，每条只露版本号、日期、改动项数与一句引言，点按展开
  这一条的完整正文；顶部「全部展开 / 全部收起」可一次看全。`ReleaseEntry.parseAll`
  （`models/release_entry.dart`）按一级标题切版本，兼容一行式日期与元信息表格两种
  旧写法，日期统一成 `YYYY-MM-DD`，命中的那条标出「当前版本」。
- 更新日志页通过 deferred import 进入，发布说明全文（约 40KB 的常量）从主 chunk
  移出；`collapsible_release_notes.dart` 随之删除。
- 「关于」不延迟加载：它是账号页右上角的常规入口，体量很小；它拉起的更新日志、
  诊断日志、网络诊断、反馈群仍是 deferred。
- 三个「发现新版本」入口（启动自动提示、右上角胶囊、关于页检查更新）统一走
  `widgets/update_prompt.dart` 的 `showAppUpdatePrompt`：抢同一把锁、展示后统一
  标记「已提示过」。关于页现在直接在上面叠更新弹窗，不再先关掉自己。
- 图标是 `assets/images/app_icon_about.png`（由 `assets/icon/app_icon.png` 缩到
  256px 生成，约 45KB）；**不要用 `assets/icon/appicon.DEPRECATED.png`**（已改名
  标注废弃，见 `assets/icon/README.md`）：那是旧版蓝色图标，桌面/移动端/Web 的
  启动器图标都是从 `app_icon.png` 生成的紫色版。也不要把 1.7MB 的源图列进 assets。
- 关于页与更新日志页的卡片、图标都**不投影**：只用底色/描边与圆角和背景区分，保持
  平面风格（不要给这两个页面加 `AppElevation.card` 一类阴影）。
- 感谢名单从关于首页移出为独立二级页 `views/credits_page.dart`（路由
  `/about/credits`）。六个分工小节**不合并**（开发者、测试、测试数据、图标设计、
  推广宣传、开发赞助各自独立），只调整展示顺序：技术支持 → 软件测试 →
  测试数据提供 → 软件图标 → 宣传推广 → 开发赞助。排序只作用于展示层，云端新增
  的未知小节保持原顺序排在最后。页面先用内置或缓存名单秒开，再拉云端刷新。
- 「支持开发」赞助码也单独成页 `views/sponsor_page.dart`（路由 `/about/sponsor`），
  与感谢名单分开；关于首页只留一行入口。首页入口按语义分三组：应用信息（更新 /
  日志 / 许可 / 可信资源）、参与和支持（反馈群 / 官网 / 感谢名单 / 支持开发）、
  诊断工具（诊断日志 / 网络诊断）。
- HarmonyOS 子工程（`harmonyos_app/`）仍是旧的关于弹窗，未同步迁移。

## 计算器 WebView：可信提示与浏览器工具栏

- 计算器地址切到梨课程自建镜像 `https://calc-cnx.njust.store/app/`，加载时仍拼
  `?embed=1`；网页本体在 `fx991cnx-web`，不在本仓库。
- `views/calculator_page.dart` 改用统一外壳 `widgets/webview_browser_shell.dart`：
  标题下小字显示当前 `Uri.host`，顶部提供重新加载、在浏览器打开、分享、全屏。
  全屏隐藏标题栏并用 `immersiveSticky` 隐藏系统栏，右上角浮出退出全屏；返回键
  优先退出全屏，其次回退网页历史，最后退出页面。
- 可信判断在 `services/trusted_web_host.dart`：`njust.store` 及子域、
  `njust.edu.cn` 及子域、`202.119.0.0/16`。其它主机在内容上方显示「内容来自
  host，不是……可信网站」常驻警告条幅；全屏下也保留。
- WebView 内的 http(s) 链接不再强制跳系统浏览器，留在页内并走可信提示；
  非 http(s) scheme 直接拦截。
- 流畅性处理：进度用 `ValueNotifier` 只驱动顶部细进度条，不整页重建；WebView
  固定在同一个 key 与位置，警告、加载失败遮罩、全屏切换都不重建底层 WebView；
  失败重试复用当前地址，不再强制回到计算器首页。

## 桌面端合并与移动端影响

- `refactor/desktop-experience` 已合并进 `main`：包含桌面三栏工作台、侧边栏固定
  应用、课表宽屏工具条、计算器 WebView 工具化，以及关于页 / 感谢名单 / 可信资源
  等共享改动。
- 桌面 / 大屏布局按 `WindowWidth`（600 / 840 / 1200）响应式触发，不按平台判断：
  普通手机竖屏（< 600）保持原底部胶囊导航和「应用 / 课表 / 个人」三标签；600 以上
  进入侧栏 + 四模块外壳，840 以上换课表顶部工具条，1200 以上才出现三栏右侧面板。
  手机横屏、平板横屏也会命中宽屏形态，这是大屏适配的预期边界。
- 桌面窗口、迷你悬浮条等桌面专属能力由 `RuntimeSupport.isDesktop` 限制在
  Windows / macOS / Linux；触屏手机不显示桌面命令入口。
- 计算器 WebView 改造是各端共享功能（Android / iOS）：`calc-cnx.njust.store`、
  顶部 host 小字、不可信主机警告条幅、浏览器打开 / 分享 / 全屏工具栏。
- 完整说明与维护约定见 `docs/桌面端合并与移动端影响说明.md`。

## Android 冷启动：系统图标 + 原生阶段二

- 冷启动顺序：Android 12+ 系统启动画面（`launch_logo`，与桌面图标同一书本形象）
  → `MainActivity` 上叠加原生覆盖层（`LaunchSplashOverlay`：`splash_stage2_logo` +
  标题 / 副标题）→ Flutter 首帧回调后淡出。不新增 Activity、不缓存引擎，现有 OAuth
  深链、备份打开、通知 / 小组件路由与返回栈保持原流程；仅在 `savedInstanceState == null`
  时显示，进程恢复 / Activity 重建跳过。
- 原生 `super.onCreate` 创建并启动 `FlutterEngine`，覆盖层显示期间 Dart / 框架初始化
  与首帧构建继续在下方进行；用 `FlutterView.addOnFirstFrameRenderedListener` 等待
  首帧，从覆盖层首绘起至少停留 `800ms` 再 `240ms` 淡出，`6000ms` 超时兜底，
  `onDestroy` 释放监听与覆盖层。
- 显示开关在 `android/app/src/main/assets/splash_config.json`：`enabled` / `showImage` /
  `showText`，默认全开；缺失、读取失败或 JSON 非法回退全开；`enabled=false` 或图文
  两个开关都关时跳过阶段二。文件打包进 APK，每次冷启动读取一次，修改后需重新构建；
  系统启动画面不受该开关控制。
- 自定义资源：`res/layout/splash_stage2.xml`、`res/drawable-xxhdpi/splash_stage2_logo.png`、
  `values/strings.xml` 的 `splash_stage2_title` / `splash_stage2_subtitle`、
  `values/colors.xml` 与 `values-night/colors.xml` 的 `splash_stage2_*`；时长常量在
  `LaunchSplashOverlay.kt`。调试日志标签 `LaunchSplash`（`stage2 config`、`overlay drawn`、
  `flutter first frame displayed`、`fade out` 等）。
- 完整说明、配置表、验证步骤与后续扩展点见 `docs/冷启动画面与阶段二配置.md`。

# v1.1.9（开发中）

## 课表纵向布局：午休 / 晚休格子

- 12:15–14:00 与 18:15–19:00 这两段长空档不再靠「有考试就把 12:15 下方撑开
  一段没有任何标注的空白」来表达，而是画成带标题的独立格子：时间栏写「午休」
  「晚休」，整行铺一层极淡的底，横线补一道 12:15 的上边界。
- 格子高度 = 半格数 × 0.8 节 + 上下各 0.07 节呼吸空间；没有安排时按设置决定
  留细条还是压成 0 高度。细条高度默认 0.5 节（半个小格），可在设置里按 0.05
  节步进调到 0.25–1.0 节——它只决定"空着时多高"，有安排时仍按内容长高，且
  不会比细条更矮。半格数规则：有 13:00 之后的安排就是 2 行（它必须落在下半
  格），只有上午那半有安排时 1 行（卡片用满整格）。
- 落在格子里的安排（目前只有带 `clockStartMinute` / `clockEndMinute` 的考试）
  不再按时间轴等比定位，而是三段吸附：13:00 前开始贴上半格，13:00 后开始贴
  下半格，跨 13:00 占满整格。13:00 取「空档中点最近的整点」；晚休中点离整点
  太近，退回几何中点。
- 卡片底边：结束时刻还在格子里时占满分到的半格；结束时刻在格子之外
  （13:30–15:30 的考试）照真实时间轴画到底——起始位置收进午休，时长不撒谎。
- 格子里的卡片不参与重叠错位，否则会偏离上半 / 下半格。
- 时间栏按「上沿时间 / 标题 / 下沿时间」排布：上沿就是上一节的末尾（12:15）、
  下沿就是下一节的开始（14:00）。这两个时间由「显示小节末尾 / 开始时间」两个
  开关分别控制，并且**相邻节次里对应的那一条标注不再重复画**——同一个时刻只
  出现一次，只是归属从节次换成了格子。格子高度不足 0.38 节（比如把常驻高度
  调到 0.25）时退回只写标题，时间标注留在节次上，避免三行字挤成一团。
- 底色默认铺一层 5.5%（深色 7%）的次要文字色，比课程卡弱得多；设置
  `schedule_break_band_tint` 关掉后与课表同色，只留标题与上下分隔线。
- 新增设置 `schedule_break_band_display`（`always` / `whenOccupied`，默认
  `always`）、`schedule_break_band_height`（细条高度，默认 0.5 节）与
  `schedule_break_band_tint`（是否铺差异底色，默认开）；
  尺寸与取值范围集中在 `lib/models/schedule_break_band.dart` 的
  `ScheduleBreakBandMetrics`。`gapUnitsBetweenSections` 拆成
  `breakBandsBetweenSections` + `breakBandUnits` + `buildBreakBandLayouts`，
  几何与渲染共用同一口径。

## 课表页顶部控件（周次下拉 / 更多）

- 两个触发器统一成 32 高、图标 18/20 的盒子：周次下拉收掉横向内边距并开
  `isDense`，「更多」用 `IconButton.styleFrom(fixedSize: 32×32)` 压掉 M3 默认
  的 48×48 方形点击区（48 里塞 18 的图标，看起来既远又重）。
- 两个**菜单面板**统一到应用内的菜单口径：底色 `AppColors.card`、正文
  `textPrimary`、圆角 16、行高 48、行首 18px 图标位。周次下拉原先用
  `heroSurface` 紫底 + `heroOnSurface` 白字，是全局唯一的紫色菜单；改成
  `selectedItemBuilder` 让「收起时的触发器」保持 Hero 白字，面板里的条目
  走深色正文，并在当前周行首打勾。滚动与否只取决于条目数（25 周 vs 3 项），
  不是样式差异。

## 底部导航栏：样式与内容穿透

- 两个设置拆开：`nav_bar_style`（`floating` 悬浮胶囊 / `docked` 贴底一条，默认
  悬浮）与 `content_under_nav_bar`（内容是否从底栏下方穿过，默认允许）。
- 判据只有一处：`navBarOverlaysContent(context)` = 悬浮 且 允许穿透。为真时
  `extendBody: true`、页面自己用 `floatingNavBarInset()` 留底部空间；为假时
  `extendBody: false`，底部空间由 `bottomNavigationBar` 插槽自己让出，上面两个
  高度函数同时返回 0，页面不会重复垫高。课表的 `bottomObstruction` 也按 0 算
  （`navCover <= 0` 分支），否则会留下一小截无用滚动区。
- 贴底形态复用同一套 `_NavItem`：整宽、无圆角无投影、顶部一根细线；底色铺在
  SafeArea **之外**，系统手势条那一段同色，避免露出一条 Scaffold 底。
- RootPage 通过 `ListenableBuilder` 的 settings 监听重建（app.dart 已在根部合并
  监听 settings），改完设置即时生效，不需要重启。

## 课程配色

- `courseColorPalette` 继续作为课程存档格式和槽位编号来源，顺序不能改。渲染时
  再由 `CourseColorSet` 把槽位映射到当前配色集，因此切换集合不需要重写课表。
- 内置配色扩展为 7 套，自建集合以 `user:<时间戳>` 为 id，存入
  `course_color_sets`。删除当前集合时回落到默认集合，不允许自建集合占用内置 id。
- 单课颜色覆盖支持 `course` / `week` / `instance` 三级作用域，键分别为
  `c|identity`、`w|week|identity`、`i|week|day|section|identity`，解析优先级为
  instance > week > course。旧版裸身份键在读取时自动迁移为 course 作用域。
- 深色模式不再维护 40 项手写色表，而是由 `darkCourseSurface` 按目标相对亮度
  反解颜色。测试覆盖任意色值的亮度与正文对比度，新增自建色也不会退化成一团灰。

## 课表协作叠加

- 主课表只保存需要叠加的同学 id，课程快照仍由 `PeerScheduleService` 管理，避免
  同一份数据出现两个来源。
- 同学课程画在本人课程之前，重叠区域以本人课程为准；叠加卡片使用
  `IgnorePointer`，不拦截主课表的点击、长按和拖动。
- 课表页通过全局 `appRouteObserver` 监听从协作页返回的事件并重读同学快照。
  协作入口仍明确标注实验性，用户勾选「不再提示」后才停止每次提醒。

## 通知与后台行为

- 课程实时通知和下课提醒保持**默认关闭**。实时活动再常驻、下课提醒再有用，
  也必须由用户先进入「设置 → 桌面组件与实时通知」明确开启；不把安装课表应用
  本身视为推送授权。
- Android 使用 Live Update 展示课程状态，iOS 灵动岛 / Live Activity 继续保留。
  本轮只整理默认值与设置入口，不改变用户已保存的通知选择。

## 远端内容与发布材料

- `release/notice.json` 的仓库源文件仍在。2026-11-16 检查 CDN 时，
  `notice.json` 与 `semester_dates.json` 均返回 404，校历图片正常。该问题属于
  发布资源未上传或 CDN 路径缺失，不是代码删除了文件。
- 新增 `release/semester_dates.json`，只写入可确认的 2026-2027 学年第 1 学期。
  原示例中的第 2 学期日期是占位值，已移除；未确认学期继续由教务处教学周历兜底。
- `release.yml` 的产物与 GitHub Release 资产加入公告、校历 JSON，便于随后同步
  到 CDN。App 运行时仍只读 CDN，仓库文件不会直接改变线上内容。

## 百度网盘上传性能

- 导出备份的 JSON 编码、PBKDF2 密钥派生与 AES-GCM 加密统一通过 `compute`
  放到后台 isolate，避免备份较大时阻塞 Flutter 主线程。
- 百度整包 MD5、分片 MD5 与 slice MD5 同样在后台 isolate 计算。上传分片改用
  `MultipartRequest` 流式发送，不再在主 isolate 同步拼接 4 MB 的 multipart
  内存体。
- 百度渠道把背景图作为独立文件上传，因此主加密备份排除
  `schedule_background_base64`，但继续保留变换、透明度和其它背景设置。GitHub
  与 WebDAV 仍使用包含背景图字节的完整备份。
- `BaiduUploadProgress` 提供目录准备、创建任务、分片上传和完成阶段；备份卡片
  只显示确定性进度与阶段文字，避免用户把正常网络等待误判为界面卡死。

## WebDAV 备份

- 客户端直接连接用户填写的 WebDAV 目录，不使用梨课程网关。协议只依赖标准
  `PROPFIND`、`PUT`、`GET` 和 `DELETE`，目录地址统一补齐末尾斜杠。
- WebDAV 账号密码保存在本机 SharedPreferences。密码写入前使用现有
  `obfuscateCredential` 做本地混淆，读取时兼容历史明文；界面仍明确提示建议使用
  网盘应用密码，而不是账号登录密码。
- `WebDavBackupService` 可注入 `http.Client`。目录解析只保留
  `.likecheng` 文件，跳过目录和其它文件，按修改时间倒序；RFC1123、RFC850、
  asctime 与 ISO 8601 时间格式都有测试。
- 上传前立即锁定按钮，避免用户以为没有响应而重复点击。上传和恢复共用云端恢复
  面板；WebDAV 没有独立背景图文件，因此恢复时会询问是否恢复主备份内的背景图。
- `tool/webdav_test_server.py` 提供零依赖本地联调服务器，`tool/_webdav_root/`
  仅是本地产物并已忽略。

## 官方课程大纲 WebVPN

- 根因一：`webvpn.njust.edu.cn/login` 会跳转到 `http://ids.njust.edu.cn`。
  通用 CookieJar 按规范不会把 HTTPS 的 CAS Cookie 发到 HTTP，因此看似拿到了
  WebVPN 票据，门户实际仍是 `userType=out`。WebVPN 登录改为手动跟随跳转，
  只允许 WebVPN 与 IDS 域名，并把 IDS 跳转升级为 HTTPS。
- 根因二：WebVPN 代理后的本科教务仍使用独立 Cookie 作用域，不能直接复用
  直连 CAS 的浏览器 Cookie。现在先向直连 CAS 申请本科教务 service ticket，
  再把带 ticket 的教务地址转换成 WebVPN URL 交给门户消费，避免依赖代理版
  CAS 的自动 SSO。
- 代理版 CAS 表单登录保留为兜底。密码按页面 salt 加密，诊断日志只记录
  “请求体已脱敏”，不写账号密码表单。

## 发布说明与界面约定

- 发布说明标题与正文不再使用中点作为视觉分隔符，改用空格、斜杠或自然语言。
- 课程配色入口保持在「设置 → 课表显示 → 课程卡片」，不再放到主题页；提示条样式
  预览仍留在主题页，因为它与主题视觉直接相关。
- 师生服务平台的咨询区 / 部门名称有两套呈现方式：提问页使用可折行下拉字段，
  选中项最多两行、菜单最多四行；咨询浏览列表和详情页共用 `ConsultMetaHeader`，
  部门徽标最多两行，状态与时间使用剩余空间收缩。只改下拉框不能解决浏览页问题。

# v1.1.8

## 工程与目录

- **DNS 韧性改造整体放弃并回退（非用户可见变化）**：本版开发期间曾尝试多 IP 竞速 /
  熔断 / DoH 可选优先 / IPv6 开关（含设置页「网络」分组），实测暴露 Dart 平台硬限制
  ——一旦设置 `HttpClient.connectionFactory`，`HttpClient` 便不再做 TLS 升级（曾导致
  登录报「400 plain HTTP sent to HTTPS port」），且 `ConnectionTask` 为 final class，
  https 永远无法自选 IP。评估自建 HTTP 层与 CONNECT 隧道代理两条替代路后决定**整体
  移除、回退原生 `HttpClient`**：`network_dns*.dart` / `network_socket_factory_io.dart`
  / 设置项与「网络」分组均已删除，结论记录在 `docs/DNS韧性改造待办.md`。**最终网络
  层与 v1.1.7 一致**，对用户没有网络行为变化，因此不写进 RELEASE_NOTES。
- 附属项目归入 `subprojects/`，发布输入入库 `release/`；任务稿归位 `docs/`。
- **新增 `lib/background/`（Android 后台同步）**：用 WorkManager 在 App 没打开时周期性
  检查新的考试与成绩（**默认关闭**，需用户在「设置 → 隐私」里打开）。设计、调度参数、
  失败分类、去重与生命周期的全部细节与踩坑记录在
  [`docs/后台同步.md`](docs/后台同步.md)；本文件只记与隐私约定相关的部分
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

- **云端备份恢复界面统一**：GitHub Releases 与百度网盘此前各自维护版本选择器、
  恢复策略面板和时间、大小格式化函数，长文件名与窄屏滚动的修复也容易只落到一侧。
  现统一使用 `lib/widgets/cloud_backup_restore_sheet.dart`，两个渠道只保留授权、列表
  获取与下载逻辑；独立背景图缩略图和可选恢复仍由百度网盘渠道传入。共享组件的版本
  选择、恢复策略、背景图选项与格式化行为由
  `test/widgets/cloud_backup_restore_sheet_test.dart` 覆盖。
- **新增 MD3 通用弹窗**：`lib/widgets/app_dialog.dart`（`AppDialog` / `showAppDialog`），
  实现 MD3 的圆角（28dp）、层级（6dp，同时给 `surfaceTint`）、响应式宽度
  （`min(560, 屏宽-48)`、不小于 280）、窄屏按钮堆叠规则、emphasized 动效曲线与
  `scopesRoute` 无障碍；测试见 `test/widgets/app_dialog_test.dart`（8 项行为契约）。
- **存量弹窗尚未迁移**：确认框、更新、公告、考试/成绩提醒、开学日期规则与同步、构建信息、
  协议与隐私政策，以及登录页与自定义课程页里的内联弹窗，目前仍是各自的 `AlertDialog`。
  统一迁移的方案、批次与坑（**尤其是 `AppColors` 与 `ColorScheme` 两套色板必须先决策，
  标题字号 17sp 与 `headlineSmall` 也不一致**）记录在
  [`docs/弹窗迁移待办.md`](docs/弹窗迁移待办.md)，状态为**未开始**。
- 底部抽屉（`showModalBottomSheet`）不在迁移范围：形态不同，不改成弹窗。

## 数据收集与隐私（约定）

- **默认关闭、必须显式授权**：存档键 `data_collection_enabled`（默认 false）决定 Clarity
  （以及网页端百度统计 / Clarity 脚本）是否工作。Firebase 已于 2026-10 彻底移除，不再参与
  这个开关。授权的入口只有两个：启动时的政策弹窗、设置 → 隐私 →「数据收集与隐私政策」
  二级页里的开关。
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
  `telemetry_gate_io.dart`（Android / iOS 真实实现）。原生端只剩 Clarity；未授权时
  **Clarity 连初始化都不发生**（不创建 `ClarityWidget`），授权后动态插入，撤销时
  `Clarity.pause()`。
- **Firebase 已彻底移除（2026-10，勿恢复“保留依赖备用”的旧做法）**：`pubspec.yaml` 的
  firebase_* 依赖、Android 的 google-services / crashlytics Gradle 插件、
  `android/app/google-services.json`、`lib/firebase_options.dart`，以及清单里的采集
  meta-data 与 `FirebaseInitProvider` 配置全部删除。原因是国内直连 Firebase 关键域名
  超时，既没有上报也只剩启动等待。此前关于 InitProvider / meta-data 的踩坑记录只对旧版本
  有效，不再适用于当前代码；要恢复 Firebase 必须重新接入并重新评估隐私政策。
- **文案约定**：不要用「隐私政策变更」（那描述的是政策文本的更新事件）或「信息收集」
  （术语化、偏负面）。弹窗复选框用「参加用户体验改进计划」，设置页开关用「允许数据收集」，
  按钮用「同意并继续 / 不同意并退出」（而不是「同意 / 拒绝」——后者会让人误以为拒绝就
  不能用应用）。

## 后台检查与隐私（约定）

- **与「数据收集」是两件事，不要混为一谈**：后台检查查的是用户**自己的**考试与成绩，
  数据只进本机、不上传；数据收集是匿名使用统计（原生端 Clarity 会话回放，Web 端另有
  百度统计与 Clarity 脚本）。两组开关相互独立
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
