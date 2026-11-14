import 'package:flutter/foundation.dart';

import '../models/course_category_catalog.dart';
import '../models/course_block_data.dart';
import '../repositories/account_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/settings_repository.dart';
import 'view_model.dart';

/// 结果按「与我本人课表是否冲突」筛选。
///
/// 文案与列表条目右上角的角标用同一批词，避免两处说法不一致。
enum CourseConflictFilter {
  /// 不筛，全部显示。
  all('全部'),

  /// 只看能蹭的（与本人课表不冲突）。
  auditable('可蹭'),

  /// 只看冲突的。
  conflicting('冲突');

  const CourseConflictFilter(this.label);

  final String label;
}

/// 按 [filter] 判断一条结果该不该留下。
///
/// [conflicting] 为 null 表示**判断不了**（例如教务压根没给上课时间，或周次
/// 对不上）：这种结果在两种筛选下都保留——把它藏起来等于凭空少一门课，
/// 与「周次未知时不过滤」同一个原则。
bool conflictFilterAccepts(CourseConflictFilter filter, bool? conflicting) {
  switch (filter) {
    case CourseConflictFilter.all:
      return true;
    case CourseConflictFilter.auditable:
      return conflicting != true;
    case CourseConflictFilter.conflicting:
      return conflicting != false;
  }
}

/// 「别人的课」两类查询共用的部分。
///
/// 按教师与按课程名是两个独立入口、两个独立页面、两个独立 ViewModel，
/// 但有几件事问的是同一个问题，放这里避免两边各写一份、日后慢慢跑偏：
/// - 周次筛选与结果视图偏好（列表 / 课表格子）；
/// - 与学生本人课表的冲突比对（「这个时段我有没有课」）；
/// - 未登录 / 研究生账号的统一拦截理由。
abstract class CourseQueryViewModel extends ViewModel {
  CourseQueryViewModel(
    this.account,
    this.schedule,
    this.settings, {
    DateTime Function()? now,
  }) : now = now ?? DateTime.now,
       super([account, schedule, settings]);

  final AccountRepository account;
  final ScheduleRepository schedule;
  final SettingsRepository settings;
  final DateTime Function() now;

  static const int minWeek = 1;
  static const int maxWeek = 25;

  /// null 表示展示全部周次；数值表示只看某一周。
  int? selectedWeek;

  /// 结果区是用「课表格子」还是列表展示。
  bool showScheduleGrid = true;

  /// 结果按冲突情况筛选；默认不筛。
  CourseConflictFilter conflictFilter = CourseConflictFilter.all;

  bool get isLoggedIn => account.isLoggedIn;
  bool get isGraduateAccount => account.isGraduateAccount;
  String? get semesterName => schedule.semesterName;

  /// 按课程名从本人课表补课程号与学分。
  ///
  /// 教师课表和按课程名课表接口本身不保证返回这些字段；同名对应多个编号或
  /// 学分时不猜，保留空值交给详情页的课程库链接继续按课程名匹配。
  ({String courseCode, String credit}) localCourseInfo(String courseName) {
    return courseInfoByName(schedule.scheduleCourses, courseName);
  }

