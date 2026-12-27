import 'repository.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../data/course_color_sets.dart';
import '../models/course_color_override.dart';
import '../models/course_week_change.dart';
import '../models/background_image_transform.dart';
import '../models/schedule_row_height_mode.dart';
import '../models/schedule_break_band.dart';
import '../models/nav_bar_style.dart';
import '../models/dorm_energy_memo.dart';
import '../models/dorm_energy_slots.dart';
import '../models/app_center_layout.dart';
import '../services/preferences_service.dart';
import '../services/credential_obfuscation.dart';
import '../services/image_picker_service.dart';
import '../services/demo_session.dart';
import '../services/background_video_store.dart';
import '../services/webvpn_channel.dart';

/// 课表「自动更新间隔」策略。
///
/// 教务课表通常在开学前 1~2 周频繁变动，退补选结束后基本稳定。因此默认
/// [never]：本地已有本学期课表时不主动联网打扰教务处，把更新主动权交给用户的
/// 手动刷新；确有需要时，用户可以改为按固定间隔自动更新，或每次启动都更新。
enum ScheduleSyncInterval {
  never('never', '不自动更新', null),
  daily('daily', '每 1 天', Duration(days: 1)),
  every3Days('every3Days', '每 3 天', Duration(days: 3)),
  every7Days('every7Days', '每 7 天', Duration(days: 7));

  const ScheduleSyncInterval(this.storageValue, this.label, this.interval);

  /// 持久化用的稳定字符串值（不随文案变化）。
  final String storageValue;

  /// 设置页展示文案。
  final String label;

  /// 自动更新所需的最小间隔；null 表示从不自动更新。
  final Duration? interval;

  /// 把存档里的字符串还原为枚举；未知值一律回退到 [never]。
  static ScheduleSyncInterval fromStorage(String? raw) {
    for (final value in values) {
      if (value.storageValue == raw) return value;
    }
    return never;
  }
}

/// 桌面小组件倒计时的呈现方式。
///
/// 小组件只能靠系统边界刷新（课程起止、课前窗口起点、次日 00:05），写死
/// "15 分钟后"这类分钟数会在两次刷新之间持续失真。因此默认 [off]，只由状态
/// 标签表达「即将上课」；需要精确秒数时改用 [clock]，交给桌面进程的
/// `Chronometer` 自己走秒，不依赖后台唤醒。
enum WidgetCountdownStyle {
  off('off', '不显示时间'),
  clock('clock', '秒级倒计时'),
  custom('custom', '自定义格式');

  const WidgetCountdownStyle(this.storageValue, this.label);

  /// 持久化用的稳定字符串值（不随文案变化）。
  final String storageValue;

  /// 设置页展示文案。
  final String label;

  /// 自定义格式的占位示例，`%s` 会被替换成 `MM:SS`。
  static const String defaultCustomFormat = '距上课 %s';

  /// 把存档里的字符串还原为枚举；未知值一律回退到 [off]。
  static WidgetCountdownStyle fromStorage(String? raw) {
    for (final value in values) {
      if (value.storageValue == raw) return value;
    }
    return off;
  }
}

abstract class SettingsRepository extends Repository {
  /// 宿舍电费摘要的存储键（旧版单条摘要，仅作迁移读取）。
  static const String dormEnergyMemoStorageKey = 'dorm_energy_memo';

  /// 宿舍电费摘要列表的存储键：JSON 数组，按添加顺序排列。
  ///
  /// 每项形如 `{"campus":"nanjing","room":"27舍1307-C","balance":447.12,"key":"..."}`。
  /// 后台 isolate 不经过仓库实例，直接按这个键读写。
  static const String dormEnergyMemosStorageKey = 'dorm_energy_memos';

  /// 个人页电费格显示哪几间的存储键：JSON 数组，存 [DormEnergyMemo.storageIdentity]，
  /// 最多 [maxDormEnergyPersonalPicks] 项。空表示没指定（跟随列表前两间？不，
  /// 空表示没有选择，个人页显示「未设置」）。
  static const String dormEnergyPersonalPicksStorageKey =
      'dorm_energy_personal_picks';

  /// 个人页电费格最多显示几间宿舍。
  static const int maxDormEnergyPersonalPicks = 2;

  /// 宿舍电费存储键按学号分档：未归属时返回原键，归属后追加 `_<学号>`。
  static String dormEnergyAccountKey(String base, String studentId) {
    final sid = studentId.trim();
    return sid.isEmpty ? base : '${base}_$sid';
  }

  /// 当前宿舍电费绑定归属的学号存储键；不存在表示尚未归属，仍读写全局旧键。
  static const String dormEnergyAccountIdStorageKey = 'dorm_energy_account_id';

  /// 电费页每个校区「宿舍一 / 宿舍二」两个槽位的存储键。
  static const String dormEnergySlotsStorageKey = 'dorm_energy_slots';

  /// 江阴宿舍号的存储键；同上。
  static const String jiangyinDormRoomStorageKey = 'jiangyin_dorm_room';

  /// 南京校区是否成功查询过至少一次宿舍电费（含已绑定）。
  ///
  /// 南京的房间绑在一卡通服务端，本地没有房间号；成功查询一次后记下这个键，
  /// 下次点击「宿舍电费」就能直达南京页。解绑时清除。
  static const String nanjingDormKnownStorageKey = 'nanjing_dorm_known';

  /// 当前《使用协议与隐私政策》版本。
  ///
  /// 政策有**实质**变化时把这个数字 +1：所有用户（包括已同意旧版的老用户）
  /// 下次启动时会再看到一次政策弹窗，重新做出选择；仅措辞微调不必动它。
  /// 这与「每次启动都弹」是两回事——后者是骚扰，前者是必要的重新告知。
  static const int currentPolicyVersion = 3;

  DateTime? get semesterStartDate;
  double get scheduleBackgroundOpacity;
  Uint8List? get scheduleBackgroundBytes;
  String? get scheduleBackgroundVideoPath;
  BackgroundImageTransform get scheduleBackgroundTransform;
  bool get hasAcceptedUserAgreement;

  /// 主题模式：`light` 浅色 / `dark` 暗色 / `system` 跟随系统。
  ///
  /// 「跟随系统」由 MaterialApp 的 themeMode 原生支持，系统切换深浅色时
  /// 全局即时生效；当前生效的是哪一侧由界面层结合 Theme 亮度判断。
  String get themeMode;
  Future<void> setThemeMode(String value);

  /// 不透明 ARGB 主题种子色；null 使用应用默认色。
  int? get themeSeedColor;
  Future<void> setThemeSeedColor(int? value);

  /// 提示条是否使用悬浮的 **Toast** 形态（对应 `SnackBarBehavior.floating`）。
  ///
  /// false 为贴底的 **SnackBar** 形态（`SnackBarBehavior.fixed`）：撑满宽度、
  /// 贴在底部边缘。两种形态都在主题里全局生效，切换入口在设置 → 主题 → 提示条样式。
  ///
  /// 注：字段名沿用 `floatingSnackBar`（偏好键 `snackbar_floating`），与界面上的
  /// 「Toast / SnackBar」是同一件事的两种叫法；改名只动展示文案，不动存储，避免
  /// 影响已保存的用户偏好。
  bool get floatingSnackBar;
  Future<void> setFloatingSnackBar(bool value);

  /// 「课表与开学日期已就绪」提示是否显示。
  ///
  /// 默认 true：登录后的启动补同步完成时，用提示条告诉用户当前学期的
  /// 课表与开学日期已就绪（内容见 `syncSemesterStartDate` 的自动路径）。
  /// 提示条右侧提供「不再提醒」，点过之后写为 false 不再展示；重新开启的
  /// 入口在 设置 → 通用设置 →「同步完成提示」。
  ///
  /// 只管这一条提示的展示：同步本身、开学日期的读取与写入都不受影响。
  bool get showSyncReadyNotice;
  Future<void> setShowSyncReadyNotice(bool value);

  /// 「各来源都没有这个学期的开学日期」提示是否显示。
  ///
  /// 默认 true：某学期各来源都查不到日期时，登录后用提示条告诉用户可以去
  /// 设置里手动选（内容见 `syncSemesterStartDate` 的 missing 分支）。提示条
  /// 右侧提供「不再提示」，点过之后写为 false 不再展示；重新开启的入口在
  /// 设置 → 通用设置 →「开学日期缺失提示」。
  ///
  /// 只管这一条提示：学期同步本身、手动设置开学日期都不受影响。
  bool get showSemesterDateMissingNotice;
  Future<void> setShowSemesterDateMissingNotice(bool value);

  /// 桌面端「快捷操作」引导卡是否已被用户收起（默认 false）。
  ///
  /// 只影响应用中心顶部的非阻塞提示，不弹窗、不锁任何操作；收起后不再出现。
  bool get desktopGuideDismissed;
  Future<void> setDesktopGuideDismissed(bool value);

  /// 应用中心顶部的「新增考试 / 新增成绩」轮播是否已被用户关闭（默认 false）。
  ///
  /// 关闭后不再显示轮播条；新学号或重新开启后恢复。
  bool get examScoreCarouselDismissed;
  Future<void> setExamScoreCarouselDismissed(bool value);

  /// 桌面左侧导航是否折叠为仅图标（默认 false，展开带文字）。
  bool get desktopNavCollapsed;
  Future<void> setDesktopNavCollapsed(bool value);

  /// 是否在 Android 状态栏 / 锁屏显示课程实时通知。
  ///
  /// 默认关闭：常驻通知很显眼，必须由用户明确开启。
  bool get courseNotificationEnabled;
  Future<void> setCourseNotificationEnabled(bool value);

  /// 课前提醒提前量，单位分钟，限制在 10–60，默认 25。
  int get courseReminderLeadMinutes;
  Future<void> setCourseReminderLeadMinutes(int value);

  /// 是否无条件开启下课前提醒；关闭时仍会在下一节间隔不超过 15 分钟时提醒。
  bool get courseNearEndNotificationEnabled;
  Future<void> setCourseNearEndNotificationEnabled(bool value);

  /// 「周次变化提醒」总开关。
  ///
  /// 关闭时**不做任何计算**：不读课表、不套用本地调整、不显示卡片、不发通知，
  /// 并撤下已经发出去的周次变化通知。已记录的播报指纹保留，重开时不会把
  /// 旧变化再推一遍。
  bool get weekChangeReminderEnabled;
  Future<void> setWeekChangeReminderEnabled(bool value);

  /// 对比基准：本周（目标周 - 1）或上一周（目标周 - 2）。
  CourseWeekBaseline get weekChangeBaseline;
  Future<void> setWeekChangeBaseline(CourseWeekBaseline value);

  /// 是否允许周次变化提醒进系统通知栏；关闭后只在 App 内展示。
  bool get weekChangeSystemNotification;
  Future<void> setWeekChangeSystemNotification(bool value);

  /// 桌面小组件倒计时样式，默认 [WidgetCountdownStyle.off]。
  WidgetCountdownStyle get widgetCountdownStyle;
  Future<void> setWidgetCountdownStyle(WidgetCountdownStyle value);

  /// [WidgetCountdownStyle.custom] 使用的格式串，必须包含 `%s`。
  String get widgetCountdownFormat;
  Future<void> setWidgetCountdownFormat(String value);

  /// 图书馆研讨室系统的密码（独立于 CAS，初始为空）。
  ///
  /// 与教务密码分开存：两者可能不同，且失效周期不一致。
  String? get studyRoomPassword;
  Future<void> setStudyRoomPassword(String? value);

  /// 是否该弹「设备时间异常」提示条：**同一天最多一次**（[now] 传校准后的时间，
  /// 设备时钟本身可能就是错的，不能拿它算"今天是哪天"）。
  ///
  /// 它只约束提示条。设置页那条警告卡是状态展示，不受这里影响——偏差还在就一直在，
  /// 改对了自动消失。
  bool shouldPromptClockSkew(DateTime now);

  /// 记下"今天已经弹过时间异常提示条"。
  Future<void> markClockSkewPrompted(DateTime now);

  /// 是否已经引导过「列表 / 课表」切换按钮（蹭课查询结果区）。
  ///
  /// 只引导一次：第一次进入结果时高亮那个按钮并让它自己变化一次，之后不再打扰。
  bool get courseQueryViewHintShown;
  Future<void> setCourseQueryViewHintShown(bool value);

  bool get hasScheduleBackground;
  bool get hasSemesterStartDate;

  /// 课表时间轴是否显示每个小节的开始时间。
  bool get showSectionStartTime;

  /// 课表时间轴是否显示每个小节的结束时间。
  bool get showSectionEndTime;

  /// 课表卡片底部是否显示节次行（如「1-2节」）。
  ///
  /// 关掉后卡片不再为这一行预留高度，多出来的空间全部让给课程名与教室，
  /// 适合「只关心上什么课、不关心第几节」的用法。
  bool get showCardSectionRange;

  /// 课表网格的竖向分隔线是否显示。
  bool get showGridVerticalLines;
  Future<void> setShowGridVerticalLines(bool value);

  /// 课表网格的横向分隔线是否显示。
  bool get showGridHorizontalLines;
  Future<void> setShowGridHorizontalLines(bool value);

  /// 「午休 / 晚休」格子的显示方式：常驻细条，或只在有安排时出现。
  ScheduleBreakBandDisplay get scheduleBreakBandDisplay;
  Future<void> setScheduleBreakBandDisplay(ScheduleBreakBandDisplay value);

  /// 常驻细条的高度（节高）：默认半个小格。
  double get scheduleBreakBandHeight;
  Future<void> setScheduleBreakBandHeight(double value);

  /// 午休 / 晚休格子是否铺一层与课表不同的底色。
  bool get scheduleBreakBandTint;
  Future<void> setScheduleBreakBandTint(bool value);

  /// 应用中心入口的呈现方式（卡片 / 图标 / 列表）。
  AppCenterLayout get appCenterLayout;
  Future<void> setAppCenterLayout(AppCenterLayout value);

  /// 应用中心的「常用」入口 id 列表，按加入顺序排列（最后加入的排在后面）。
  List<String> get appCenterFavorites;
  Future<void> setAppCenterFavorites(List<String> value);

  /// 「常用」最多能放几个。超过之后置顶区会占掉大半屏，反而更难找。
  static const int maxAppCenterFavorites = 8;

  /// 桌面左侧栏固定的应用 id 列表，按加入顺序排列。
  ///
  /// 与「常用」分开：常用决定应用中心内哪些入口排在最前，侧栏应用只决定
  /// 桌面左侧栏里显示哪些快捷入口。两处可以各有取舍。
  List<String> get desktopSidebarAppIds;
  Future<void> setDesktopSidebarAppIds(List<String> value);

  /// 侧栏最多能固定几个应用：左侧栏高度有限，再多就必须滚动。
  static const int maxDesktopSidebarApps = 6;

