import 'view_model.dart';
import '../data/course_color_sets.dart';
import '../models/course_color_override.dart';
import '../models/schedule_row_height_mode.dart';
import '../models/schedule_break_band.dart';
import '../models/nav_bar_style.dart';
import '../models/app_center_layout.dart';
import '../repositories/settings_repository.dart';

class SettingsViewModel extends ViewModel {
  SettingsViewModel(this._settings) : super([_settings]);
  final SettingsRepository _settings;
  Future<void> Function() get clearSemesterStartDate =>
      _settings.clearSemesterStartDate;
  double get scheduleBackgroundOpacity => _settings.scheduleBackgroundOpacity;
  DateTime? get semesterStartDate => _settings.semesterStartDate;
  Future<void> Function(double) get setScheduleBackgroundOpacity =>
      _settings.setScheduleBackgroundOpacity;
  Future<void> Function(DateTime) get setSemesterStartDate =>
      _settings.setSemesterStartDate;
  bool get showSectionStartTime => _settings.showSectionStartTime;
  bool get showSectionEndTime => _settings.showSectionEndTime;
  bool get showCardSectionRange => _settings.showCardSectionRange;
  bool get showGridVerticalLines => _settings.showGridVerticalLines;
  bool get showGridHorizontalLines => _settings.showGridHorizontalLines;
  ScheduleRowHeightMode get scheduleRowHeightMode =>
      _settings.scheduleRowHeightMode;
  double get scheduleRowHeightScale => _settings.scheduleRowHeightScale;
  ScheduleBreakBandDisplay get scheduleBreakBandDisplay =>
      _settings.scheduleBreakBandDisplay;
  double get scheduleBreakBandHeight => _settings.scheduleBreakBandHeight;
  bool get scheduleBreakBandTint => _settings.scheduleBreakBandTint;
  Future<void> Function(ScheduleBreakBandDisplay)
  get setScheduleBreakBandDisplay => _settings.setScheduleBreakBandDisplay;
  Future<void> Function(double) get setScheduleBreakBandHeight =>
      _settings.setScheduleBreakBandHeight;
  Future<void> Function(bool) get setScheduleBreakBandTint =>
      _settings.setScheduleBreakBandTint;
  NavBarStyle get navBarStyle => _settings.navBarStyle;
  bool get contentUnderNavBar => _settings.contentUnderNavBar;
  Future<void> Function(NavBarStyle) get setNavBarStyle =>
      _settings.setNavBarStyle;
  Future<void> Function(bool) get setContentUnderNavBar =>
      _settings.setContentUnderNavBar;
  AppCenterLayout get appCenterLayout => _settings.appCenterLayout;
  Future<void> Function(AppCenterLayout) get setAppCenterLayout =>
      _settings.setAppCenterLayout;
  List<String> get appCenterFavorites => _settings.appCenterFavorites;
  Future<void> Function(List<String>) get setAppCenterFavorites =>
      _settings.setAppCenterFavorites;
  bool get scheduleExtraScroll => _settings.scheduleExtraScroll;
  Future<void> Function(bool) get setScheduleExtraScroll =>
      _settings.setScheduleExtraScroll;
  bool get scheduleAgendaButtonVisible => _settings.scheduleAgendaButtonVisible;
  double? get scheduleAgendaButtonRight => _settings.scheduleAgendaButtonRight;
  double? get scheduleAgendaButtonBottom =>
      _settings.scheduleAgendaButtonBottom;
  Future<void> Function(bool) get setScheduleAgendaButtonVisible =>
      _settings.setScheduleAgendaButtonVisible;
  Future<void> Function(double, double) get setScheduleAgendaButtonPosition =>
      _settings.setScheduleAgendaButtonPosition;
  Future<void> Function(ScheduleRowHeightMode) get setScheduleRowHeightMode =>
      _settings.setScheduleRowHeightMode;
  Future<void> Function(double) get setScheduleRowHeightScale =>
      _settings.setScheduleRowHeightScale;
  Future<void> Function(bool) get setShowGridVerticalLines =>
      _settings.setShowGridVerticalLines;
  Future<void> Function(bool) get setShowGridHorizontalLines =>
      _settings.setShowGridHorizontalLines;
  bool get overlapOffsetEnabled => _settings.overlapOffsetEnabled;
  bool get showNowIndicator => _settings.showNowIndicator;
  bool get todayColumnTint => _settings.todayColumnTint;
  String get progressFillStyle => _settings.progressFillStyle;
  String get todayColumnEdge => _settings.todayColumnEdge;
  bool get showNoteStar => _settings.showNoteStar;
  CourseColorSet get activeCourseColorSet => _settings.activeCourseColorSet;
  List<CourseColorSet> get courseColorSets => _settings.courseColorSets;
  Map<String, int> get courseColorOverrides => _settings.courseColorOverrides;