  /// 当前周（由开学日期推算）；没有开学日期时返回 null。
  int? get currentWeek {
    final startDate = settings.semesterStartDate;
    if (startDate == null) return null;
    final today = now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    );
    final dayOffset = normalizedToday.difference(normalizedStart).inDays;
    return (dayOffset ~/ 7 + 1).clamp(minWeek, maxWeek).toInt();
  }

  /// 进入页面时的准备：默认定位到当前周。
  ///
  /// 子类可以覆盖后追加自己的准备工作（如按教师页顺带补拉教师名单）。
  /// 由页面在 initState 里调用，因此是公开的。
  void prepare() {
    selectedWeek ??= currentWeek;
  }

  void selectWeek(int? week) {
    selectedWeek = week;
    notifyListeners();
  }

  /// 是否正在高亮「列表 / 课表」切换按钮（首次使用的引导）。
  ///
  /// 由 [maybeStartViewSwitchHint] 打开，用户自己点过按钮或超时后关闭。
  bool viewSwitchHintVisible = false;

  /// 进入结果时调用：**首次使用才引导一次**，之后永远不再出现。
  ///
  /// 引导要做两件事：给切换按钮套一圈高亮，以及**让按钮自己变化一次**——
  /// 光是一圈高亮，用户未必知道那是「切换列表 / 课表」的意思；界面真的变一下，
  /// 才看得懂这个按钮是干什么的。
  Future<void> maybeStartViewSwitchHint() async {
    if (settings.courseQueryViewHintShown) return;
    // 立刻记下：引导只该出现一次，哪怕用户马上退出、或这次请求失败也不再打扰。
    await settings.setCourseQueryViewHintShown(true);
    if (isDisposed) return;
    viewSwitchHintVisible = true;
    notifyListeners();

    // 停一下再变：刚进页面内容还在加载，立刻切换看不出效果。
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (isDisposed || !viewSwitchHintVisible) return;
    // 刻意不走 [toggleResultView]：那是"用户点的"入口，会把引导关掉。
    showScheduleGrid = !showScheduleGrid;
    notifyListeners();

    await Future<void>.delayed(const Duration(seconds: 6));
    if (isDisposed || !viewSwitchHintVisible) return;
    viewSwitchHintVisible = false;
    notifyListeners();
  }

  /// 用户自己点了切换按钮：引导到此为止，不用再高亮了。
  void dismissViewSwitchHint() {
    if (!viewSwitchHintVisible) return;
    viewSwitchHintVisible = false;
    notifyListeners();
  }

  void toggleResultView() {
    showScheduleGrid = !showScheduleGrid;
    dismissViewSwitchHint();
    notifyListeners();
  }

  void setConflictFilter(CourseConflictFilter value) {
    if (conflictFilter == value) return;
    conflictFilter = value;
    notifyListeners();
  }

  /// 按当前的 [conflictFilter] 判断一条结果该不该留下。
  @protected
  bool passesConflictFilter(bool? conflicting) =>
      conflictFilterAccepts(conflictFilter, conflicting);

  /// 这一格是否与本人课表冲突。
  @protected
  bool isConflicting({
    required int dayIndex,
    required int startSection,
    required int sectionCount,
    required List<int> weeks,
  }) {
    return conflictingOwnCourse(
          dayIndex: dayIndex,
          startSection: startSection,
          sectionCount: sectionCount,
          weeks: weeks,
        ) !=
        null;
  }

  /// 页面级的拦截提示（未登录 / 研究生账号）；可以查询时为 null。
  String? get blockedHint => blockReason();

  /// 不能查询的原因；返回 null 表示可以发请求。
  @protected
  String? blockReason();

  /// 周次未知（教务没给）时不过滤：把它藏起来等于凭空少一门课。
  @protected
  bool inSelectedWeek(List<int> weeks) {
    final week = selectedWeek;
    if (week == null || weeks.isEmpty) return true;
    return weeks.contains(week);
  }

  /// 与学生本人课表冲突的课程；为空表示当前时段可蹭。
  ///
  /// 判定保守：周次任何一方未知时按「可能冲突」处理——把别的课标成可蹭，
  /// 结果却是撞课，比多标一次冲突更糟。
  CourseBlockData? conflictingOwnCourse({
    required int dayIndex,
    required int startSection,
    required int sectionCount,
    required List<int> weeks,
  }) {
    final endSection = startSection + sectionCount;
    for (final course in schedule.scheduleCourses) {
      if (course.dayIndex != dayIndex) continue;
      if (course.startSection >= endSection) continue;
      if (startSection >= course.startSection + course.sectionCount) continue;
      if (!_weeksMayOverlap(weeks, course.activeWeeks)) continue;
      return course;
    }
    return null;
  }

  /// 周次是否可能相交；任一侧周次未知（教务没给，或解析只拿到单一周次）
  /// 一律认为可能相交。
  bool _weeksMayOverlap(List<int> left, List<int> right) {
    if (left.length < 2 || right.length < 2) return true;
    for (final week in left) {
      if (right.contains(week)) return true;
    }
    return false;
  }
}

/// 课程名 → 唯一课程号 / 学分；同名对应多个值时不做猜测。
({String courseCode, String credit}) courseInfoByName(
  Iterable<CourseBlockData> courses,
  String courseName,
) {
  final normalized = normalizeCourseName(courseName);
  if (normalized.isEmpty) {
    return (courseCode: '', credit: '');
  }
  final codes = <String>{};
  final credits = <String>{};
  for (final course in courses) {
    if (normalizeCourseName(course.title) != normalized) continue;
    final code = course.courseCode.trim();
    final credit = course.credit.trim();
    if (code.isNotEmpty) codes.add(code);
    if (credit.isNotEmpty) credits.add(credit);
  }
  return (
    courseCode: codes.length == 1 ? codes.single : '',
    credit: credits.length == 1 ? credits.single : '',
  );
}