  /// 底部导航条的样式：悬浮胶囊，或贴在屏幕底部的一条。
  NavBarStyle get navBarStyle;
  Future<void> setNavBarStyle(NavBarStyle value);

  /// 内容是否允许延伸到悬浮导航条下方（关掉后内容最低只到导航条上沿）。
  bool get contentUnderNavBar;
  Future<void> setContentUnderNavBar(bool value);

  /// 课表是否允许继续向上多滚动半屏，让末尾几节能滑到屏幕中部。
  bool get scheduleExtraScroll;
  Future<void> setScheduleExtraScroll(bool value);

  /// 课表右下角待办悬浮按钮是否显示；隐藏后可从「更多」菜单重新显示。
  bool get scheduleAgendaButtonVisible;
  Future<void> setScheduleAgendaButtonVisible(bool value);

  /// 待办悬浮按钮距离右 / 底边的位置（逻辑像素）；空值表示使用默认位置。
  double? get scheduleAgendaButtonRight;
  double? get scheduleAgendaButtonBottom;
  Future<void> setScheduleAgendaButtonPosition(double right, double bottom);

  /// 课表行高的取值方式：均分（一屏显示，默认）、自适应或自定义比例。
  ScheduleRowHeightMode get scheduleRowHeightMode;
  Future<void> setScheduleRowHeightMode(ScheduleRowHeightMode value);

  /// 自定义比例模式下的拉伸倍率；1.0 就是不拉长（按屏幕高度均分）。
  double get scheduleRowHeightScale;
  Future<void> setScheduleRowHeightScale(double value);

  /// 时间重叠的课程是否自动错位显示，避免互相完全遮挡。
  bool get overlapOffsetEnabled;

  /// 课表「今天」列上是否显示当前时间指示线。
  bool get showNowIndicator;

  /// 「今天」列是否铺全列底色（紫色高亮）。
  bool get todayColumnTint;
  Future<void> setTodayColumnTint(bool value);

  /// 进度区域底色（从顶部到当前时间，线下裸色）：`none`=无 / `solid`=纯色 /
  /// `gradient`=渐变。与横线、全列底色相互独立，可自由组合。
  String get progressFillStyle;
  Future<void> setProgressFillStyle(String value);

  /// 今天列两侧的紫色描边：`on`=全高显示 / `off`=隐藏 /
  /// `follow`=跟随进度（只在顶部到当前时刻之间，向进度线方向渐显）。
  String get todayColumnEdge;
  Future<void> setTodayColumnEdge(String value);

  /// 有备注的课程是否在卡片右上角显示星标提示。
  bool get showNoteStar;

  /// 当前生效的配色集 id。
  String get courseColorSetId;
  Future<void> setCourseColorSetId(String value);

  /// 用户自建的配色集（不含内置）。
  List<CourseColorSet> get customCourseColorSets;

  /// 内置 + 自建，按「内置在前、自建在后」排列。
  List<CourseColorSet> get courseColorSets;

  /// 解析后的当前配色集，永远返回一套可用集合（找不到回落到默认）。
  CourseColorSet get activeCourseColorSet;

  Future<void> saveCustomCourseColorSet(CourseColorSet set);
  Future<void> deleteCustomCourseColorSet(String id);

  /// 带作用域的课程颜色覆盖表，键见 [courseColorOverrideKey]。
  Map<String, int> get courseColorOverrides;

  /// 写入某门课在指定作用域下的颜色；[colorValue] 为 null 表示清除这一条。
  Future<void> setCourseColorOverrideAt({
    required String identity,
    required CourseColorScope scope,
    int? colorValue,
    int? week,
    int? dayIndex,
    int? startSection,
  });

  /// 清除某门课的全部颜色覆盖（所有作用域）。
  Future<void> clearCourseColorOverrides(String identity);

  /// 便捷方法：把 [identity] 在全周次统一指定成 [colorValue]。
  Future<void> setCourseColorOverride(String identity, int? colorValue);

  /// 用户已经在「课表协作」的提示弹窗里勾选过「不再提示」。
  bool get collaborationNoticeDismissed;
  Future<void> setCollaborationNoticeDismissed(bool value);

  /// 主课表上叠加显示哪些同学的课表（存同学快照的 id）。
  ///
  /// 空列表表示不叠加。只存 id，不存课表本身 —— 快照有自己的存取通道，
  /// 放在设置里会让同一份数据出现两个来源。
  List<String> get visiblePeerIds;
  Future<void> setVisiblePeerIds(List<String> ids);

  /// 成绩页是否显示全部记录（正考 / 补考 / 重修各占一行）。
  ///
  /// false（默认）时按课程合并、只展示最高分；true 时不合并，原样列出每一条。
  /// 只影响列表展示，统计始终按课程去重。
  bool get showAllScoreRecords;

  /// 课表卡片上是否移除地点里冗余的「江阴」（详情页仍保留原文）。
  bool get hideJiangyinInSchedule;

  /// 课表页顶部是否显示姓名与学号。
  ///
  /// 默认显示。关闭后课表页抬头不渲染这块信息，分享课表图也不提供打印身份选项；
  /// 可在设置 → 课表显示中重新打开。
  bool get showStudentNameInSchedule;

  /// 课表页是否使用无卡片极简抬头。
  ///
  /// 默认关闭。开启后周次作为主标题、学期作为辅助信息，并隐藏同步状态与
  /// 「今天」按钮；旧抬头保留给默认设置。
  bool get scheduleMinimalHeaderEnabled;

  /// 校内服务使用哪条网络通道。
  ///
  /// 默认直连。学校把某些系统限制为仅校园网可达时，用户可切到「仅 WebVPN」，
  /// 或选「自动」让连接类失败首次发生时自动回退。
  NetworkChannel get networkChannel;

  Future<void> setNetworkChannel(NetworkChannel value);

  /// 详情页地点含 I/II/III/IV（或罗马数字）时，是否补注「（南京 第X教学楼）」。
  bool get showBuildingHintInDetail;

  /// 课表卡片上的全角括号「（）」是否显示成半角「()」。
  ///
  /// 教务的课程名与地点里大量使用全角括号，两个字宽换成半个字宽能给
  /// 狭窄的课表格子省出可观的行宽。只影响课表卡片显示：详情页、编辑器、
  /// 日历导出看到的仍是存档里的原文。
  bool get halfWidthBracketsInSchedule;

  /// 课表卡片、桌面小组件和课程提醒是否使用高频课程简写。
  ///
  /// 只影响空间紧张的展示位置；详情、成绩、大纲、备份和分享仍使用原始课程名。
  bool get useCourseAbbreviations;
  Future<void> restore();
  Future<void> pickScheduleBackground();
  Future<Uint8List?> selectScheduleBackgroundImage();
  Future<String?> selectScheduleBackgroundVideo();
  Future<void> setScheduleBackgroundVideoPath(String? path);
  Future<void> toggleTheme();
  Future<void> clearScheduleBackground();
  Future<void> setScheduleBackgroundBytes(Uint8List? bytes);
  Future<void> setScheduleBackgroundTransform(BackgroundImageTransform value);
  Future<void> setScheduleBackgroundOpacity(double value);
  Future<void> setSemesterStartDate(DateTime date);
  Future<void> clearSemesterStartDate();

  /// 「如何确定开学日期」规则提示是否已在 [term] 学期确认过。
  ///
  /// 持久化、按学期记录：时间长了人会忘记，因此每个新学期恢复提醒一次，
  /// 同一学期内确认过就不再弹。
  Future<bool> hasStartRuleAck(String term);

  /// 记下 [term] 学期已确认过规则提示。
  Future<void> ackStartRule(String term);
  Future<void> setShowSectionStartTime(bool value);
  Future<void> setShowSectionEndTime(bool value);
  Future<void> setShowCardSectionRange(bool value);
  Future<void> setOverlapOffsetEnabled(bool value);
  Future<void> setShowNowIndicator(bool value);
  Future<void> setShowNoteStar(bool value);
  Future<void> setShowAllScoreRecords(bool value);
  Future<void> setHideJiangyinInSchedule(bool value);
  Future<void> setShowStudentNameInSchedule(bool value);
  Future<void> setScheduleMinimalHeaderEnabled(bool value);
  Future<void> setShowBuildingHintInDetail(bool value);
  Future<void> setHalfWidthBracketsInSchedule(bool value);
  Future<void> setUseCourseAbbreviations(bool value);

  /// 重叠课程详情面板的上下顺序：组合指纹 → 课程身份键的顺序。
  ///
  /// 时间重叠的课程在详情面板里上下排列，长按拖动可调整顺序（见
  /// `widgets/schedule_grid.dart`）。键是组合指纹、值是组内顺序，格式与
  /// 计算都放在 `models/course_overlap_order.dart`，这里只负责存取——
  /// 因此**换周次、换学期**（组合不同）互不影响，重新同步课表也仍然对得上
  /// （课程的 id 是稳定指纹）。
  Map<String, List<String>> get courseOverlapOrders;

  /// 记下某个重叠组合的课程顺序（[order] 为课程身份键，按展示顺序从上到下）。
  ///
  /// 同一组合再次拖动会整体覆盖这份记录。
  Future<void> saveCourseOverlapOrder(String groupKey, List<String> order);

  /// 空闲教室查询：用户上次查询选择的校区与教学楼，用于下次回显。
  String? get lastFreeClassroomCampus;
  String? get lastFreeClassroomBuilding;
  Future<void> saveLastFreeClassroomSelection({
    required String campus,
    required String building,
  });

  /// 是否在每次冷启动时自动同步课表。
  ///
  /// 默认 false：有课表缓存时不打扰教务处，仅在用户手动刷新时更新。
  bool get syncScheduleOnLaunch;
  Future<void> setSyncScheduleOnLaunch(bool value);

  /// 课表自动更新的最小间隔；默认 [ScheduleSyncInterval.never]（不自动更新）。
  ScheduleSyncInterval get scheduleSyncInterval;
  Future<void> setScheduleSyncInterval(ScheduleSyncInterval value);

  /// 最近一次课表同步成功的时间，用于按 [scheduleSyncInterval] 判断是否到期。
  DateTime? get lastScheduleSyncAt;

  /// 记录一次课表同步成功（更新 [lastScheduleSyncAt]）。
  Future<void> markScheduleSynced(DateTime time);

  /// 是否额外接收测试版更新（灰度）。
  ///
  /// 默认 false：只提示正式版；开启后，正式版与标注为测试版的版本都会提示。
  /// 开关入口藏在「长按应用页『设置』卡片」的构建信息面板里，不对外显眼。
  bool get receiveBetaUpdates;
  Future<void> setReceiveBetaUpdates(bool value);

  /// 是否允许收集匿名使用数据（原生端 Clarity 的会话回放、Web 端百度统计与
  /// Clarity 网页脚本）。
  ///
  /// **默认 false**：必须先由用户明确同意才开始收集（按 opt-in 处理）。未授权
  /// 时原生端 Clarity 连初始化都不会发生、网页端脚本也不会注入，不产生任何
  /// 上报请求。
  ///
  /// 说明：Firebase（Analytics / Crashlytics）已彻底移除，依赖、Gradle 插件与
  /// 原生配置都不再存在（原因见 `app/telemetry_gate_io.dart` 顶部的说明）。
  bool get dataCollectionEnabled;
  Future<void> setDataCollectionEnabled(bool value);

  /// 是否允许在后台（App 没打开时）定期检查**考试安排**（默认 false）。
  ///
  /// **opt-in**：后台联网属于"用户没看着的时候替他发请求"，必须本人明确
  /// 打开才算同意。它与 [backgroundScoreCheckEnabled] 各自独立——只想知道
  /// 出分的可以只开成绩，只关心考试安排的可以只开考试。
  ///
  /// 它与 [dataCollectionEnabled] 是**两件事**，不要混为一谈：
  /// - 后台检查查的是用户**自己的**考试与成绩，属于应用功能，数据只进本机；
  /// - 数据收集是匿名使用统计（Clarity 会话回放、百度统计等），会上报到第三方。
  /// 关掉数据收集不影响后台检查，反之亦然。
  bool get backgroundExamCheckEnabled;
  Future<void> setBackgroundExamCheckEnabled(bool value);

  /// 是否允许在后台（App 没打开时）定期检查**成绩**（默认 false）。
  ///
  /// 默认 false 的理由同 [backgroundExamCheckEnabled]。出分提醒是相对打扰的
  /// 一类，因此与考试分开控制；关掉之后后台不再查成绩、也不发成绩通知，
  /// 打开 App 时成绩页面照常可用（它本来就每次启动都会静默刷新）。
  bool get backgroundScoreCheckEnabled;
  Future<void> setBackgroundScoreCheckEnabled(bool value);

  /// 发现**新考试**时，打开应用要不要弹窗提醒（默认 true）。
  ///
  /// 这是"贴脸提醒"那一层：用户点开 App 时把新考试摆到眼前。关掉之后数据
  /// 照常同步，只是不再打断当前操作。
  bool get examAlertPopupEnabled;
  Future<void> setExamAlertPopupEnabled(bool value);

  /// 发现**新考试**时，要不要发系统通知（默认 true）。
  ///
  /// 与弹窗是彼此独立的两层：只想安静的人可以关掉通知、只留进 App 时的弹窗，
  /// 也可以反过来只留通知。
  ///
  /// 注意它不等于系统通知权限（Android 13+ 由系统控制）：这里是应用内的
  /// 意愿开关，权限没授予时本来也发不出去。
  bool get examAlertNotificationEnabled;
  Future<void> setExamAlertNotificationEnabled(bool value);

  /// 考前提醒总开关（默认 true）。打开后：开考前 N 天一条，开考前 60、30、
  /// 15 分钟各一条。
  ///
  /// 三档分钟数不单独给开关：用户要的是「无论如何开考前都要提醒」，能一档一档
  /// 关掉反而会让提醒悄悄失效。要安静就关总开关。
  bool get examReminderEnabled;
  Future<void> setExamReminderEnabled(bool value);

  /// 开考前提前几天提醒；0 表示不提前，只保留 60/30/15 分钟三档。
  ///
  /// 取值范围 [0, 1, 2, 3, 7]，存档里出现别的值按 1 处理。
  int get examReminderDaysBefore;
  Future<void> setExamReminderDaysBefore(int value);

  /// 发现**新成绩**时，打开应用要不要弹窗提醒（默认 true）。语义同
  /// [examAlertPopupEnabled]，只是管的是成绩。
  bool get scoreAlertPopupEnabled;
  Future<void> setScoreAlertPopupEnabled(bool value);

  /// 发现**新成绩**时，要不要发系统通知（默认 true）。语义同
  /// [examAlertNotificationEnabled]，只是管的是成绩。
  bool get scoreAlertNotificationEnabled;
  Future<void> setScoreAlertNotificationEnabled(bool value);

  /// 用户已同意的政策版本；0 表示从未同意过。
  int get acceptedPolicyVersion;

