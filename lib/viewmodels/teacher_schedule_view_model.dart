import 'dart:async';

import 'package:flutter/material.dart';

import '../data/course_color_palette.dart';
import '../models/course_block_data.dart';
import '../models/course_location_entry.dart';
import '../models/teacher_course_entry.dart';
import '../models/teacher_ref.dart';
import '../repositories/account_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/teacher_schedule_repository.dart';
import 'view_model.dart';

/// 教师课表查询（蹭课查询）的页面状态。
///
/// 两个入口共用同一份页面状态：
/// - 按教师：名单在本地，点选教师后**一次 GET** 拉该教师本学期全部课程；
/// - 按课程名：一次 POST 拿到命中课程所有班次的上课位置 / 教师 / 周次。
///
/// 未登录或研究生账号一律不发请求：这些接口都需要已登录的本科教务会话。
class TeacherScheduleViewModel extends ViewModel {
  TeacherScheduleViewModel(
    this._account,
    this._schedule,
    this._settings,
    this._repository, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super([_account, _schedule, _settings, _repository]);

  final AccountRepository _account;
  final ScheduleRepository _schedule;
  final SettingsRepository _settings;
  final TeacherScheduleRepository _repository;
  final DateTime Function() _now;

  static const int _minCourseKeywordLength = 2;
  static const int _minWeek = 1;
  static const int _maxWeek = 25;

  // —— 教师入口 ——
  String teacherQuery = '';
  List<TeacherCourseEntry> teacherCourses = const [];
  TeacherRef? selectedTeacher;
  bool isLoadingTeacherCourses = false;
  String? teacherCoursesError;

  // —— 课程名入口 ——
  String courseNameQuery = '';
  String appliedCourseNameQuery = '';
  List<CourseLocationEntry> courseLocations = const [];
  bool isLoadingCourseLocations = false;
  String? courseLocationsError;

  /// null 表示展示全部周次；数值表示只看某一周。
  int? selectedWeek;

  /// 结果区是用「课表格子」还是列表展示。
  bool showScheduleGrid = true;

  int _teacherRequestVersion = 0;
  int _courseRequestVersion = 0;

  bool get isLoggedIn => _account.isLoggedIn;
  bool get isGraduateAccount => _account.isGraduateAccount;
  String? get semesterName => _schedule.semesterName;

  bool get hasDirectoryCache => _repository.hasCache;
  bool get isSyncingDirectory => _repository.isSyncing;
  String? get directoryFeedback => _repository.syncFeedback;
  bool get lastDirectorySyncSucceeded => _repository.lastSyncSucceeded;

  /// 名单不可用时的引导文案；可用时为 null。
  String? get directoryHint {
    if (isSyncingDirectory || hasDirectoryCache) return null;
    final feedback = directoryFeedback;
    if (feedback != null && !lastDirectorySyncSucceeded) return feedback;
    return '教师列表未同步，点此重试';
  }

  List<TeacherRef> get teacherResults =>
      _repository.searchTeachers(teacherQuery);

  /// 当前查看的课程名结果里共有几门课程（一门课可能占多个格子）。
  int get courseLocationCount {
    final names = <String>{};
    for (final entry in visibleCourseLocations) {
      names.add(entry.courseName);
    }
    return names.length;
  }

  /// 按当前周次过滤后的教师课程结果。
  List<TeacherCourseEntry> get visibleTeacherCourses {
    return teacherCourses
        .where((entry) => _inSelectedWeek(entry.activeWeeks))
        .toList();
  }

  /// 按当前周次过滤后的课程名查询结果。
  List<CourseLocationEntry> get visibleCourseLocations {
    return courseLocations
        .where((entry) => _inSelectedWeek(entry.activeWeeks))
        .toList();
  }

  /// 周次未知（教务没给）时不过滤：把它藏起来等于凭空少一门课。
  bool _inSelectedWeek(List<int> weeks) {
    final week = selectedWeek;
    if (week == null || weeks.isEmpty) return true;
    return weeks.contains(week);
  }

  /// 当前周（由开学日期推算）；没有开学日期时返回 null。
  int? get currentWeek {
    final startDate = _settings.semesterStartDate;
    if (startDate == null) return null;
    final today = _now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    );
    final dayOffset = normalizedToday.difference(normalizedStart).inDays;
    return (dayOffset ~/ 7 + 1).clamp(_minWeek, _maxWeek).toInt();
  }

  /// 进入页面时的准备：默认定位到当前周，并在没有名单时自动补拉一次。
  void prepare() {
    selectedWeek ??= currentWeek;
    unawaited(_repository.syncIfMissing());
  }

  /// 用户主动同步名单：回显结果由 [directoryFeedback] 提供。
  Future<void> syncDirectory() async {
    if (!isLoggedIn) {
      return;
    }
    await _repository.syncDirectory();
  }

  void updateTeacherQuery(String value) {
    teacherQuery = value;
    notifyListeners();
  }

  void clearTeacherQuery() {
    if (teacherQuery.isEmpty) return;
    teacherQuery = '';
    notifyListeners();
  }

  void updateCourseNameQuery(String value) {
    courseNameQuery = value;
    notifyListeners();
  }

  /// 关键词太短时不发请求：当前不带任何筛选，`kc` 为空会让服务端返回全校
  /// 全部课程。接入筛选后应改成「关键词与筛选不能同时为空」。
  bool get canSearchCourseLocations =>
      courseNameQuery.trim().length >= _minCourseKeywordLength;

  void selectWeek(int? week) {
    selectedWeek = week;
    notifyListeners();
  }

  void toggleResultView() {
    showScheduleGrid = !showScheduleGrid;
    notifyListeners();
  }