  /// 「课表协作」的实验性提示是否已被用户勾掉。
  bool get collaborationNoticeDismissed =>
      _settings.collaborationNoticeDismissed;
  Future<void> Function(bool) get setCollaborationNoticeDismissed =>
      _settings.setCollaborationNoticeDismissed;

  /// 主课表上叠加显示了哪些同学的课表。
  List<String> get visiblePeerIds => _settings.visiblePeerIds;
  Future<void> Function(List<String>) get setVisiblePeerIds =>
      _settings.setVisiblePeerIds;

  /// 成绩页展示方式：false = 按课程合并只显示最高分，true = 原样列出每条记录。
  bool get showAllScoreRecords => _settings.showAllScoreRecords;
  Future<void> Function(bool) get setShowAllScoreRecords =>
      _settings.setShowAllScoreRecords;
  bool get hideJiangyinInSchedule => _settings.hideJiangyinInSchedule;
  bool get showStudentNameInSchedule => _settings.showStudentNameInSchedule;
  Future<void> Function(bool) get setShowStudentNameInSchedule =>
      _settings.setShowStudentNameInSchedule;
  bool get scheduleMinimalHeaderEnabled =>
      _settings.scheduleMinimalHeaderEnabled;
  Future<void> Function(bool) get setScheduleMinimalHeaderEnabled =>
      _settings.setScheduleMinimalHeaderEnabled;
  bool get showBuildingHintInDetail => _settings.showBuildingHintInDetail;

  /// 重叠课程详情面板的上下顺序存档（组合指纹 → 课程身份键顺序）。
  Map<String, List<String>> get courseOverlapOrders =>
      _settings.courseOverlapOrders;

  /// 记下某个重叠组合的课程顺序（长按拖动排序后调用）。
  Future<void> Function(String, List<String>) get saveCourseOverlapOrder =>
      _settings.saveCourseOverlapOrder;

  bool get halfWidthBracketsInSchedule => _settings.halfWidthBracketsInSchedule;
  Future<void> Function(bool) get setHalfWidthBracketsInSchedule =>
      _settings.setHalfWidthBracketsInSchedule;
  bool get useCourseAbbreviations => _settings.useCourseAbbreviations;
  Future<void> Function(bool) get setUseCourseAbbreviations =>
      _settings.setUseCourseAbbreviations;
  Future<void> Function(bool) get setShowNoteStar => _settings.setShowNoteStar;
  Future<void> Function(String) get setCourseColorSetId =>
      _settings.setCourseColorSetId;

  /// 保存一套自建配色集（同 id 覆盖）。
  Future<void> Function(CourseColorSet) get saveCustomCourseColorSet =>
      _settings.saveCustomCourseColorSet;

  Future<void> Function(String) get deleteCustomCourseColorSet =>
      _settings.deleteCustomCourseColorSet;

  Future<void> Function(String, int?) get setCourseColorOverride =>
      _settings.setCourseColorOverride;

  /// 按作用域写入颜色；`null` 表示清除这一条。
  Future<void> setCourseColorOverrideAt({
    required String identity,
    required CourseColorScope scope,
    int? colorValue,
    int? week,
    int? dayIndex,
    int? startSection,
  }) {
    return _settings.setCourseColorOverrideAt(
      identity: identity,
      scope: scope,
      colorValue: colorValue,
      week: week,
      dayIndex: dayIndex,
      startSection: startSection,
    );
  }

