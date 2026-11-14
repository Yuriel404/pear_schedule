import 'dart:async';

import 'package:flutter/material.dart';

import '../data/course_color_palette.dart';
import '../models/course_block_data.dart';
import '../models/course_location_entry.dart';
import '../models/course_location_filter.dart';
import '../models/course_location_search_guard.dart';
import '../repositories/teacher_schedule_repository.dart';
import 'course_query_view_model.dart';

/// 「按课程名」查上课地点的页面状态。
///
/// 流程：输入课程名关键词（或在高级搜索里选院系 / 课程属性 / 周次 / 节次）→
/// **一次 POST** 拿到命中课程全部班次的上课位置 / 教师 / 周次。
///
/// 关键词与筛选至少要有一个，否则会退化成「把全校课程拉回来」（几千条）。
/// 与「按教师查课表」是两个独立入口，共用部分见 [CourseQueryViewModel]。
class CourseLocationViewModel extends CourseQueryViewModel {
  CourseLocationViewModel(
    super.account,
    super.schedule,
    super.settings,
    this._repository, {
    super.now,
  });

  final TeacherScheduleRepository _repository;

  // —— 关键词与结果 ——
  String courseNameQuery = '';
  String appliedCourseNameQuery = '';
  List<CourseLocationEntry> courseLocations = const [];
  bool isLoadingCourseLocations = false;
  String? courseLocationsError;

  /// 高级搜索的筛选条件（院系 / 课程属性 / 周次 / 节次）。
  ///
  /// 刻意**不持久化**：这是一次查询的临时限定，存下来下次沿用旧条件反而
  /// 查不到东西。
  CourseLocationFilters courseFilters = CourseLocationFilters.empty;

  /// 最近一次查询用的筛选条件，用于结果区回显「查的是什么」。
  CourseLocationFilters appliedCourseFilters = CourseLocationFilters.empty;

  CourseLocationFilterOptions _courseFilterOptions =
      CourseLocationFilterOptions.empty;
  bool isLoadingCourseFilterOptions = false;
  String? courseFilterOptionsError;

  int _courseRequestVersion = 0;

  /// 按当前周次与冲突筛选后的课程名查询结果。
  List<CourseLocationEntry> get visibleCourseLocations {
    return courseLocations.where((entry) {
      if (!inSelectedWeek(entry.activeWeeks)) return false;
      return passesConflictFilter(
        isConflicting(
          dayIndex: entry.dayIndex,
          startSection: entry.startSection,
          sectionCount: entry.sectionCount,
          weeks: entry.activeWeeks,
        ),
      );
    }).toList();
  }

  /// 当前查看的课程名结果里共有几门课程（一门课可能占多个格子）。
  int get courseLocationCount {
    final names = <String>{};
    for (final entry in visibleCourseLocations) {
      names.add(entry.courseName);
    }
    return names.length;
  }

  /// 查询范围的守卫：关键词和筛选**至少要有一个**。
  ///
  /// 规则只有一份，见 [CourseLocationSearchGuard]——界面与服务层共用它，
  /// 两处各写一份就是「按钮能点、请求却被拦」这类分叉的来源。
  bool get canSearchCourseLocations =>
      CourseLocationSearchGuard.blockerFor(courseNameQuery, courseFilters) ==
      null;

  /// 已启用的筛选条件数，用于高级搜索按钮上的角标。
  int get activeCourseFilterCount => courseFilters.activeCount;

  /// 当前筛选条件的一行行摘要（界面上做成可单独删除的标签）。
  List<CourseFilterSummary> get courseFilterSummaries =>
      courseFilters.summaries(_courseFilterOptions);

  /// 高级搜索的下拉选项是否可用（抓不到时界面退化成只提供周次 / 节次）。
  bool get hasCourseFilterOptions => !_courseFilterOptions.isEmpty;

  List<CourseFilterOption> get teachingDepartments =>
      _courseFilterOptions.teachingDepartments;

  List<CourseFilterOption> get offeringDepartments =>
      _courseFilterOptions.offeringDepartments;

  List<CourseFilterOption> get courseProperties =>
      _courseFilterOptions.courseProperties;

  /// 最近一次查询的条件摘要为空时的结果标题兜底。
  String get courseResultTitle {
    final keyword = appliedCourseNameQuery;
    if (keyword.isNotEmpty) return '「$keyword」的上课位置';
    final summaries = appliedCourseFilters.summaries(_courseFilterOptions);
    if (summaries.isEmpty) return '筛选结果';
    return summaries.map((summary) => summary.label).join(' · ');
  }

  void updateCourseNameQuery(String value) {
    courseNameQuery = value;
    notifyListeners();
  }