  /// 是否需要向用户展示政策弹窗（从未同意，或同意的版本低于当前版本）。
  ///
  /// 两个条件都要看，缺一不可：只看版本号会漏掉「版本号写进去了、同意布尔
  /// 却没落盘」的半写存档——那种状态下界面是「未同意无法使用」，而判据却说
  /// 「不用再问」，用户就永远卡死、连弹窗都等不到。详见实现里的注释。
  bool get needsPolicyConsent;

  /// 记录一次政策同意：写入版本号与协议状态，同时记录用户对数据收集的选择。
  ///
  /// 两件事在一次交互里完成，但**互不绑定**：用户可以同意协议而拒绝数据收集
  /// （[dataCollection] 传 false），弹窗上用两个独立按钮体现这一点。
  Future<void> acceptCurrentPolicy({required bool dataCollection});

  /// 江阴校区宿舍电费绑定的宿舍号（如 `10103`）。null 表示未绑定。
  ///
  /// 只存宿舍号，不存令牌：江阴的登录只要宿舍号，进入页面时静默重登即可，
  /// 落盘令牌等于把查询权限写进备份与分享链路。
  String? get jiangyinDormRoom;
  Future<void> setJiangyinDormRoom(String? value);

  /// 用户选择「添加到个人页面」后的全部宿舍摘要，按添加顺序；空列表表示未添加。
  List<DormEnergyMemo> get dormEnergyMemos;
  Future<void> setDormEnergyMemos(List<DormEnergyMemo> value);

  /// 添加或更新一条宿舍摘要（按 [DormEnergyMemo.identity] 去重）。
  Future<void> upsertDormEnergyMemo(DormEnergyMemo memo);

  /// 从已添加列表中移除一条宿舍摘要；[identity] 为 [DormEnergyMemo.storageIdentity]。
  Future<void> removeDormEnergyMemo(String identity);

  /// 个人页电费格显示哪几间：`DormEnergyMemo.storageIdentity` 列表，最多两间。
  List<String> get dormEnergyPersonalPicks;

  /// 用户是否显式设置过个人页显示哪几间（用于把「从没设置」与「清空」分开）。
  bool get dormEnergyPersonalPicksSet;
  Future<void> setDormEnergyPersonalPicks(List<String> picks);

  /// 电费页两个校区的「宿舍一 / 宿舍二」槽位选择。
  DormEnergySlots get dormEnergySlots;
  Future<void> setDormEnergySlots(DormEnergySlots slots);

  /// 南京校区是否成功查询过至少一次宿舍电费。
  bool get nanjingDormKnown;
  Future<void> setNanjingDormKnown(bool value);

  /// 后台 isolate 可能改写了电费摘要；前台回到前台时读回内存。
  Future<void> reloadDormEnergyMemo();

  /// 当前宿舍电费绑定所属的学号；空串表示尚未归属（旧数据 / 未登录）。
  String get dormEnergyAccountId;

  /// 把宿舍电费绑定切换到 [studentId]。
  ///
  /// 首次归属时把旧版全局键里的绑定迁到该学号下并删除全局键；换号时只载入
  /// 目标学号自己的绑定，不同学号之间互不可见。
  Future<void> useDormEnergyAccount(String studentId);
}

class LocalSettingsRepository extends SettingsRepository {
  @override
  DateTime? get semesterStartDate => _demoSession?.active ?? false
      ? _demoSession!.semesterStartDate
      : _semesterStartDate;

  @override
  double get scheduleBackgroundOpacity => _scheduleBackgroundOpacity;

  @override
  Uint8List? get scheduleBackgroundBytes => _scheduleBackgroundBytes;

  @override
  String? get scheduleBackgroundVideoPath => _scheduleBackgroundVideoPath;

  @override
  BackgroundImageTransform get scheduleBackgroundTransform =>
      _scheduleBackgroundTransform;

  @override
  bool get hasAcceptedUserAgreement => _hasAcceptedUserAgreement;

  @override
  String get themeMode => _themeMode;

  @override
  int? get themeSeedColor => _themeSeedColor;

  @override
  bool get floatingSnackBar => _floatingSnackBar;

  @override
  bool get showSyncReadyNotice => _showSyncReadyNotice;

  @override
  bool get showSemesterDateMissingNotice => _showSemesterDateMissingNotice;

  @override
  bool get desktopGuideDismissed => _desktopGuideDismissed;

  @override
  bool get examScoreCarouselDismissed => _examScoreCarouselDismissed;

  @override
  bool get desktopNavCollapsed => _desktopNavCollapsed;

  @override
  bool get courseNotificationEnabled => _courseNotificationEnabled;

  @override
  int get courseReminderLeadMinutes => _courseReminderLeadMinutes;

  @override
  bool get courseNearEndNotificationEnabled =>
      _courseNearEndNotificationEnabled;

  @override
  bool get weekChangeReminderEnabled => _weekChangeReminderEnabled;

  @override
  CourseWeekBaseline get weekChangeBaseline => _weekChangeBaseline;

  @override
  bool get weekChangeSystemNotification => _weekChangeSystemNotification;

  @override
  WidgetCountdownStyle get widgetCountdownStyle => _widgetCountdownStyle;

  @override
  String get widgetCountdownFormat => _widgetCountdownFormat;

  @override
  String? get studyRoomPassword => _studyRoomPassword;

  @override
  bool get courseQueryViewHintShown => _courseQueryViewHintShown;

  @override
  bool get showSectionStartTime => _showSectionStartTime;

  @override
  bool get showSectionEndTime => _showSectionEndTime;

  @override
  bool get showCardSectionRange => _showCardSectionRange;

  @override
  bool get showGridVerticalLines => _showGridVerticalLines;

  @override
  bool get showGridHorizontalLines => _showGridHorizontalLines;

  @override
  ScheduleBreakBandDisplay get scheduleBreakBandDisplay =>
      _scheduleBreakBandDisplay;

  @override
  double get scheduleBreakBandHeight => _scheduleBreakBandHeight;

  @override
  bool get scheduleBreakBandTint => _scheduleBreakBandTint;

  @override
  AppCenterLayout get appCenterLayout => _appCenterLayout;

  @override
  List<String> get appCenterFavorites => _appCenterFavorites;

  @override
  List<String> get desktopSidebarAppIds => _desktopSidebarAppIds;

  @override
  NavBarStyle get navBarStyle => _navBarStyle;

  @override
  bool get contentUnderNavBar => _contentUnderNavBar;

  @override
  bool get scheduleExtraScroll => _scheduleExtraScroll;

  @override
  bool get scheduleAgendaButtonVisible => _scheduleAgendaButtonVisible;

  @override
  double? get scheduleAgendaButtonRight => _scheduleAgendaButtonRight;

  @override
  double? get scheduleAgendaButtonBottom => _scheduleAgendaButtonBottom;

  @override
  bool get overlapOffsetEnabled => _overlapOffsetEnabled;

  @override
  bool get showNowIndicator => _showNowIndicator;

  @override
  bool get todayColumnTint => _todayColumnTint;

  @override
  String get progressFillStyle => _progressFillStyle;

  @override
  ScheduleRowHeightMode get scheduleRowHeightMode => _scheduleRowHeightMode;

  @override
  double get scheduleRowHeightScale => _scheduleRowHeightScale;

  @override
  String get todayColumnEdge => _todayColumnEdge;

  @override
  bool get showNoteStar => _showNoteStar;

  @override
  String get courseColorSetId => _courseColorSetId;

  @override
  List<CourseColorSet> get customCourseColorSets => _customCourseColorSets;

  @override
  List<CourseColorSet> get courseColorSets => [
    ...builtInCourseColorSets,
    ..._customCourseColorSets,
  ];

  @override
  CourseColorSet get activeCourseColorSet =>
      resolveCourseColorSet(courseColorSets, _courseColorSetId);

  @override
  Map<String, int> get courseColorOverrides => _courseColorOverrides;

  @override
  bool get collaborationNoticeDismissed => _collaborationNoticeDismissed;

  @override
  List<String> get visiblePeerIds => _visiblePeerIds;

  @override
  bool get showAllScoreRecords => _showAllScoreRecords;

  @override
  bool get hideJiangyinInSchedule => _hideJiangyinInSchedule;

  @override
  bool get showStudentNameInSchedule => _showStudentNameInSchedule;

  @override
  bool get scheduleMinimalHeaderEnabled => _scheduleMinimalHeaderEnabled;

  @override
  NetworkChannel get networkChannel => _networkChannel;

  @override
  bool get showBuildingHintInDetail => _showBuildingHintInDetail;

  @override
  Map<String, List<String>> get courseOverlapOrders => _courseOverlapOrders;

  @override
  bool get halfWidthBracketsInSchedule => _halfWidthBracketsInSchedule;

  @override
  bool get useCourseAbbreviations => _useCourseAbbreviations;

  @override
  bool get syncScheduleOnLaunch => _syncScheduleOnLaunch;

  @override
  ScheduleSyncInterval get scheduleSyncInterval => _scheduleSyncInterval;

  @override
  DateTime? get lastScheduleSyncAt => _lastScheduleSyncAt;

  @override
  bool get receiveBetaUpdates => _receiveBetaUpdates;

  @override
  bool get dataCollectionEnabled => _dataCollectionEnabled;

  @override
  bool get backgroundExamCheckEnabled => _backgroundExamCheckEnabled;

  @override
  bool get backgroundScoreCheckEnabled => _backgroundScoreCheckEnabled;

  @override
  bool get examAlertPopupEnabled => _examAlertPopupEnabled;

  @override
  bool get examAlertNotificationEnabled => _examAlertNotificationEnabled;

  @override
  bool get examReminderEnabled => _examReminderEnabled;

  @override
  int get examReminderDaysBefore => _examReminderDaysBefore;

  @override
  bool get scoreAlertPopupEnabled => _scoreAlertPopupEnabled;

  @override
  bool get scoreAlertNotificationEnabled => _scoreAlertNotificationEnabled;

  @override
  int get acceptedPolicyVersion => _acceptedPolicyVersion;

  @override
  bool get needsPolicyConsent =>
      !_hasAcceptedUserAgreement ||
      _acceptedPolicyVersion < SettingsRepository.currentPolicyVersion;

  LocalSettingsRepository(
    this._storage,
    this._images, {
    DemoSession? demoSession,
  }) : _demoSession = demoSession;
  final PreferencesService _storage;
  final ImagePickerService _images;
  final DemoSession? _demoSession;
  String _themeMode = 'system';
  int? _themeSeedColor;
  bool _floatingSnackBar = true;
  bool _showSyncReadyNotice = true;
  bool _showSemesterDateMissingNotice = true;
  bool _desktopGuideDismissed = false;
  bool _examScoreCarouselDismissed = false;
  bool _desktopNavCollapsed = false;
  // 课程提醒默认关闭：实时通知和下课提醒都必须由用户明确开启。
  bool _courseNotificationEnabled = false;
  int _courseReminderLeadMinutes = 25;
  bool _courseNearEndNotificationEnabled = false;

  // 周次变化提醒：默认关闭；开启后默认与「本周」对比，并允许进通知栏。
  bool _weekChangeReminderEnabled = false;
  CourseWeekBaseline _weekChangeBaseline = CourseWeekBaseline.current;
  bool _weekChangeSystemNotification = true;
  WidgetCountdownStyle _widgetCountdownStyle = WidgetCountdownStyle.off;
  String _widgetCountdownFormat = WidgetCountdownStyle.defaultCustomFormat;
  String? _studyRoomPassword;
  String? _clockSkewPromptedOn;
  bool _courseQueryViewHintShown = false;
  bool _hasAcceptedUserAgreement = false;
  Uint8List? _scheduleBackgroundBytes;
  String? _scheduleBackgroundVideoPath;
  double _scheduleBackgroundOpacity = 0.32;
  BackgroundImageTransform _scheduleBackgroundTransform =
      BackgroundImageTransform.identity;
  DateTime? _semesterStartDate;
  bool _showSectionStartTime = true;
  bool _showSectionEndTime = true;
  bool _showCardSectionRange = true;
  bool _showGridVerticalLines = true;
  bool _showGridHorizontalLines = true;
  bool _overlapOffsetEnabled = true;
  bool _showNowIndicator = true;
  bool _todayColumnTint = true;
  String _progressFillStyle = 'none';
  String _todayColumnEdge = 'on';
  ScheduleRowHeightMode _scheduleRowHeightMode = ScheduleRowHeightMode.even;
  double _scheduleRowHeightScale = ScheduleRowHeightScale.defaultValue;
  ScheduleBreakBandDisplay _scheduleBreakBandDisplay =
      ScheduleBreakBandDisplay.always;
  double _scheduleBreakBandHeight = ScheduleBreakBandMetrics.emptyUnits;
  bool _scheduleBreakBandTint = true;
  AppCenterLayout _appCenterLayout = AppCenterLayout.card;
  List<String> _appCenterFavorites = const [];
  List<String> _desktopSidebarAppIds = const [];
  NavBarStyle _navBarStyle = NavBarStyle.floating;
  bool _contentUnderNavBar = true;
  bool _scheduleExtraScroll = false;
  bool _scheduleAgendaButtonVisible = true;
  double? _scheduleAgendaButtonRight;
  double? _scheduleAgendaButtonBottom;

  /// 合法的进度底色值。
  static const _progressFillStyleValues = {'none', 'solid', 'gradient'};

  /// 合法的列描边模式值。
  static const _todayColumnEdgeValues = {'on', 'off', 'follow'};
  bool _showNoteStar = true;
  String _courseColorSetId = defaultCourseColorSetId;
  List<CourseColorSet> _customCourseColorSets = const [];
  Map<String, int> _courseColorOverrides = const {};
  bool _collaborationNoticeDismissed = false;
  List<String> _visiblePeerIds = const [];
  bool _showAllScoreRecords = false;
  bool _hideJiangyinInSchedule = false;
  bool _showStudentNameInSchedule = true;
  bool _scheduleMinimalHeaderEnabled = false;
  NetworkChannel _networkChannel = NetworkChannel.direct;
  bool _showBuildingHintInDetail = true;
  bool _halfWidthBracketsInSchedule = false;
  bool _useCourseAbbreviations = false;
  // 重叠课程详情面板的顺序存档：量级很小（每个被拖过的组合一条），构建列表也
  // 很短，只读不清理；换学期后旧组合自然不再被访问。
  Map<String, List<String>> _courseOverlapOrders = const {};
  bool _syncScheduleOnLaunch = false;
  ScheduleSyncInterval _scheduleSyncInterval = ScheduleSyncInterval.never;
  DateTime? _lastScheduleSyncAt;
  bool _receiveBetaUpdates = false;
  bool _dataCollectionEnabled = false;
  // 后台检查：考试与成绩各自 opt-in（默认关）。旧版是一个总开关 + 两个默认
  // 开的子项，迁移逻辑见 restore()。
  bool _backgroundExamCheckEnabled = false;
  bool _backgroundScoreCheckEnabled = false;
  // 提醒：按「考试 / 成绩」各给弹窗与系统通知一个开关，四个默认都开——
  // 「新考试 / 新成绩出分」的提醒正是用户装这个应用最想要的功能。
  bool _examAlertPopupEnabled = true;
  bool _examAlertNotificationEnabled = true;
  bool _examReminderEnabled = true;
  int _examReminderDaysBefore = 1;
  bool _scoreAlertPopupEnabled = true;
  bool _scoreAlertNotificationEnabled = true;
  int _acceptedPolicyVersion = 0;