  Future<void> Function(bool) get setHideJiangyinInSchedule =>
      _settings.setHideJiangyinInSchedule;
  Future<void> Function(bool) get setShowBuildingHintInDetail =>
      _settings.setShowBuildingHintInDetail;
  Future<void> Function(bool) get setShowSectionStartTime =>
      _settings.setShowSectionStartTime;
  Future<void> Function(bool) get setShowSectionEndTime =>
      _settings.setShowSectionEndTime;
  Future<void> Function(bool) get setShowCardSectionRange =>
      _settings.setShowCardSectionRange;
  Future<void> Function(bool) get setOverlapOffsetEnabled =>
      _settings.setOverlapOffsetEnabled;
  Future<void> Function(bool) get setShowNowIndicator =>
      _settings.setShowNowIndicator;
  Future<void> Function(bool) get setTodayColumnTint =>
      _settings.setTodayColumnTint;
  Future<void> Function(String) get setProgressFillStyle =>
      _settings.setProgressFillStyle;
  Future<void> Function(String) get setTodayColumnEdge =>
      _settings.setTodayColumnEdge;
  int? get themeSeedColor => _settings.themeSeedColor;
  Future<void> Function(int?) get setThemeSeedColor =>
      _settings.setThemeSeedColor;
  String get themeMode => _settings.themeMode;
  Future<void> Function(String) get setThemeMode => _settings.setThemeMode;
  bool get floatingSnackBar => _settings.floatingSnackBar;
  Future<void> Function(bool) get setFloatingSnackBar =>
      _settings.setFloatingSnackBar;

  /// 「课表与开学日期已就绪」提示是否显示（设置页开关与提示条上的
  /// 「不再提醒」共用这一个偏好）。
  bool get showSyncReadyNotice => _settings.showSyncReadyNotice;
  Future<void> Function(bool) get setShowSyncReadyNotice =>
      _settings.setShowSyncReadyNotice;

  /// 「教务处与云端都没有这个学期的开学日期」提示是否显示（设置页开关与
  /// 提示条上的「不再提示」共用这一个偏好）。
  bool get showSemesterDateMissingNotice =>
      _settings.showSemesterDateMissingNotice;
  Future<void> Function(bool) get setShowSemesterDateMissingNotice =>
      _settings.setShowSemesterDateMissingNotice;

  /// 桌面快捷操作引导卡是否收起。收起后应用中心不再显示，由用户自己决定，
  /// 不弹窗、不阻挡任何第一步操作。
  bool get desktopGuideDismissed => _settings.desktopGuideDismissed;
  Future<void> Function(bool) get setDesktopGuideDismissed =>
      _settings.setDesktopGuideDismissed;

  /// 应用中心顶部的「新增考试 / 新增成绩」轮播是否已被用户关闭。
  bool get examScoreCarouselDismissed => _settings.examScoreCarouselDismissed;
  Future<void> Function(bool) get setExamScoreCarouselDismissed =>
      _settings.setExamScoreCarouselDismissed;

  /// 桌面左侧导航是否折叠为仅图标。
  bool get desktopNavCollapsed => _settings.desktopNavCollapsed;
  Future<void> Function(bool) get setDesktopNavCollapsed =>
      _settings.setDesktopNavCollapsed;

  bool get courseNotificationEnabled => _settings.courseNotificationEnabled;
  Future<void> Function(bool) get setCourseNotificationEnabled =>
      _settings.setCourseNotificationEnabled;
  int get courseReminderLeadMinutes => _settings.courseReminderLeadMinutes;
  Future<void> Function(int) get setCourseReminderLeadMinutes =>
      _settings.setCourseReminderLeadMinutes;
  bool get courseNearEndNotificationEnabled =>
      _settings.courseNearEndNotificationEnabled;
  Future<void> Function(bool) get setCourseNearEndNotificationEnabled =>
      _settings.setCourseNearEndNotificationEnabled;

  WidgetCountdownStyle get widgetCountdownStyle =>
      _settings.widgetCountdownStyle;
  Future<void> Function(WidgetCountdownStyle) get setWidgetCountdownStyle =>
      _settings.setWidgetCountdownStyle;
  String get widgetCountdownFormat => _settings.widgetCountdownFormat;
  Future<void> Function(String) get setWidgetCountdownFormat =>
      _settings.setWidgetCountdownFormat;

  String? get studyRoomPassword => _settings.studyRoomPassword;
  Future<void> Function(String?) get setStudyRoomPassword =>
      _settings.setStudyRoomPassword;

  /// 「设备时间异常」提示条是否该弹（每天最多一次；[now] 传校准后的时间）。
  bool shouldPromptClockSkew(DateTime now) =>
      _settings.shouldPromptClockSkew(now);