  /// 高级搜索的下拉选项：第一次展开时才请求教务，之后走服务层缓存。
  ///
  /// 失败不打扰用户——保留上一次拿到的选项（如果有），界面退化成
  /// 「只用关键词 + 周次 / 节次」也能查。
  Future<void> loadCourseFilterOptions({bool forceRefresh = false}) async {
    if (isLoadingCourseFilterOptions) return;
    if (!forceRefresh && hasCourseFilterOptions) return;
    final blocked = blockReason();
    if (blocked != null) {
      courseFilterOptionsError = blocked;
      notifyListeners();
      return;
    }
    isLoadingCourseFilterOptions = true;
    courseFilterOptionsError = null;
    notifyListeners();
    try {
      final options = await _repository.fetchCourseLocationFilterOptions(
        forceRefresh: forceRefresh,
      );
      if (isDisposed) return;
      _courseFilterOptions = options;
      // 选项换了之后，之前选的院系可能已经不在列表里：丢掉它，避免提交一个
      // 谁也看不懂的旧 value。
      courseFilters = _pruneUnknownValues(courseFilters, options);
      appliedCourseFilters = _pruneUnknownValues(appliedCourseFilters, options);
      isLoadingCourseFilterOptions = false;
      courseFilterOptionsError = null;
      notifyListeners();
    } catch (error) {
      if (isDisposed) return;
      isLoadingCourseFilterOptions = false;
      courseFilterOptionsError = error.toString().replaceFirst(
        'Exception: ',
        '',
      );
      notifyListeners();
    }
  }

  void updateCourseFilters(CourseLocationFilters filters) {
    courseFilters = filters;
    notifyListeners();
  }

  /// 删掉一个条件（界面上的标签 ✕）；结果区不动，让用户自己决定要不要重查。
  void removeCourseFilter(CourseLocationFilterKind kind) {
    courseFilters = courseFilters.clear(kind);
    notifyListeners();
  }

  void clearCourseFilters() {
    if (courseFilters.isEmpty) return;
    courseFilters = CourseLocationFilters.empty;
    notifyListeners();
  }

  /// 把不在 [options] 里的院系 / 课程属性丢掉，防止提交一个失效的 value。
  ///
  /// 选项列表为空（这次没抓到）时不做处理：那多半是页面没加载好，
  /// 用户选的东西仍然有效，不该被悄悄清掉。
  CourseLocationFilters _pruneUnknownValues(
    CourseLocationFilters filters,
    CourseLocationFilterOptions options,
  ) {
    var result = filters;
    final teaching = filters.teachingDepartment;
    if (teaching != null &&
        !_containsValue(options.teachingDepartments, teaching)) {
      result = result.clear(CourseLocationFilterKind.teachingDepartment);
    }
    final offering = filters.offeringDepartment;
    if (offering != null &&
        !_containsValue(options.offeringDepartments, offering)) {
      result = result.clear(CourseLocationFilterKind.offeringDepartment);
    }
    return result;
  }

  bool _containsValue(List<CourseFilterOption> options, String value) {
    if (options.isEmpty) return true;
    for (final option in options) {
      if (option.value == value) return true;
    }
    return false;
  }

  /// 回到搜索态（清掉上一次查询的结果与条件回显）。
  void clearCourseLocations() {
    appliedCourseNameQuery = '';
    appliedCourseFilters = CourseLocationFilters.empty;
    courseLocations = const [];
    courseLocationsError = null;
    notifyListeners();
  }

  /// 按课程名关键词查询上课位置 / 教师 / 周次。
  Future<void> searchCourseLocations() async {
    ++_courseRequestVersion;
    appliedCourseNameQuery = courseNameQuery.trim();
    appliedCourseFilters = courseFilters;
    courseLocations = const [];
    courseLocationsError = null;

    final blocked = blockReason();
    if (blocked != null) {
      isLoadingCourseLocations = false;
      courseLocationsError = blocked;
      notifyListeners();
      return;
    }
    if (!canSearchCourseLocations) {
      isLoadingCourseLocations = false;
      // 走到这里 [blockerFor] 必然非空：要么两个都空，要么没用筛选且关键词太短，
      // 两种情况的说明都由守卫给出，界面不再自己拼一句。
      courseLocationsError = CourseLocationSearchGuard.blockerFor(
        courseNameQuery,
        courseFilters,
      );
      notifyListeners();
      return;
    }
    if (!courseFilters.hasValidRanges) {
      isLoadingCourseLocations = false;
      courseLocationsError = '周次 / 节次范围填写有误：起始不能大于结束';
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
        filters: appliedCourseFilters,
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

  /// 课程名查询结果 → 课表格子。
  List<CourseBlockData> blocksOfCourseLocations(
    List<CourseLocationEntry> entries,
  ) {
    final assignments = <String, Color>{};
    final usedColorValues = <int>{};
    final blocks = <CourseBlockData>[];
    for (final entry in entries) {
      final info = localCourseInfo(entry.courseName);
      blocks.add(
        CourseBlockData(
          title: entry.courseName,
          location: entry.hasLocation ? entry.location : '地点未知',
          teacher: entry.teacher,
          courseCode: info.courseCode,
          credit: info.credit,
          className: entry.classesText,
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
      );
    }
    return blocks;
  }

  /// 未登录 / 研究生账号的统一拦截理由；返回 null 表示可以发请求。
  @override
  String? blockReason() {
    if (isGraduateAccount) {
      return '研究生暂不支持课程上课地点查询';
    }
    if (!isLoggedIn) {
      return '请先登录教务系统';
    }
    return null;
  }
}