  /// 江阴校区宿舍电费绑定的宿舍号。空串按未绑定处理。
  String? _jiangyinDormRoom;

  /// 宿舍电费摘要列表；同时决定应用中心是否直接进校区页。
  List<DormEnergyMemo> _dormEnergyMemos = const [];

  /// 个人页电费格显示哪几间（storageIdentity 列表，最多两间）。
  List<String> _dormEnergyPersonalPicks = const [];

  /// 用户是否显式设置过 picks（区分「从没设置」和「清空为 0 间」）。
  bool _dormEnergyPersonalPicksSet = false;

  /// 电费页两个校区的「宿舍一 / 宿舍二」槽位。
  DormEnergySlots _dormEnergySlots = const DormEnergySlots();

  /// 南京校区是否成功查询过至少一次宿舍电费。
  bool _nanjingDormKnown = false;

  /// 宿舍电费绑定当前归属的学号。
  ///
  /// 换号后各学号只看到自己的绑定：空串表示尚未归属（登录前 / 旧版数据），
  /// 此时仍读写全局旧键，等第一次 [useDormEnergyAccount] 时迁移到该学号名下。
  String _dormEnergyAccountId = '';

  /// 演示态：电费用独立的 `demo` 分档，不改动真实账号的归属与分档。
  bool _dormEnergyDemoMode = false;

  /// 按学号分档的宿舍电费存储键。
  ///
  /// 未归属时用全局旧键（兼容旧版数据），归属后加 `_<学号>` 后缀。
  String _dormKey(String base) => SettingsRepository.dormEnergyAccountKey(
    base,
    _dormEnergyDemoMode ? DemoSession.studentId : _dormEnergyAccountId,
  );
  @override
  bool get hasScheduleBackground =>
      _scheduleBackgroundBytes != null || _scheduleBackgroundVideoPath != null;
  @override
  bool get hasSemesterStartDate => semesterStartDate != null;
  @override
  Future<void> restore() async {
    final prefs = await _storage.open();
    // 主题模式：新键为三态字符串，默认「跟随系统」。老存档只有
    // is_dark_theme 布尔（getBool 返回 null = 从未设置过主题），有值时
    // 一次性映射进来（true → 暗色，false → 浅色），尊重老用户的选择。
    final legacyDark = prefs.getBool(_themeModeKey);
    _themeMode =
        prefs.getString(_themeModeValueKey) ??
        (legacyDark == null
            ? 'system'
            : legacyDark
            ? 'dark'
            : 'light');
    final seed = int.tryParse(prefs.getString(_themeSeedColorKey) ?? '');
    _themeSeedColor = seed != null && _validThemeSeedColor(seed) ? seed : null;
    _floatingSnackBar = prefs.getBool(_floatingSnackBarKey) ?? true;
    _dormEnergyAccountId =
        prefs.getString(_dormEnergyAccountIdKey)?.trim() ?? '';
    _dormEnergyDemoMode = false;
    final dormRoom =
        prefs.getString(_dormKey(_jiangyinDormRoomKey))?.trim() ?? '';
    _jiangyinDormRoom = dormRoom.isEmpty ? null : dormRoom;
    _dormEnergyMemos =
        DormEnergyMemo.listFromJsonString(
          prefs.getString(_dormKey(_dormEnergyMemosKey)),
        ) ??
        DormEnergyMemo.listFromJsonString(
          prefs.getString(_dormKey(_dormEnergyMemoKey)),
        ) ??
        const [];
    _dormEnergyPersonalPicks = _decodeDormEnergyPicks(
      prefs.getString(_dormKey(_dormEnergyPersonalPicksKey)),
    );
    _dormEnergyPersonalPicksSet =
        prefs.getString(_dormKey(_dormEnergyPersonalPicksKey)) != null;
    _dormEnergySlots = DormEnergySlots.fromJsonString(
      prefs.getString(_dormKey(_dormEnergySlotsKey)),
    );
    _nanjingDormKnown =
        prefs.getBool(_dormKey(_nanjingDormKnownKey)) ?? false;
    _showSyncReadyNotice = prefs.getBool(_showSyncReadyNoticeKey) ?? true;
    _showSemesterDateMissingNotice =
        prefs.getBool(_showSemesterDateMissingNoticeKey) ?? true;
    _desktopGuideDismissed = prefs.getBool(_desktopGuideDismissedKey) ?? false;
    _examScoreCarouselDismissed =
        prefs.getBool(_examScoreCarouselDismissedKey) ?? false;
    _desktopNavCollapsed = prefs.getBool(_desktopNavCollapsedKey) ?? false;
    _courseNotificationEnabled =
        prefs.getBool(_courseNotificationEnabledKey) ?? false;
    _courseReminderLeadMinutes =
        (int.tryParse(prefs.getString(_courseReminderLeadMinutesKey) ?? '') ??
                25)
            .clamp(10, 60)
            .toInt();
    _courseNearEndNotificationEnabled =
        prefs.getBool(_courseNearEndNotificationEnabledKey) ?? false;
    _weekChangeReminderEnabled =
        prefs.getBool(_weekChangeReminderEnabledKey) ?? false;
    _weekChangeBaseline = CourseWeekBaseline.fromStorage(
      prefs.getString(_weekChangeBaselineKey),
    );
    _weekChangeSystemNotification =
        prefs.getBool(_weekChangeSystemNotificationKey) ?? true;
    _widgetCountdownStyle = WidgetCountdownStyle.fromStorage(
      prefs.getString(_widgetCountdownStyleKey),
    );
    _widgetCountdownFormat = _normalizeCountdownFormat(
      prefs.getString(_widgetCountdownFormatKey),
    );
    _studyRoomPassword = deobfuscateCredential(
      prefs.getString(_studyRoomPasswordKey),
    );
    _clockSkewPromptedOn = prefs.getString(_clockSkewPromptedOnKey);
    _hasAcceptedUserAgreement =
        prefs.getBool(userAgreementAcceptedKey) ?? false;
    _lastFreeClassroomCampus = prefs.getString(_freeClassroomCampusKey);
    _lastFreeClassroomBuilding = prefs.getString(_freeClassroomBuildingKey);
    // 课表显示偏好与主题一样，未同意协议时也照常恢复。
    _showSectionStartTime = prefs.getBool(_showSectionStartTimeKey) ?? true;
    _courseQueryViewHintShown =
        prefs.getBool(_courseQueryViewHintShownKey) ?? false;
    _showSectionEndTime = prefs.getBool(_showSectionEndTimeKey) ?? true;
    _showCardSectionRange = prefs.getBool(_showCardSectionRangeKey) ?? true;
    _showGridVerticalLines = prefs.getBool(_showGridVerticalLinesKey) ?? true;
    _showGridHorizontalLines =
        prefs.getBool(_showGridHorizontalLinesKey) ?? true;
    _overlapOffsetEnabled = prefs.getBool(_overlapOffsetEnabledKey) ?? true;
    _scheduleRowHeightMode = ScheduleRowHeightMode.fromStorage(
      prefs.getString(_scheduleRowHeightModeKey),
    );
    _scheduleRowHeightScale = ScheduleRowHeightScale.clampValue(
      prefs.getDouble(_scheduleRowHeightScaleKey) ??
          ScheduleRowHeightScale.defaultValue,
    );
    _scheduleBreakBandDisplay = ScheduleBreakBandDisplay.fromStorage(
      prefs.getString(_scheduleBreakBandDisplayKey),
    );
    _scheduleBreakBandHeight = ScheduleBreakBandMetrics.clampEmptyUnits(
      prefs.getDouble(_scheduleBreakBandHeightKey) ??
          ScheduleBreakBandMetrics.emptyUnits,
    );
    _scheduleBreakBandTint = prefs.getBool(_scheduleBreakBandTintKey) ?? true;
    _appCenterLayout = AppCenterLayout.fromStorage(
      prefs.getString(_appCenterLayoutKey),
    );
    _appCenterFavorites = _decodeAppCenterFavorites(
      prefs.getString(_appCenterFavoritesKey),
    );
    _desktopSidebarAppIds = _decodeDesktopSidebarAppIds(
      prefs.getString(_desktopSidebarAppsKey),
    );
    _navBarStyle = NavBarStyle.fromStorage(prefs.getString(_navBarStyleKey));
    _contentUnderNavBar = prefs.getBool(_contentUnderNavBarKey) ?? true;
    // 老存档里可能出现「均分 + 内容穿透」这种互斥组合：均分不出滚动条，
    // 最后几节会被胶囊永久压住。按均分的要求收敛成「停在导航栏上方」。
    if (_scheduleRowHeightMode == ScheduleRowHeightMode.even) {
      _contentUnderNavBar = false;
    }
    _scheduleExtraScroll = prefs.getBool(_scheduleExtraScrollKey) ?? false;
    _scheduleAgendaButtonVisible =
        prefs.getBool(_scheduleAgendaButtonVisibleKey) ?? true;
    _scheduleAgendaButtonRight = prefs.getDouble(_scheduleAgendaButtonRightKey);
    _scheduleAgendaButtonBottom = prefs.getDouble(
      _scheduleAgendaButtonBottomKey,
    );
    _showNowIndicator = prefs.getBool(_showNowIndicatorKey) ?? true;
    // 迁移：旧「四选一方案」拆分为「全列底色开关 + 进度底色」两个正交选项。
    final legacyStyle = prefs.getString(_todayColumnStyleKey);
    _todayColumnTint =
        prefs.getBool(_todayColumnTintKey) ??
        (legacyStyle == null || legacyStyle == 'tint');
    final legacyFill = prefs.getBool(_nowIndicatorFillKey);
    _progressFillStyle =
        prefs.getString(_progressFillStyleKey) ??
        switch (legacyStyle) {
          'solid' => 'solid',
          'gradient' => 'gradient',
          _ => legacyFill == true ? 'gradient' : 'none',
        };
    _todayColumnEdge = prefs.getString(_todayColumnEdgeKey) ?? 'on';
    _showNoteStar = prefs.getBool(_showNoteStarKey) ?? true;
    _courseColorSetId =
        prefs.getString(_courseColorSchemeKey)?.trim().isNotEmpty == true
        ? prefs.getString(_courseColorSchemeKey)!.trim()
        : defaultCourseColorSetId;
    _customCourseColorSets = _decodeCourseColorSets(
      prefs.getString(_customCourseColorSetsKey),
    );
    _courseColorOverrides = _decodeCourseColorOverrides(
      prefs.getString(courseColorOverridesKey),
    );
    _collaborationNoticeDismissed =
        prefs.getBool(_collaborationNoticeDismissedKey) ?? false;
    _visiblePeerIds = _decodeIdList(prefs.getString(_visiblePeerIdsKey));
    _showAllScoreRecords = prefs.getBool(_showAllScoreRecordsKey) ?? false;
    _hideJiangyinInSchedule =
        prefs.getBool(_hideJiangyinInScheduleKey) ?? false;
    _showStudentNameInSchedule =
        prefs.getBool(_showStudentNameInScheduleKey) ?? true;
    _scheduleMinimalHeaderEnabled =
        prefs.getBool(_scheduleMinimalHeaderEnabledKey) ?? false;
    _networkChannel = NetworkChannel.fromStorage(
      prefs.getString(_networkChannelKey),
    );
    _showBuildingHintInDetail =
        prefs.getBool(_showBuildingHintInDetailKey) ?? true;
    _halfWidthBracketsInSchedule =
        prefs.getBool(_halfWidthBracketsInScheduleKey) ?? false;
    _useCourseAbbreviations =
        prefs.getBool(_useCourseAbbreviationsKey) ?? false;
    // 课表同步策略同样是本地偏好，未同意协议时也照常恢复。
    _syncScheduleOnLaunch = prefs.getBool(_syncScheduleOnLaunchKey) ?? false;
    _scheduleSyncInterval = ScheduleSyncInterval.fromStorage(
      prefs.getString(_scheduleSyncIntervalKey),
    );
    final rawLastSync = prefs.getString(_lastScheduleSyncAtKey);
    _lastScheduleSyncAt = rawLastSync == null
        ? null
        : DateTime.tryParse(rawLastSync);
    _receiveBetaUpdates = prefs.getBool(_receiveBetaUpdatesKey) ?? false;
    // 数据收集授权：存档里没有这个键 = 从未同意过 = 关闭（默认不收集）。
    _dataCollectionEnabled = prefs.getBool(dataCollectionEnabledKey) ?? false;
    // 后台检查：考试 / 成绩各自 opt-in（默认关），并负责老存档迁移。
    await _restoreBackgroundCheck(prefs);
    // 提醒：四个开关默认都开；老存档只有两个全局开关，新键缺失时用它兜底。
    _examAlertPopupEnabled = _restoreAlertPref(
      prefs,
      examAlertPopupEnabledKey,
      _legacyAlertPopupEnabledKey,
    );
    _examAlertNotificationEnabled = _restoreAlertPref(
      prefs,
      examAlertNotificationEnabledKey,
      _legacyAlertNotificationEnabledKey,
    );
    _scoreAlertPopupEnabled = _restoreAlertPref(
      prefs,
      scoreAlertPopupEnabledKey,
      _legacyAlertPopupEnabledKey,
    );
    _scoreAlertNotificationEnabled = _restoreAlertPref(
      prefs,
      scoreAlertNotificationEnabledKey,
      _legacyAlertNotificationEnabledKey,
    );
    // 考前提醒：默认开、提前 1 天。天数存成字符串，与课前提早分钟数一致，
    // 原生侧（Kotlin）用同一种方式直接读存档。
    _examReminderEnabled = prefs.getBool(examReminderEnabledKey) ?? true;
    _examReminderDaysBefore = examReminderDaysFallback(
      prefs.getString(examReminderDaysBeforeKey),
    );
    // 政策版本：老存档只有 user_agreement_accepted 布尔、没有版本号，读出来是 0，
    // 于是「已同意旧版协议」的老用户也会再看到一次新版政策弹窗——这正是我们要的。
    _acceptedPolicyVersion =
        int.tryParse(prefs.getString(_userAgreementVersionKey) ?? '') ?? 0;
    // Respect agreement before restoring personal settings.
    if (_hasAcceptedUserAgreement) {
      final raw = prefs.getString(_scheduleBackgroundKey);
      try {
        _scheduleBackgroundBytes = raw == null ? null : base64Decode(raw);
      } catch (_) {
        _scheduleBackgroundBytes = null;
      }
      final savedVideoPath = prefs.getString(_scheduleBackgroundVideoPathKey);
      if (savedVideoPath != null &&
          !await storedBackgroundVideoExists(savedVideoPath)) {
        _scheduleBackgroundVideoPath = null;
        await prefs.remove(_scheduleBackgroundVideoPathKey);
      } else {
        _scheduleBackgroundVideoPath = savedVideoPath;
      }
      _scheduleBackgroundOpacity =
          (prefs.getDouble(_scheduleBackgroundOpacityKey) ?? 0.32).clamp(
            0.0,
            1.0,
          );
      _scheduleBackgroundTransform = BackgroundImageTransform.decode(
        prefs.getString(_scheduleBackgroundTransformKey),
      );
      _semesterStartDate = _decodeDate(prefs.getString(_semesterStartDateKey));
      // 顺序存档的键由课程身份拼成（含课程名/地点等），与背景图一样属于
      // 用户自己的内容，因此同样放在同意协议之后才恢复。
      _courseOverlapOrders = _decodeCourseOverlapOrders(
        prefs.getString(courseOverlapOrdersKey),
      );
    }
    notifyListeners();
  }