  /// 记下"今天已经弹过时间异常提示条"。
  Future<void> Function(DateTime) get markClockSkewPrompted =>
      _settings.markClockSkewPrompted;

  /// 是否在每次启动时自动同步课表。
  bool get syncScheduleOnLaunch => _settings.syncScheduleOnLaunch;
  Future<void> Function(bool) get setSyncScheduleOnLaunch =>
      _settings.setSyncScheduleOnLaunch;

  /// 课表自动更新的最小间隔。
  ScheduleSyncInterval get scheduleSyncInterval =>
      _settings.scheduleSyncInterval;
  Future<void> Function(ScheduleSyncInterval) get setScheduleSyncInterval =>
      _settings.setScheduleSyncInterval;

  /// 最近一次课表同步成功的时间。
  DateTime? get lastScheduleSyncAt => _settings.lastScheduleSyncAt;

  /// 是否接收测试版更新（灰度）。
  bool get receiveBetaUpdates => _settings.receiveBetaUpdates;
  Future<void> Function(bool) get setReceiveBetaUpdates =>
      _settings.setReceiveBetaUpdates;

  /// 是否允许收集匿名使用数据（原生端 Clarity / Web 端百度统计与 Clarity；默认关闭）。
  bool get dataCollectionEnabled => _settings.dataCollectionEnabled;
  Future<void> Function(bool) get setDataCollectionEnabled =>
      _settings.setDataCollectionEnabled;

  /// 是否允许在后台定期检查**考试安排**（默认关闭，需用户明确打开）。
  bool get backgroundExamCheckEnabled => _settings.backgroundExamCheckEnabled;
  Future<void> Function(bool) get setBackgroundExamCheckEnabled =>
      _settings.setBackgroundExamCheckEnabled;

  /// 是否允许在后台定期检查**成绩**（默认关闭，需用户明确打开）。
  bool get backgroundScoreCheckEnabled => _settings.backgroundScoreCheckEnabled;
  Future<void> Function(bool) get setBackgroundScoreCheckEnabled =>
      _settings.setBackgroundScoreCheckEnabled;

  /// 发现新考试时，打开应用要不要弹窗提醒（默认开）。
  bool get examAlertPopupEnabled => _settings.examAlertPopupEnabled;
  Future<void> Function(bool) get setExamAlertPopupEnabled =>
      _settings.setExamAlertPopupEnabled;

  /// 发现新考试时，要不要发系统通知（默认开）。
  bool get examAlertNotificationEnabled =>
      _settings.examAlertNotificationEnabled;
  Future<void> Function(bool) get setExamAlertNotificationEnabled =>
      _settings.setExamAlertNotificationEnabled;

  /// 考前提醒总开关（默认开）：开考前 N 天与 60/30/15 分钟各提醒一次。
  bool get examReminderEnabled => _settings.examReminderEnabled;
  Future<void> Function(bool) get setExamReminderEnabled =>
      _settings.setExamReminderEnabled;

  /// 考前提前几天，0 表示不提前。
  int get examReminderDaysBefore => _settings.examReminderDaysBefore;
  Future<void> Function(int) get setExamReminderDaysBefore =>
      _settings.setExamReminderDaysBefore;

  /// 发现新成绩时，打开应用要不要弹窗提醒（默认开）。
  bool get scoreAlertPopupEnabled => _settings.scoreAlertPopupEnabled;
  Future<void> Function(bool) get setScoreAlertPopupEnabled =>
      _settings.setScoreAlertPopupEnabled;

  /// 发现新成绩时，要不要发系统通知（默认开）。
  bool get scoreAlertNotificationEnabled =>
      _settings.scoreAlertNotificationEnabled;
  Future<void> Function(bool) get setScoreAlertNotificationEnabled =>
      _settings.setScoreAlertNotificationEnabled;

  /// 用户已同意的政策版本（0 = 从未同意）。
  int get acceptedPolicyVersion => _settings.acceptedPolicyVersion;

  /// 是否需要展示政策弹窗（从未同意，或同意的版本低于当前版本）。
  bool get needsPolicyConsent => _settings.needsPolicyConsent;

  /// 记录一次政策同意（同时记录数据收集选择）。
  Future<void> Function({required bool dataCollection})
  get acceptCurrentPolicy => _settings.acceptCurrentPolicy;
}