  void clearSelection() {
    selectedTeacher = null;
    teacherCourses = const [];
    teacherCoursesError = null;
    isLoadingTeacherCourses = false;
    notifyListeners();
  }

  void clearCourseLocations() {
    appliedCourseNameQuery = '';
    courseLocations = const [];
    courseLocationsError = null;
    notifyListeners();
  }

  /// 拉取某教师本学期课表：一次 GET，结果全部留在本地状态里。
  Future<void> loadTeacherCourses(TeacherRef teacher) async {
    ++_teacherRequestVersion;
    selectedTeacher = teacher;
    teacherCourses = const [];
    teacherCoursesError = null;

    final blocked = _blockReason();
    if (blocked != null) {
      isLoadingTeacherCourses = false;
      teacherCoursesError = blocked;
      notifyListeners();
      return;
    }
    final semester = semesterName?.trim() ?? '';
    if (semester.isEmpty) {
      isLoadingTeacherCourses = false;
      teacherCoursesError = '当前学期信息缺失，请先同步课表';
      notifyListeners();
      return;
    }

    final requestVersion = _teacherRequestVersion;
    isLoadingTeacherCourses = true;
    notifyListeners();

    try {
      final entries = await _repository.fetchTeacherSchedule(
        semesterName: semester,
        teacherId: teacher.id,
      );
      if (isDisposed || requestVersion != _teacherRequestVersion) return;
      teacherCourses = entries;
      isLoadingTeacherCourses = false;
      notifyListeners();
    } catch (error) {
      if (isDisposed || requestVersion != _teacherRequestVersion) return;
      isLoadingTeacherCourses = false;
      teacherCourses = const [];
      teacherCoursesError = error.toString().replaceFirst('Exception: ', '');
      notifyListeners();
    }
  }

  /// 按课程名关键词查询上课位置 / 教师 / 周次。
  Future<void> searchCourseLocations() async {
    ++_courseRequestVersion;
    appliedCourseNameQuery = courseNameQuery.trim();
    courseLocations = const [];
    courseLocationsError = null;

    final blocked = _blockReason();
    if (blocked != null) {
      isLoadingCourseLocations = false;
      courseLocationsError = blocked;
      notifyListeners();
      return;
    }
    if (!canSearchCourseLocations) {
      isLoadingCourseLocations = false;
      courseLocationsError =
          '课程名关键词至少 $_minCourseKeywordLength 个字，请填写得更具体一些';
      notifyListeners();
      return;
    }
    final semester = semesterName?.trim() ?? '';
    if (semester.isEmpty) {
      isLoadingCourseLocations = false;
      courseLocationsError = '当前学期信息缺失，请先同步课表';
      notifyListeners();
      return;
    }

    final requestVersion = _courseRequestVersion;
    isLoadingCourseLocations = true;
    notifyListeners();

    try {
      final entries = await _repository.fetchCourseLocations(
        semesterName: semester,
        keyword: appliedCourseNameQuery,
      );
      if (isDisposed || requestVersion != _courseRequestVersion) return;
      courseLocations = entries;
      isLoadingCourseLocations = false;
      notifyListeners();
    } catch (error) {
      if (isDisposed || requestVersion != _courseRequestVersion) return;
      isLoadingCourseLocations = false;
      courseLocations = const [];
      courseLocationsError = error.toString().replaceFirst('Exception: ', '');
      notifyListeners();
    }
  }

  /// 页面级的拦截提示（未登录 / 研究生账号）；可以查询时为 null。
  String? get blockedHint => _blockReason();

  /// 本地名单里的教师总数，用于同步结果回显。
  int get totalTeacherCount => _repository.teachers.length;

  /// 未登录 / 研究生账号的统一拦截理由；返回 null 表示可以发请求。
  String? _blockReason() {
    if (isGraduateAccount) {
      return '研究生暂不支持教师课表查询';
    }
    if (!isLoggedIn) {
      return '请先登录教务系统';
    }
    return null;
  }

  // —— 展示层派生数据 ——

  /// 教师课程 → 课表格子。
  List<CourseBlockData> blocksOfTeacherCourses(
    List<TeacherCourseEntry> entries,
  ) {
    final assignments = <String, Color>{};
    final usedColorValues = <int>{};
    final blocks = <CourseBlockData>[];
    for (final entry in entries) {
      for (final slot in entry.slots) {
        blocks.add(
          CourseBlockData(
            title: entry.displayName,
            location: entry.displayLocation,
            teacher: entry.teacher,
            courseCode: entry.courseCode,
            dayIndex: slot.dayIndex,
            startSection: slot.startSection,
            sectionCount: slot.sectionCount,
            color: allocateCourseColor(
              entry.courseName,
              assignedColors: assignments,
              usedColorValues: usedColorValues,
            ),
            activeWeeks: entry.activeWeeks,
          ),
        );
      }
    }
    return blocks;
  }

  /// 课程名查询结果 → 课表格子。
  List<CourseBlockData> blocksOfCourseLocations(
    List<CourseLocationEntry> entries,
  ) {
    final assignments = <String, Color>{};
    final usedColorValues = <int>{};
    return [
      for (final entry in entries)
        CourseBlockData(
          title: entry.courseName,
          location: entry.hasLocation ? entry.location : '地点未安排',
          teacher: entry.teacher,
          dayIndex: entry.dayIndex,
          startSection: entry.startSection,
          sectionCount: entry.sectionCount,
          color: allocateCourseColor(
            entry.courseName,
            assignedColors: assignments,
            usedColorValues: usedColorValues,
          ),
          activeWeeks: entry.activeWeeks,
        ),
    ];
  }

  // —— 蹭课比对（本地计算，零额外请求） ——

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
    for (final course in _schedule.scheduleCourses) {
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