  /// 后台检查的两个开关：**opt-in**（默认关），并负责老存档的一次性迁移。
  ///
  /// 旧模型是「一个总开关 + 两个默认开的子开关」，新模型是「考试 / 成绩各自
  /// 一个开关」。迁移口径：
  /// - 老总开关没打开（键不存在或为 false）→ 两项都关，与旧行为完全一致；
  /// - 老总开关打开过 → 继承当时的两个子项取值（没存过子项即默认开）。
  ///
  /// 迁移完把总开关键删掉，否则下次启动还会当成老存档再迁移一遍。
  Future<void> _restoreBackgroundCheck(PreferencesService prefs) async {
    final legacyMaster = prefs.getBool(_legacyBackgroundSyncEnabledKey);
    if (legacyMaster == null) {
      _backgroundExamCheckEnabled =
          prefs.getBool(backgroundExamCheckEnabledKey) ?? false;
      _backgroundScoreCheckEnabled =
          prefs.getBool(backgroundScoreCheckEnabledKey) ?? false;
      return;
    }
    _backgroundExamCheckEnabled =
        legacyMaster && (prefs.getBool(backgroundExamCheckEnabledKey) ?? true);
    _backgroundScoreCheckEnabled =
        legacyMaster && (prefs.getBool(backgroundScoreCheckEnabledKey) ?? true);
    await prefs.setBool(
      backgroundExamCheckEnabledKey,
      _backgroundExamCheckEnabled,
    );
    await prefs.setBool(
      backgroundScoreCheckEnabledKey,
      _backgroundScoreCheckEnabled,
    );
    await prefs.remove(_legacyBackgroundSyncEnabledKey);
  }

  /// 提醒开关的读取：新键优先，缺失时用旧版的全局开关兜底，再缺就默认开。
  ///
  /// 旧版把「弹窗」「系统通知」各做成一个全局开关（考试与成绩共用），新版按
  /// 考试 / 成绩拆开。老用户的选择由此原样继承，不会因为升级被重置。
  bool _restoreAlertPref(
    PreferencesService prefs,
    String key,
    String legacyKey,
  ) => prefs.getBool(key) ?? prefs.getBool(legacyKey) ?? true;

  @override
  String? get lastFreeClassroomCampus => _lastFreeClassroomCampus;

  @override
  String? get lastFreeClassroomBuilding => _lastFreeClassroomBuilding;

  @override
  Future<void> saveLastFreeClassroomSelection({
    required String campus,
    required String building,
  }) async {
    _lastFreeClassroomCampus = campus;
    _lastFreeClassroomBuilding = building;
    final prefs = await _storage.open();
    await prefs.setString(_freeClassroomCampusKey, campus);
    await prefs.setString(_freeClassroomBuildingKey, building);
  }

  @override
  Future<void> acceptCurrentPolicy({required bool dataCollection}) async {
    // 先把内存状态落定并通知界面，再去写盘。
    //
    // 写盘与读盘都可能失败：存储不可写（Android 存储异常 / 浏览器禁用
    // localStorage）、restore() 里背景视频文件检查抛异常……一旦失败发生在
    // 「写完之后」，界面就会一直停在「未同意使用协议，当前无法使用应用」，
    // 而版本号可能已经写进存档，弹窗从此不再出现——用户怎么点都出不来。
    // 用户此刻确实做出了选择，界面状态不该由某一次 IO 决定。
    _hasAcceptedUserAgreement = true;
    _acceptedPolicyVersion = SettingsRepository.currentPolicyVersion;
    _dataCollectionEnabled = dataCollection;
    notifyListeners();
    try {
      final prefs = await _storage.open();
      await prefs.setBool(userAgreementAcceptedKey, true);
      await prefs.setString(
        _userAgreementVersionKey,
        '${SettingsRepository.currentPolicyVersion}',
      );
      // 数据收集不跟协议绑定：用户可以同意协议却拒绝收集。
      await prefs.setBool(dataCollectionEnabledKey, dataCollection);
    } catch (error) {
      debugPrint('[settings] 政策同意落盘失败：$error');
    }
    // 读盘只为把「同意之后才该恢复的个人设置」补上，它失败不能推翻上面这次同意。
    try {
      await restore();
    } catch (error) {
      debugPrint('[settings] 同意协议后恢复设置失败：$error');
    }
    if (!_hasAcceptedUserAgreement) {
      // 读回来仍是「未同意」= 这次同意没落到存档里（不可写 / 写失败）。
      // 本次会话照样放行：用户已经同意，不能把他关在死页面上；下次启动会
      // 重新问一次，那才是与存档一致的诚实结果。
      _hasAcceptedUserAgreement = true;
      _acceptedPolicyVersion = SettingsRepository.currentPolicyVersion;
      _dataCollectionEnabled = dataCollection;
      notifyListeners();
    }
  }

  @override
  Future<void> pickScheduleBackground() async {
    final bytes = await selectScheduleBackgroundImage();
    if (bytes == null) return;
    await setScheduleBackgroundBytes(bytes);
  }

  @override
  Future<Uint8List?> selectScheduleBackgroundImage() =>
      _images.pickBackground();

  @override
  Future<String?> selectScheduleBackgroundVideo() =>
      _images.pickBackgroundVideo();

  @override
  Future<void> setScheduleBackgroundBytes(Uint8List? bytes) async {
    final previousVideoPath = _scheduleBackgroundVideoPath;
    _scheduleBackgroundBytes = bytes;
    _scheduleBackgroundVideoPath = null;
    _scheduleBackgroundTransform = BackgroundImageTransform.identity;
    notifyListeners();
    if (previousVideoPath != null) {
      await deleteStoredBackgroundVideo(previousVideoPath);
    }
    final prefs = await _storage.open();
    await prefs.remove(_scheduleBackgroundVideoPathKey);
    if (bytes == null) {
      await prefs.remove(_scheduleBackgroundKey);
      await prefs.remove(_scheduleBackgroundTransformKey);
    } else {
      await prefs.setString(_scheduleBackgroundKey, base64Encode(bytes));
      await prefs.setString(
        _scheduleBackgroundTransformKey,
        _scheduleBackgroundTransform.encode(),
      );
    }
  }

  @override
  Future<void> setScheduleBackgroundVideoPath(String? path) async {
    final normalized = path?.trim();
    final nextPath = normalized == null || normalized.isEmpty
        ? null
        : normalized;
    final previousPath = _scheduleBackgroundVideoPath;
    _scheduleBackgroundVideoPath = nextPath;
    _scheduleBackgroundBytes = null;
    _scheduleBackgroundTransform = BackgroundImageTransform.identity;
    notifyListeners();
    if (previousPath != null && previousPath != nextPath) {
      await deleteStoredBackgroundVideo(previousPath);
    }
    final prefs = await _storage.open();
    await prefs.remove(_scheduleBackgroundKey);
    await prefs.remove(_scheduleBackgroundTransformKey);
    if (nextPath == null) {
      await prefs.remove(_scheduleBackgroundVideoPathKey);
    } else {
      await prefs.setString(_scheduleBackgroundVideoPathKey, nextPath);
    }
  }

  @override
  Future<void> setScheduleBackgroundTransform(
    BackgroundImageTransform value,
  ) async {
    _scheduleBackgroundTransform = value.normalized();
    notifyListeners();
    final prefs = await _storage.open();
    await prefs.setString(
      _scheduleBackgroundTransformKey,
      _scheduleBackgroundTransform.encode(),
    );
  }

  static const _themeModeKey = 'is_dark_theme';
  static const _themeModeValueKey = 'theme_mode';
  static const _themeSeedColorKey = 'theme_seed_color';

  static bool _validThemeSeedColor(int value) =>
      value >= 0xFF000000 && value <= 0xFFFFFFFF;

  @override
  Future<void> setThemeSeedColor(int? value) async {
    if (value != null && !_validThemeSeedColor(value)) {
      throw ArgumentError.value(value, 'value', '主题色必须是不透明 ARGB 色值');
    }
    final prefs = await _storage.open();
    final saved = value == null
        ? await prefs.remove(_themeSeedColorKey)
        : await prefs.setString(_themeSeedColorKey, '$value');
    if (!saved) throw StateError('主题色保存失败');
    _themeSeedColor = value;
    notifyListeners();
  }

  static const _floatingSnackBarKey = 'snackbar_floating';
  static const _showSyncReadyNoticeKey = 'sync_ready_notice_enabled';
  static const _showSemesterDateMissingNoticeKey =
      'semester_date_missing_notice_enabled';
  static const _desktopGuideDismissedKey = 'desktop_guide_dismissed';
  static const _examScoreCarouselDismissedKey =
      'exam_score_carousel_dismissed';
  static const _desktopNavCollapsedKey = 'desktop_nav_collapsed';
  static const _courseNotificationEnabledKey =
      'course_live_notification_enabled';
  static const _courseReminderLeadMinutesKey = 'course_reminder_lead_minutes';
  static const _courseNearEndNotificationEnabledKey =
      'course_near_end_notification_enabled';

  /// 周次变化提醒（「下周课表变化」）。
  static const _weekChangeReminderEnabledKey = 'week_change_reminder_enabled';
  static const _weekChangeBaselineKey = 'week_change_baseline';
  static const _weekChangeSystemNotificationKey =
      'week_change_system_notification';

  /// 桌面小组件倒计时样式与自定义格式。原生 `WidgetConfigStore` 读取时
  /// 实际键名带 `flutter.` 前缀。
  static const _widgetCountdownStyleKey = 'widget_countdown_style';
  static const _widgetCountdownFormatKey = 'widget_countdown_format';

  /// 研讨室密码：混淆后存储，与教务密码互不影响。
  static const _studyRoomPasswordKey = 'study_room_password';

  /// 「设备时间异常」提示条上次弹出的日期（`yyyy-MM-dd`）。键名会被单测钉住。
  static const _clockSkewPromptedOnKey = 'clock_skew_prompted_on';
  static const _courseQueryViewHintShownKey = 'course_query_view_hint_shown';

  /// 合法的主题模式值。
  static const _themeModeValues = {'light', 'dark', 'system'};

  /// 是否已同意《使用协议与隐私政策》。**公开**的原因同
  /// [backgroundSyncEnabledKey]：后台任务在没有界面的 isolate 里，未同意协议
  /// 时不应替用户发出任何教务请求。
  static const userAgreementAcceptedKey = 'user_agreement_accepted';
  static const _scheduleBackgroundKey = 'schedule_background_base64';
  static const _scheduleBackgroundVideoPathKey =
      'schedule_background_video_path';
  static const _scheduleBackgroundOpacityKey = 'schedule_background_opacity';
  static const _scheduleBackgroundTransformKey =
      'schedule_background_transform';

  /// 重叠课程详情面板的上下顺序存档（公开：单测按键名直接读写存档，避免
  /// 字面量散落；将来做备份 / 清理也按同一口径定位它）。
  static const courseOverlapOrdersKey = 'course_overlap_orders';

  static const _semesterStartDateKey = 'semester_start_date';
  static const _freeClassroomCampusKey = 'free_classrooms_campus';
  static const _freeClassroomBuildingKey = 'free_classrooms_building';
  static const _showSectionStartTimeKey = 'show_section_start_time';
  static const _showSectionEndTimeKey = 'show_section_end_time';
  static const _showCardSectionRangeKey = 'show_card_section_range';
  static const _showGridVerticalLinesKey = 'show_grid_vertical_lines';
  static const _showGridHorizontalLinesKey = 'show_grid_horizontal_lines';
  static const _overlapOffsetEnabledKey = 'overlap_offset_enabled';
  static const _showNowIndicatorKey = 'show_now_indicator';
  static const _nowIndicatorFillKey = 'now_indicator_fill';
  static const _todayColumnStyleKey = 'today_column_style';
  static const _todayColumnTintKey = 'today_column_tint';
  static const _progressFillStyleKey = 'progress_fill_style';
  static const _todayColumnEdgeKey = 'today_column_edge';
  static const _scheduleRowHeightModeKey = 'schedule_row_height_mode';
  static const _scheduleRowHeightScaleKey = 'schedule_row_height_scale';
  static const _scheduleBreakBandDisplayKey = 'schedule_break_band_display';
  static const _scheduleBreakBandHeightKey = 'schedule_break_band_height';
  static const _scheduleBreakBandTintKey = 'schedule_break_band_tint';
  static const _appCenterLayoutKey = 'app_center_layout';
  static const _appCenterFavoritesKey = 'app_center_favorites';
  static const _desktopSidebarAppsKey = 'desktop_sidebar_app_ids';
  static const _navBarStyleKey = 'nav_bar_style';
  static const _contentUnderNavBarKey = 'content_under_nav_bar';
  static const _scheduleExtraScrollKey = 'schedule_extra_scroll';
  static const _scheduleAgendaButtonVisibleKey =
      'schedule_agenda_button_visible';
  static const _scheduleAgendaButtonRightKey = 'schedule_agenda_button_right';
  static const _scheduleAgendaButtonBottomKey = 'schedule_agenda_button_bottom';
  static const _showNoteStarKey = 'show_note_star';
  static const _courseColorSchemeKey = 'course_color_scheme';
  static const _customCourseColorSetsKey = 'course_color_sets';
  static const courseColorOverridesKey = 'course_color_overrides';
  static const _collaborationNoticeDismissedKey =
      'collaboration_notice_dismissed';
  static const _visiblePeerIdsKey = 'visible_peer_ids';
  static const _showAllScoreRecordsKey = 'score_show_all_records';
  static const _hideJiangyinInScheduleKey = 'hide_jiangyin_in_schedule';
  static const _showStudentNameInScheduleKey = 'show_student_name_in_schedule';
  static const _scheduleMinimalHeaderEnabledKey =
      'schedule_minimal_header_enabled';
  static const _networkChannelKey = 'network_channel';
  static const _showBuildingHintInDetailKey = 'show_building_hint_in_detail';
  static const _halfWidthBracketsInScheduleKey =
      'half_width_brackets_in_schedule';
  static const _useCourseAbbreviationsKey = 'use_course_abbreviations';
  static const _syncScheduleOnLaunchKey = 'schedule_sync_on_launch';
  static const _scheduleSyncIntervalKey = 'schedule_sync_interval';
  static const _lastScheduleSyncAtKey = 'schedule_last_sync_at';
  static const _receiveBetaUpdatesKey = 'receive_beta_updates';

  /// 数据收集授权（遥测的唯一开关）。**刻意公开**（无 `_` 前缀）：单测按键名
  /// 直接断言存档，避免字面量在测试里散落；将来做备份 / 清理也按同一口径定位它。
  static const dataCollectionEnabledKey = 'data_collection_enabled';

  /// 「后台定期检查考试」开关。**刻意公开**：后台任务跑在没有界面的 isolate
  /// 里，那时拿不到仓库实例，只能按键名直接读一次这个 bool 来决定要不要继续。
  static const backgroundExamCheckEnabledKey = 'background_sync_exam_enabled';

  /// 「后台定期检查成绩」开关（公开的原因同上）。出分提醒相对打扰，因此与
  /// 考试分开控制，互不影响。
  static const backgroundScoreCheckEnabledKey = 'background_sync_score_enabled';

  /// 旧版「后台检查」总开关：只作为一次性迁移的输入，新代码不再写它。
  static const _legacyBackgroundSyncEnabledKey = 'background_sync_enabled';

  /// 「新考试  弹窗提醒」开关（公开：后台任务也要读它，见通知那一步）。
  static const examAlertPopupEnabledKey = 'alert_exam_popup_enabled';

  /// 「新考试  系统通知」开关（公开的原因同上：后台 isolate 里直接读）。
  static const examAlertNotificationEnabledKey =
      'alert_exam_notification_enabled';

  /// 考前提醒总开关（公开：原生小组件侧在后台直接读这个键）。
  static const examReminderEnabledKey = 'exam_reminder_enabled';

  /// 考前提前天数（公开的原因同上）。存字符串，0 表示不提前。
  static const examReminderDaysBeforeKey = 'exam_reminder_days_before';

  /// 合法的提前天数。
  static const examReminderDayOptions = <int>[0, 1, 2, 3, 7];

  /// 存档里读到的提前天数：只认 [examReminderDayOptions] 里的值，其它按 1 天。
  static int examReminderDaysFallback(String? raw) {
    final value = int.tryParse(raw ?? '');
    return examReminderDayOptions.contains(value) ? value! : 1;
  }

  /// 「新成绩  弹窗提醒」开关。
  static const scoreAlertPopupEnabledKey = 'alert_score_popup_enabled';

  /// 「新成绩  系统通知」开关。
  static const scoreAlertNotificationEnabledKey =
      'alert_score_notification_enabled';

  /// 旧版「提醒方式」的两个全局开关（考试与成绩共用）：只作为新键缺失时的
  /// 兜底，保证老用户升级后不会被悄悄重置成默认值。
  static const _legacyAlertPopupEnabledKey = 'alert_popup_enabled';
  static const _legacyAlertNotificationEnabledKey =
      'alert_notification_enabled';

  /// 已同意政策的版本号（以字符串存档：PreferencesService 只有 String/Bool/Double）。
  static const _userAgreementVersionKey = 'user_agreement_version';

  String? _lastFreeClassroomCampus;
  String? _lastFreeClassroomBuilding;
  @override
  Future<void> toggleTheme() async {
    // 登录页快捷按钮：在浅色 / 暗色间来回；「跟随系统」时视为当前浅色，
    // 点一下进入暗色。
    await setThemeMode(_themeMode == 'dark' ? 'light' : 'dark');
  }

  @override
  Future<void> setThemeMode(String value) async {
    if (!_themeModeValues.contains(value)) return;
    if (_themeMode == value) return;
    _themeMode = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_themeModeValueKey, value);
  }

  @override
  Future<void> setFloatingSnackBar(bool value) async {
    if (_floatingSnackBar == value) return;
    _floatingSnackBar = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_floatingSnackBarKey, value);
  }

  @override
  Future<void> setShowSyncReadyNotice(bool value) async {
    if (_showSyncReadyNotice == value) return;
    _showSyncReadyNotice = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showSyncReadyNoticeKey, value);
  }

  @override
  Future<void> setShowSemesterDateMissingNotice(bool value) async {
    if (_showSemesterDateMissingNotice == value) return;
    _showSemesterDateMissingNotice = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showSemesterDateMissingNoticeKey, value);
  }

  @override
  Future<void> setDesktopGuideDismissed(bool value) async {
    if (_desktopGuideDismissed == value) return;
    _desktopGuideDismissed = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_desktopGuideDismissedKey, value);
  }

  @override
  Future<void> setExamScoreCarouselDismissed(bool value) async {
    if (_examScoreCarouselDismissed == value) return;
    _examScoreCarouselDismissed = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_examScoreCarouselDismissedKey, value);
  }

  @override
  Future<void> setDesktopNavCollapsed(bool value) async {
    if (_desktopNavCollapsed == value) return;
    _desktopNavCollapsed = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_desktopNavCollapsedKey, value);
  }

  @override
  Future<void> setCourseNotificationEnabled(bool value) async {
    if (_courseNotificationEnabled == value) return;
    _courseNotificationEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_courseNotificationEnabledKey, value);
  }

  @override
  Future<void> setCourseReminderLeadMinutes(int value) async {
    final normalized = value.clamp(10, 60).toInt();
    if (_courseReminderLeadMinutes == normalized) return;
    _courseReminderLeadMinutes = normalized;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_courseReminderLeadMinutesKey, '$normalized');
  }

  @override
  Future<void> setCourseNearEndNotificationEnabled(bool value) async {
    if (_courseNearEndNotificationEnabled == value) return;
    _courseNearEndNotificationEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_courseNearEndNotificationEnabledKey, value);
  }

  @override
  Future<void> setWeekChangeReminderEnabled(bool value) async {
    if (_weekChangeReminderEnabled == value) return;
    _weekChangeReminderEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_weekChangeReminderEnabledKey, value);
  }

  @override
  Future<void> setWeekChangeBaseline(CourseWeekBaseline value) async {
    if (_weekChangeBaseline == value) return;
    _weekChangeBaseline = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_weekChangeBaselineKey, value.storageValue);
  }

  @override
  Future<void> setWeekChangeSystemNotification(bool value) async {
    if (_weekChangeSystemNotification == value) return;
    _weekChangeSystemNotification = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_weekChangeSystemNotificationKey, value);
  }

  @override
  Future<void> setWidgetCountdownStyle(WidgetCountdownStyle value) async {
    if (_widgetCountdownStyle == value) return;
    _widgetCountdownStyle = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_widgetCountdownStyleKey, value.storageValue);
  }

  @override
  Future<void> setWidgetCountdownFormat(String value) async {
    final normalized = _normalizeCountdownFormat(value);
    if (_widgetCountdownFormat == normalized) return;
    _widgetCountdownFormat = normalized;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_widgetCountdownFormatKey, normalized);
  }

  /// 格式串必须含 `%s`，否则 `Chronometer` 会显示成一个不动的固定文本。
  /// 用户忘了写占位符时补在末尾，空串回退到默认模板。
  static String _normalizeCountdownFormat(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return WidgetCountdownStyle.defaultCustomFormat;
    return text.contains('%s') ? text : '$text %s';
  }

  @override
  Future<void> setStudyRoomPassword(String? value) async {
    // null 与空串是两种状态：null=没记录过（下次要提示输入），
    // 空串=用户确认密码就是空的（馆方初始密码如此），不能混为一谈。
    if (_studyRoomPassword == value) return;
    _studyRoomPassword = value;
    notifyListeners();

    final prefs = await _storage.open();
    if (value == null) {
      await prefs.remove(_studyRoomPasswordKey);
    } else {
      await prefs.setString(_studyRoomPasswordKey, obfuscateCredential(value));
    }
  }

  @override
  bool shouldPromptClockSkew(DateTime now) =>
      _clockSkewPromptedOn != _dayKey(now);

  @override
  Future<void> markClockSkewPrompted(DateTime now) async {
    final day = _dayKey(now);
    if (_clockSkewPromptedOn == day) return;
    _clockSkewPromptedOn = day;
    // 不 notifyListeners：没有任何界面依赖这条记录，为"今天弹过了"这笔记账
    // 去重建整个设置页不值得。
    final prefs = await _storage.open();
    await prefs.setString(_clockSkewPromptedOnKey, day);
  }

  /// 日历日 key（`yyyy-MM-dd`），用来判断"是不是同一天"。
  ///
  /// 只按日期比较、不比较时刻：用户想要的"每天最多一次"是"今天别再烦我"，
  /// 而不是"距上次满 24 小时"。
  static String _dayKey(DateTime day) {
    final month = day.month.toString().padLeft(2, '0');
    final date = day.day.toString().padLeft(2, '0');
    return '${day.year}-$month-$date';
  }

  @override
  Future<void> setCourseQueryViewHintShown(bool value) async {
    if (_courseQueryViewHintShown == value) return;
    _courseQueryViewHintShown = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_courseQueryViewHintShownKey, value);
  }

  @override
  Future<void> clearScheduleBackground() async {
    final videoPath = _scheduleBackgroundVideoPath;
    _scheduleBackgroundBytes = null;
    _scheduleBackgroundVideoPath = null;
    _scheduleBackgroundTransform = BackgroundImageTransform.identity;
    notifyListeners();

    if (videoPath != null) {
      await deleteStoredBackgroundVideo(videoPath);
    }
    final prefs = await _storage.open();
    await prefs.remove(_scheduleBackgroundKey);
    await prefs.remove(_scheduleBackgroundVideoPathKey);
    await prefs.remove(_scheduleBackgroundTransformKey);
  }

  @override
  Future<void> setScheduleBackgroundOpacity(double value) async {
    _scheduleBackgroundOpacity = value.clamp(0.0, 1.0).toDouble();
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setDouble(
      _scheduleBackgroundOpacityKey,
      _scheduleBackgroundOpacity,
    );
  }

  @override
  Future<void> setSemesterStartDate(DateTime date) async {
    if (_demoSession?.active ?? false) {
      _demoSession!.setSemesterStartDate(date);
      notifyListeners();
      return;
    }
    _semesterStartDate = DateTime(date.year, date.month, date.day);
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(
      _semesterStartDateKey,
      _encodeDate(_semesterStartDate!),
    );
  }

  @override
  Future<void> clearSemesterStartDate() async {
    if (_demoSession?.active ?? false) {
      _demoSession!.clearSemesterStartDate();
      notifyListeners();
      return;
    }
    _semesterStartDate = null;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.remove(_semesterStartDateKey);
  }

  static const _startRuleAckKey = 'semester_start_rule_ack';

  @override
  Future<bool> hasStartRuleAck(String term) async {
    if (term.isEmpty) return false;
    final prefs = await _storage.open();
    final raw = prefs.getString(_startRuleAckKey);
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded[term] == true;
    } catch (_) {
      // 存档损坏等价于没确认过：最坏结果只是多弹一次规则提示。
      return false;
    }
  }

  @override
  Future<void> ackStartRule(String term) async {
    if (term.isEmpty) return;
    final prefs = await _storage.open();
    final acks = <String, Object?>{};
    final raw = prefs.getString(_startRuleAckKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            acks[entry.key.toString()] = entry.value;
          }
        }
      } catch (_) {
        // 与读取同一条原则：坏了就从零开始记。
      }
    }
    acks[term] = true;
    await prefs.setString(_startRuleAckKey, jsonEncode(acks));
  }

  @override
  Future<void> setShowSectionStartTime(bool value) async {
    if (_showSectionStartTime == value) return;
    _showSectionStartTime = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showSectionStartTimeKey, value);
  }

  @override
  Future<void> setShowSectionEndTime(bool value) async {
    if (_showSectionEndTime == value) return;
    _showSectionEndTime = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showSectionEndTimeKey, value);
  }

  @override
  Future<void> setShowCardSectionRange(bool value) async {
    if (_showCardSectionRange == value) return;
    _showCardSectionRange = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showCardSectionRangeKey, value);
  }

  @override
  Future<void> setShowGridVerticalLines(bool value) async {
    if (_showGridVerticalLines == value) return;
    _showGridVerticalLines = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showGridVerticalLinesKey, value);
  }

  @override
  Future<void> setShowGridHorizontalLines(bool value) async {
    if (_showGridHorizontalLines == value) return;
    _showGridHorizontalLines = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showGridHorizontalLinesKey, value);
  }

  @override
  Future<void> setOverlapOffsetEnabled(bool value) async {
    if (_overlapOffsetEnabled == value) return;
    _overlapOffsetEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_overlapOffsetEnabledKey, value);
  }

  @override
  Future<void> setScheduleRowHeightMode(ScheduleRowHeightMode value) async {
    if (_scheduleRowHeightMode == value) return;
    _scheduleRowHeightMode = value;
    // 均分要求「刚好一屏、不出滚动条」：内容必须停在导航栏上方，否则最后
    // 几节会被胶囊永久压住，而这时又没有滚动可以把它滑上来。已经是贴底样式
    // 或者本来就关着穿透时，这里什么也不用做（赋值是幂等的）。
    final forceAboveNavBar =
        value == ScheduleRowHeightMode.even && _contentUnderNavBar;
    if (forceAboveNavBar) {
      _contentUnderNavBar = false;
    }
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_scheduleRowHeightModeKey, value.storageValue);
    if (forceAboveNavBar) {
      await prefs.setBool(_contentUnderNavBarKey, false);
    }
  }

  @override
  Future<void> setScheduleRowHeightScale(double value) async {
    // 倍率来自滑杆，可能带浮点误差；先归一到合法区间再比较，
    // 免得"值没变"也写一遍存档。
    final normalized = ScheduleRowHeightScale.clampValue(value);
    if ((_scheduleRowHeightScale - normalized).abs() < 0.001) return;
    _scheduleRowHeightScale = normalized;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setDouble(_scheduleRowHeightScaleKey, normalized);
  }

  @override
  Future<void> setScheduleBreakBandDisplay(
    ScheduleBreakBandDisplay value,
  ) async {
    if (_scheduleBreakBandDisplay == value) return;
    _scheduleBreakBandDisplay = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_scheduleBreakBandDisplayKey, value.storageValue);
  }

  @override
  Future<void> setScheduleBreakBandHeight(double value) async {
    // 滑杆可能带浮点误差：先归一到合法区间与步进，再判断有没有真的变，
    // 免得"值没变"也写一遍存档。
    final normalized = ScheduleBreakBandMetrics.clampEmptyUnits(value);
    if ((_scheduleBreakBandHeight - normalized).abs() < 0.001) return;
    _scheduleBreakBandHeight = normalized;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setDouble(_scheduleBreakBandHeightKey, normalized);
  }

  @override
  Future<void> setScheduleBreakBandTint(bool value) async {
    if (_scheduleBreakBandTint == value) return;
    _scheduleBreakBandTint = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_scheduleBreakBandTintKey, value);
  }

  @override
  Future<void> setNavBarStyle(NavBarStyle value) async {
    if (_navBarStyle == value) return;
    _navBarStyle = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_navBarStyleKey, value.storageValue);
  }

  @override
  Future<void> setContentUnderNavBar(bool value) async {
    if (_contentUnderNavBar == value) return;
    _contentUnderNavBar = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_contentUnderNavBarKey, value);
  }

  @override
  Future<void> setScheduleExtraScroll(bool value) async {
    if (_scheduleExtraScroll == value) return;
    _scheduleExtraScroll = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_scheduleExtraScrollKey, value);
  }

  @override
  Future<void> setScheduleAgendaButtonVisible(bool value) async {
    if (_scheduleAgendaButtonVisible == value) return;
    _scheduleAgendaButtonVisible = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_scheduleAgendaButtonVisibleKey, value);
  }

  @override
  Future<void> setScheduleAgendaButtonPosition(
    double right,
    double bottom,
  ) async {
    _scheduleAgendaButtonRight = right;
    _scheduleAgendaButtonBottom = bottom;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setDouble(_scheduleAgendaButtonRightKey, right);
    await prefs.setDouble(_scheduleAgendaButtonBottomKey, bottom);
  }

  @override
  Future<void> setShowNowIndicator(bool value) async {
    if (_showNowIndicator == value) return;
    _showNowIndicator = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showNowIndicatorKey, value);
  }

  @override
  Future<void> setTodayColumnTint(bool value) async {
    if (_todayColumnTint == value) return;
    _todayColumnTint = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_todayColumnTintKey, value);
  }

  @override
  Future<void> setProgressFillStyle(String value) async {
    if (!_progressFillStyleValues.contains(value)) return;
    if (_progressFillStyle == value) return;
    _progressFillStyle = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_progressFillStyleKey, value);
  }

  @override
  Future<void> setTodayColumnEdge(String value) async {
    if (!_todayColumnEdgeValues.contains(value)) return;
    if (_todayColumnEdge == value) return;
    _todayColumnEdge = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_todayColumnEdgeKey, value);
  }

  @override
  Future<void> setShowNoteStar(bool value) async {
    if (_showNoteStar == value) return;
    _showNoteStar = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showNoteStarKey, value);
  }

  @override
  Future<void> setCourseColorSetId(String value) async {
    final id = value.trim();
    if (id.isEmpty || _courseColorSetId == id) return;
    // 只接受真实存在的集合，避免存档里留下指向已删除集合的悬空 id。
    final exists = courseColorSets.any((set) => set.id == id);
    if (!exists) return;
    _courseColorSetId = id;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_courseColorSchemeKey, id);
  }

  @override
  Future<void> saveCustomCourseColorSet(CourseColorSet set) async {
    if (!set.isValid || set.builtIn) return;
    final next = <CourseColorSet>[
      for (final item in _customCourseColorSets)
        if (item.id != set.id) item,
      set,
    ];
    _customCourseColorSets = List.unmodifiable(next);
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(
      _customCourseColorSetsKey,
      jsonEncode([for (final item in next) item.toJson()]),
    );
  }

  @override
  Future<void> deleteCustomCourseColorSet(String id) async {
    final target = id.trim();
    if (target.isEmpty) return;
    final next = [
      for (final item in _customCourseColorSets)
        if (item.id != target) item,
    ];
    if (next.length == _customCourseColorSets.length) return;
    _customCourseColorSets = List.unmodifiable(next);
    // 删掉的正好是当前选中的集合：回落到默认，不留悬空引用。
    final resetSelection = _courseColorSetId == target;
    if (resetSelection) _courseColorSetId = defaultCourseColorSetId;
    notifyListeners();

    final prefs = await _storage.open();
    if (next.isEmpty) {
      await prefs.remove(_customCourseColorSetsKey);
    } else {
      await prefs.setString(
        _customCourseColorSetsKey,
        jsonEncode([for (final item in next) item.toJson()]),
      );
    }
    if (resetSelection) {
      await prefs.setString(_courseColorSchemeKey, defaultCourseColorSetId);
    }
  }

  @override
  Future<void> setCourseColorOverrideAt({
    required String identity,
    required CourseColorScope scope,
    int? colorValue,
    int? week,
    int? dayIndex,
    int? startSection,
  }) async {
    final String key;
    try {
      key = courseColorOverrideKey(
        identity: identity,
        scope: scope,
        week: week,
        dayIndex: dayIndex,
        startSection: startSection,
      );
    } on ArgumentError {
      return;
    }
    final next = Map<String, int>.of(_courseColorOverrides);
    if (colorValue == null) {
      if (!next.containsKey(key)) return;
      next.remove(key);
    } else {
      if (next[key] == colorValue) return;
      next[key] = colorValue;
    }
    _courseColorOverrides = Map.unmodifiable(next);
    notifyListeners();

    final prefs = await _storage.open();
    if (next.isEmpty) {
      await prefs.remove(courseColorOverridesKey);
      return;
    }
    await prefs.setString(courseColorOverridesKey, jsonEncode(next));
  }

  @override
  Future<void> clearCourseColorOverrides(String identity) async {
    final keys = courseColorOverrideKeysFor(_courseColorOverrides, identity);
    if (keys.isEmpty) return;
    final next = Map<String, int>.of(_courseColorOverrides);
    for (final key in keys) {
      next.remove(key);
    }
    _courseColorOverrides = Map.unmodifiable(next);
    notifyListeners();

    final prefs = await _storage.open();
    if (next.isEmpty) {
      await prefs.remove(courseColorOverridesKey);
      return;
    }
    await prefs.setString(courseColorOverridesKey, jsonEncode(next));
  }

  @override
  Future<void> setCourseColorOverride(String identity, int? colorValue) {
    return setCourseColorOverrideAt(
      identity: identity,
      scope: CourseColorScope.course,
      colorValue: colorValue,
    );
  }

  @override
  Future<void> setCollaborationNoticeDismissed(bool value) async {
    if (_collaborationNoticeDismissed == value) return;
    _collaborationNoticeDismissed = value;
    notifyListeners();
    final prefs = await _storage.open();
    await prefs.setBool(_collaborationNoticeDismissedKey, value);
  }

  @override
  Future<void> setVisiblePeerIds(List<String> ids) async {
    final cleaned = <String>[];
    final seen = <String>{};
    for (final raw in ids) {
      final id = raw.trim();
      if (id.isNotEmpty && seen.add(id)) cleaned.add(id);
    }
    if (listEquals(_visiblePeerIds, cleaned)) return;
    _visiblePeerIds = List.unmodifiable(cleaned);
    notifyListeners();
    final prefs = await _storage.open();
    if (cleaned.isEmpty) {
      await prefs.remove(_visiblePeerIdsKey);
      return;
    }
    await prefs.setString(_visiblePeerIdsKey, jsonEncode(cleaned));
  }

  static List<String> _decodeIdList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return List.unmodifiable([
        for (final item in decoded)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ]);
    } catch (_) {
      return const [];
    }
  }

  static List<CourseColorSet> _decodeCourseColorSets(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final sets = <CourseColorSet>[];
      final seen = <String>{};
      for (final item in decoded) {
        final set = CourseColorSet.fromJson(item);
        if (set == null || !seen.add(set.id)) continue;
        // 内置集合的 id 属于保留命名空间，自建集合撞上了就跳过。
        if (builtInCourseColorSets.any((builtIn) => builtIn.id == set.id)) {
          continue;
        }
        sets.add(set);
      }
      return List.unmodifiable(sets);
    } catch (_) {
      return const [];
    }
  }

  static Map<String, int> _decodeCourseColorOverrides(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final values = <String, int>{
        for (final item in decoded.entries)
          if (item.key.toString().trim().isNotEmpty && item.value is num)
            item.key.toString(): (item.value as num).toInt(),
      };
      // 旧版只有「这门课」一级、键是裸身份键，这里统一升级成 `c|身份键`。
      return Map.unmodifiable(migrateLegacyCourseColorOverrides(values));
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<void> setShowAllScoreRecords(bool value) async {
    if (_showAllScoreRecords == value) return;
    _showAllScoreRecords = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showAllScoreRecordsKey, value);
  }

  @override
  Future<void> setHideJiangyinInSchedule(bool value) async {
    if (_hideJiangyinInSchedule == value) return;
    _hideJiangyinInSchedule = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_hideJiangyinInScheduleKey, value);
  }

  @override
  Future<void> setShowStudentNameInSchedule(bool value) async {
    if (_showStudentNameInSchedule == value) return;
    _showStudentNameInSchedule = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showStudentNameInScheduleKey, value);
  }

  @override
  Future<void> setScheduleMinimalHeaderEnabled(bool value) async {
    if (_scheduleMinimalHeaderEnabled == value) return;
    _scheduleMinimalHeaderEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_scheduleMinimalHeaderEnabledKey, value);
  }

  @override
  Future<void> setNetworkChannel(NetworkChannel value) async {
    if (_networkChannel == value) return;
    _networkChannel = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_networkChannelKey, value.storageValue);
  }

  @override
  Future<void> setShowBuildingHintInDetail(bool value) async {
    if (_showBuildingHintInDetail == value) return;
    _showBuildingHintInDetail = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showBuildingHintInDetailKey, value);
  }

  @override
  Future<void> setHalfWidthBracketsInSchedule(bool value) async {
    if (_halfWidthBracketsInSchedule == value) return;
    _halfWidthBracketsInSchedule = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_halfWidthBracketsInScheduleKey, value);
  }

  @override
  Future<void> setUseCourseAbbreviations(bool value) async {
    if (_useCourseAbbreviations == value) return;
    _useCourseAbbreviations = value;
    notifyListeners();
    final prefs = await _storage.open();
    await prefs.setBool(_useCourseAbbreviationsKey, value);
  }

  @override
  Future<void> saveCourseOverlapOrder(
    String groupKey,
    List<String> order,
  ) async {
    if (groupKey.isEmpty || order.isEmpty) return;
    _courseOverlapOrders = {
      ..._courseOverlapOrders,
      groupKey: List<String>.unmodifiable(order),
    };
    // 不 notifyListeners：面板已经把顺序拿到手了，没有别的界面依赖这份存档，
    // 为它重建整棵设置相关的子树不值得。
    final prefs = await _storage.open();
    await prefs.setString(
      courseOverlapOrdersKey,
      jsonEncode(_courseOverlapOrders),
    );
  }

  /// 读回顺序存档；空/损坏一律当作「没有排过顺序」（最坏结果只是回到默认序）。
  ///
  /// 只接受 `Map<String, List<String>>` 这一种形状，其余条目静默丢弃：老版本
  /// 没有这个键，手改存档或写入中断的半个 JSON 都不该让课表本身出问题。
  static Map<String, List<String>> _decodeCourseOverlapOrders(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, List<String>>{};
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is! List) continue;
        final order = <String>[
          for (final item in value)
            if ((item?.toString() ?? '').isNotEmpty) item.toString(),
        ];
        if (order.isEmpty) continue;
        result[entry.key.toString()] = List<String>.unmodifiable(order);
      }
      return result;
    } catch (_) {
      // 与「开学日期规则确认」同一条原则：坏了就从零开始记。
      return const {};
    }
  }

  @override
  Future<void> setSyncScheduleOnLaunch(bool value) async {
    if (_syncScheduleOnLaunch == value) return;
    _syncScheduleOnLaunch = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_syncScheduleOnLaunchKey, value);
  }

  @override
  Future<void> setScheduleSyncInterval(ScheduleSyncInterval value) async {
    if (_scheduleSyncInterval == value) return;
    _scheduleSyncInterval = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_scheduleSyncIntervalKey, value.storageValue);
  }

  @override
  Future<void> markScheduleSynced(DateTime time) async {
    _lastScheduleSyncAt = time;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_lastScheduleSyncAtKey, time.toIso8601String());
  }

  @override
  Future<void> setReceiveBetaUpdates(bool value) async {
    if (_receiveBetaUpdates == value) return;
    _receiveBetaUpdates = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_receiveBetaUpdatesKey, value);
  }

  @override
  Future<void> setDataCollectionEnabled(bool value) async {
    if (_dataCollectionEnabled == value) return;
    _dataCollectionEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(dataCollectionEnabledKey, value);
  }

  @override
  Future<void> setBackgroundExamCheckEnabled(bool value) async {
    if (_backgroundExamCheckEnabled == value) return;
    _backgroundExamCheckEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(backgroundExamCheckEnabledKey, value);
  }

  @override
  Future<void> setBackgroundScoreCheckEnabled(bool value) async {
    if (_backgroundScoreCheckEnabled == value) return;
    _backgroundScoreCheckEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(backgroundScoreCheckEnabledKey, value);
  }

  @override
  Future<void> setExamAlertPopupEnabled(bool value) async {
    if (_examAlertPopupEnabled == value) return;
    _examAlertPopupEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(examAlertPopupEnabledKey, value);
  }

  @override
  Future<void> setExamAlertNotificationEnabled(bool value) async {
    if (_examAlertNotificationEnabled == value) return;
    _examAlertNotificationEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(examAlertNotificationEnabledKey, value);
  }

  @override
  Future<void> setExamReminderEnabled(bool value) async {
    if (_examReminderEnabled == value) return;
    _examReminderEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(examReminderEnabledKey, value);
  }

  @override
  Future<void> setExamReminderDaysBefore(int value) async {
    final normalized = examReminderDayOptions.contains(value) ? value : 1;
    if (_examReminderDaysBefore == normalized) return;
    _examReminderDaysBefore = normalized;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(examReminderDaysBeforeKey, '$normalized');
  }

  @override
  Future<void> setScoreAlertPopupEnabled(bool value) async {
    if (_scoreAlertPopupEnabled == value) return;
    _scoreAlertPopupEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(scoreAlertPopupEnabledKey, value);
  }

  @override
  Future<void> setScoreAlertNotificationEnabled(bool value) async {
    if (_scoreAlertNotificationEnabled == value) return;
    _scoreAlertNotificationEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(scoreAlertNotificationEnabledKey, value);
  }

  @override
  Future<void> setAppCenterLayout(AppCenterLayout value) async {
    if (_appCenterLayout == value) return;
    _appCenterLayout = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_appCenterLayoutKey, value.storageValue);
  }

  @override
  Future<void> setAppCenterFavorites(List<String> value) async {
    final normalized = _normalizeAppCenterFavorites(value);
    if (listEquals(_appCenterFavorites, normalized)) return;
    _appCenterFavorites = normalized;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_appCenterFavoritesKey, jsonEncode(normalized));
  }

  /// 去空、去重、截到上限。顺序保留：后加入的排在最后。
  static List<String> _normalizeAppCenterFavorites(List<String> raw) {
    final result = <String>[];
    for (final rawId in raw) {
      final id = rawId.trim();
      if (id.isEmpty || result.contains(id)) continue;
      if (result.length >= SettingsRepository.maxAppCenterFavorites) break;
      result.add(id);
    }
    return result;
  }

  /// 解码「常用」列表。
  ///
  /// 存 JSON 字符串而不用 `setStringList`：Android 端的字符串列表在历史上
  /// 会带出 Java 序列化的脏数据，导致 `getAll()` 整体抛异常（见
  /// `docs/SharedPreferences单元素列表故障分析.md`）。这里的坏数据只当作
  /// 「没有收藏」处理，不影响其它设置。
  static List<String> _decodeAppCenterFavorites(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return _normalizeAppCenterFavorites([
        for (final item in decoded)
          if (item is String) item,
      ]);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> setDesktopSidebarAppIds(List<String> value) async {
    final normalized = _normalizeDesktopSidebarAppIds(value);
    if (listEquals(_desktopSidebarAppIds, normalized)) return;
    _desktopSidebarAppIds = normalized;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_desktopSidebarAppsKey, jsonEncode(normalized));
  }

  /// 去空、去重、截到侧栏上限。顺序保留：后加入的排在最后。
  static List<String> _normalizeDesktopSidebarAppIds(List<String> raw) {
    final result = <String>[];
    for (final rawId in raw) {
      final id = rawId.trim();
      if (id.isEmpty || result.contains(id)) continue;
      if (result.length >= SettingsRepository.maxDesktopSidebarApps) break;
      result.add(id);
    }
    return result;
  }

  /// 解码侧栏应用列表；与「常用」同样存 JSON 字符串，坏数据当作空列表。
  static List<String> _decodeDesktopSidebarAppIds(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return _normalizeDesktopSidebarAppIds([
        for (final item in decoded)
          if (item is String) item,
      ]);
    } catch (_) {
      return const [];
    }
  }

  DateTime? _decodeDate(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
    if (match == null) {
      return null;
    }
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) {
      return null;
    }
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  String _encodeDate(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '${value.year}-$month-$day';
  }

  // -------------------------------------------------------------------------
  // 宿舍电费（江阴校区）
  // -------------------------------------------------------------------------

  static const _jiangyinDormRoomKey =
      SettingsRepository.jiangyinDormRoomStorageKey;
  static const _dormEnergyMemoKey = SettingsRepository.dormEnergyMemoStorageKey;
  static const _dormEnergyMemosKey =
      SettingsRepository.dormEnergyMemosStorageKey;
  static const _dormEnergyPersonalPicksKey =
      SettingsRepository.dormEnergyPersonalPicksStorageKey;
  static const _dormEnergySlotsKey =
      SettingsRepository.dormEnergySlotsStorageKey;
  static const _nanjingDormKnownKey =
      SettingsRepository.nanjingDormKnownStorageKey;

  /// 当前宿舍电费归属的学号存储键；不存在表示尚未归属，仍读写全局旧键。
  static const _dormEnergyAccountIdKey =
      SettingsRepository.dormEnergyAccountIdStorageKey;

  /// 按学号分档的电费字符串键；首次归属时逐个迁移。
  static const _dormEnergyBaseKeys = <String>[
    SettingsRepository.jiangyinDormRoomStorageKey,
    SettingsRepository.dormEnergyMemoStorageKey,
    SettingsRepository.dormEnergyMemosStorageKey,
    SettingsRepository.dormEnergyPersonalPicksStorageKey,
    SettingsRepository.dormEnergySlotsStorageKey,
  ];

  /// 按学号分档的电费布尔键；首次归属时逐个迁移。
  static const _dormEnergyBoolBaseKeys = <String>[
    SettingsRepository.nanjingDormKnownStorageKey,
  ];

  /// 解个人页显示选择：只保留去重后的前两间；坏数据当作空。
  static List<String> _decodeDormEnergyPicks(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return const [];
    try {
      final decoded = jsonDecode(text);
      if (decoded is! List) return const [];
      final picks = <String>[];
      for (final item in decoded) {
        final value = item?.toString().trim() ?? '';
        if (value.isEmpty) continue;
        if (picks.contains(value)) continue;
        picks.add(value);
        if (picks.length >= SettingsRepository.maxDormEnergyPersonalPicks) {
          break;
        }
      }
      return List<String>.unmodifiable(picks);
    } on FormatException {
      return const [];
    }
  }

  @override
  List<String> get dormEnergyPersonalPicks => _dormEnergyPersonalPicks;

  @override
  bool get dormEnergyPersonalPicksSet => _dormEnergyPersonalPicksSet;

  @override
  DormEnergySlots get dormEnergySlots => _dormEnergySlots;

  @override
  Future<void> setDormEnergySlots(DormEnergySlots slots) async {
    if (slots.encode() == _dormEnergySlots.encode()) return;
    final prefs = await _storage.open();
    final encoded = slots.encode();
    final saved = slots.isEmpty
        ? await prefs.remove(_dormKey(_dormEnergySlotsKey))
        : await prefs.setString(_dormKey(_dormEnergySlotsKey), encoded);
    if (!saved) throw StateError('电费宿舍选择保存失败');
    _dormEnergySlots = slots;
    notifyListeners();
  }

  @override
  Future<void> setDormEnergyPersonalPicks(List<String> picks) async {
    final next = <String>[];
    for (final item in picks) {
      final value = item.trim();
      if (value.isEmpty || next.contains(value)) continue;
      next.add(value);
      if (next.length >= SettingsRepository.maxDormEnergyPersonalPicks) break;
    }
    if (_sameList(_dormEnergyPersonalPicks, next) &&
        _dormEnergyPersonalPicksSet) {
      return;
    }
    final prefs = await _storage.open();
    // 空列表也要写入 `[]`：保留「用户显式清空所有显示」与「从没设置过」的区别。
    final saved = await prefs.setString(
      _dormKey(_dormEnergyPersonalPicksKey),
      jsonEncode(next),
    );
    if (!saved) throw StateError('个人页电费显示设置保存失败');
    _dormEnergyPersonalPicks = List<String>.unmodifiable(next);
    _dormEnergyPersonalPicksSet = true;
    notifyListeners();
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  String? get jiangyinDormRoom => _jiangyinDormRoom;

  @override
  Future<void> setJiangyinDormRoom(String? value) async {
    final normalized = value?.trim() ?? '';
    if ((_jiangyinDormRoom ?? '') == normalized) return;
    final prefs = await _storage.open();
    final saved = normalized.isEmpty
        ? await prefs.remove(_dormKey(_jiangyinDormRoomKey))
        : await prefs.setString(_dormKey(_jiangyinDormRoomKey), normalized);
    if (!saved) throw StateError('宿舍号保存失败');
    _jiangyinDormRoom = normalized.isEmpty ? null : normalized;
    notifyListeners();
  }

  @override
  bool get nanjingDormKnown => _nanjingDormKnown;

  @override
  Future<void> setNanjingDormKnown(bool value) async {
    if (_nanjingDormKnown == value) return;
    final prefs = await _storage.open();
    final saved = value
        ? await prefs.setBool(_dormKey(_nanjingDormKnownKey), true)
        : await prefs.remove(_dormKey(_nanjingDormKnownKey));
    if (!saved) throw StateError('南京宿舍电费状态保存失败');
    _nanjingDormKnown = value;
    notifyListeners();
  }

  @override
  List<DormEnergyMemo> get dormEnergyMemos => _dormEnergyMemos;

  @override
  Future<void> setDormEnergyMemos(List<DormEnergyMemo> value) async {
    final list = List<DormEnergyMemo>.unmodifiable(value);
    final encoded = list.isEmpty ? '' : DormEnergyMemo.encodeList(list);
    final currentEncoded = _dormEnergyMemos.isEmpty
        ? ''
        : DormEnergyMemo.encodeList(_dormEnergyMemos);
    if (currentEncoded == encoded) return;
    final prefs = await _storage.open();
    final saved = encoded.isEmpty
        ? await prefs.remove(_dormKey(_dormEnergyMemosKey))
        : await prefs.setString(_dormKey(_dormEnergyMemosKey), encoded);
    if (!saved) throw StateError('宿舍电费摘要保存失败');
    // 新键生效后清掉旧版单条存档，避免两套数据长期并存。
    await prefs.remove(_dormKey(_dormEnergyMemoKey));
    _dormEnergyMemos = list;
    notifyListeners();
  }

  @override
  Future<void> upsertDormEnergyMemo(DormEnergyMemo memo) =>
      setDormEnergyMemos(DormEnergyMemo.upsert(_dormEnergyMemos, memo));

  @override
  Future<void> removeDormEnergyMemo(String identity) async {
    final removed = <DormEnergyMemo>[
      for (final memo in _dormEnergyMemos)
        if (memo.storageIdentity == identity || memo.roomIdentity == identity)
          memo,
    ];
    await setDormEnergyMemos([
      for (final memo in _dormEnergyMemos)
        if (memo.storageIdentity != identity && memo.roomIdentity != identity)
          memo,
    ]);
    if (removed.isEmpty || _dormEnergyPersonalPicks.isEmpty) return;
    final removedIds = {
      for (final memo in removed) ...[memo.storageIdentity, memo.roomIdentity],
    };
    final next = [
      for (final pick in _dormEnergyPersonalPicks)
        if (!removedIds.contains(pick)) pick,
    ];
    if (next.length != _dormEnergyPersonalPicks.length) {
      await setDormEnergyPersonalPicks(next);
    }
  }

  @override
  Future<void> reloadDormEnergyMemo() async {
    final prefs = await _storage.open();
    final next =
        DormEnergyMemo.listFromJsonString(
          prefs.getString(_dormKey(_dormEnergyMemosKey)),
        ) ??
        DormEnergyMemo.listFromJsonString(
          prefs.getString(_dormKey(_dormEnergyMemoKey)),
        ) ??
        const <DormEnergyMemo>[];
    final nextPicksRaw = prefs.getString(_dormKey(_dormEnergyPersonalPicksKey));
    final nextPicks = _decodeDormEnergyPicks(nextPicksRaw);
    final nextPicksSet = nextPicksRaw != null;
    final nextSlots = DormEnergySlots.fromJsonString(
      prefs.getString(_dormKey(_dormEnergySlotsKey)),
    );
    final nextEncoded = next.isEmpty ? '' : DormEnergyMemo.encodeList(next);
    final currentEncoded = _dormEnergyMemos.isEmpty
        ? ''
        : DormEnergyMemo.encodeList(_dormEnergyMemos);
    final picksChanged =
        !_sameList(nextPicks, _dormEnergyPersonalPicks) ||
        nextPicksSet != _dormEnergyPersonalPicksSet;
    final slotsChanged = nextSlots.encode() != _dormEnergySlots.encode();
    if (nextEncoded == currentEncoded && !picksChanged && !slotsChanged) return;
    _dormEnergyMemos = List<DormEnergyMemo>.unmodifiable(next);
    _dormEnergyPersonalPicks = List<String>.unmodifiable(nextPicks);
    _dormEnergyPersonalPicksSet = nextPicksSet;
    _dormEnergySlots = nextSlots;
    notifyListeners();
  }

  @override
  String get dormEnergyAccountId => _dormEnergyAccountId;

  @override
  Future<void> useDormEnergyAccount(String studentId) async {
    final next = studentId.trim();
    if (next.isEmpty) return;
    // 演示态不读写任何真实账号的电费分档：只用内存里的空状态与 `demo` 分档。
    // 退出演示并重新登录真实账号时会再按真实学号载入。
    if (_demoSession?.active ?? false) {
      if (_dormEnergyDemoMode) return;
      _dormEnergyDemoMode = true;
      _clearDormEnergyState();
      notifyListeners();
      return;
    }
    if (!_dormEnergyDemoMode && next == _dormEnergyAccountId) return;
    _dormEnergyDemoMode = false;
    final prefs = await _storage.open();
    // 首次归属：把旧版全局键里的绑定一次性迁到该学号名下并删除全局键，
    // 之后再切到别的学号就不会再读到这份数据。
    if (_dormEnergyAccountId.isEmpty) {
      for (final base in _dormEnergyBaseKeys) {
        final legacy = prefs.getString(base);
        if (legacy == null) continue;
        final scoped = SettingsRepository.dormEnergyAccountKey(base, next);
        if (prefs.getString(scoped) == null) {
          await prefs.setString(scoped, legacy);
        }
        await prefs.remove(base);
      }
      for (final base in _dormEnergyBoolBaseKeys) {
        final legacy = prefs.getBool(base);
        if (legacy == null) continue;
        final scoped = SettingsRepository.dormEnergyAccountKey(base, next);
        if (prefs.getBool(scoped) == null) {
          await prefs.setBool(scoped, legacy);
        }
        await prefs.remove(base);
      }
    }
    // 换号或首次归属：只读目标学号自己的分档，上个学号的数据留在各自分档里。
    _dormEnergyAccountId = next;
    await prefs.setString(_dormEnergyAccountIdKey, next);
    await _loadDormEnergyForAccount(prefs);
    notifyListeners();
  }

  void _clearDormEnergyState() {
    _jiangyinDormRoom = null;
    _dormEnergyMemos = const [];
    _dormEnergyPersonalPicks = const [];
    _dormEnergyPersonalPicksSet = false;
    _dormEnergySlots = const DormEnergySlots();
    _nanjingDormKnown = false;
  }

  Future<void> _loadDormEnergyForAccount(PreferencesService prefs) async {
    final dormRoom =
        prefs.getString(_dormKey(_jiangyinDormRoomKey))?.trim() ?? '';
    _jiangyinDormRoom = dormRoom.isEmpty ? null : dormRoom;
    _dormEnergyMemos =
        DormEnergyMemo.listFromJsonString(
          prefs.getString(_dormKey(_dormEnergyMemosKey)),
        ) ??
        DormEnergyMemo.listFromJsonString(
          prefs.getString(_dormKey(_dormEnergyMemoKey)),
        ) ??
        const [];
    final picksRaw = prefs.getString(_dormKey(_dormEnergyPersonalPicksKey));
    _dormEnergyPersonalPicks = _decodeDormEnergyPicks(picksRaw);
    _dormEnergyPersonalPicksSet = picksRaw != null;
    _dormEnergySlots = DormEnergySlots.fromJsonString(
      prefs.getString(_dormKey(_dormEnergySlotsKey)),
    );
    _nanjingDormKnown =
        prefs.getBool(_dormKey(_nanjingDormKnownKey)) ?? false;
  }
}
