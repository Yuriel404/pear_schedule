import 'dart:async';

import 'package:flutter/material.dart';

import '../data/course_color_palette.dart';
import '../models/course_block_data.dart';
import '../models/teacher_course_entry.dart';
import '../models/teacher_ref.dart';
import '../repositories/teacher_schedule_repository.dart';
import 'course_query_view_model.dart';

/// 「按教师」查课表的页面状态。
///
/// 流程：教师名单在本地（先同步一次，全局缓存）→ 输入姓名 / 工号本地过滤 →
/// 点选教师后**一次 GET** 拉该教师本学期全部课程，之后都在本地筛选。
///
/// 未登录或研究生账号一律不发请求：该接口需要已登录的本科教务会话。
/// 与「按课程名查上课地点」是两个独立入口，共用部分见 [CourseQueryViewModel]。
class TeacherScheduleViewModel extends CourseQueryViewModel {
  TeacherScheduleViewModel(
    super.account,
    super.schedule,
    super.settings,
    this._repository, {
    super.now,
  });

  final TeacherScheduleRepository _repository;

  // —— 搜索与结果 ——
  String teacherQuery = '';
  List<TeacherCourseEntry> teacherCourses = const [];
  TeacherRef? selectedTeacher;
  bool isLoadingTeacherCourses = false;
  String? teacherCoursesError;

  int _teacherRequestVersion = 0;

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

  /// 本地名单里的教师总数，用于同步结果回显。
  int get totalTeacherCount => _repository.teachers.length;

  /// 名单常驻内存，过滤全在本地，输入即时刷新。
  List<TeacherRef> get teacherResults =>
      _repository.searchTeachers(teacherQuery);

  /// 按当前周次与冲突筛选后的教师课程结果。
  ///
  /// 冲突按每门课的**第一个时段**判断，与列表条目右上角那个
  /// 「可蹭 / 冲突」角标的算法完全一致：角标怎么判的，筛选就怎么筛。
  List<TeacherCourseEntry> get visibleTeacherCourses {
    return teacherCourses.where((entry) {
      if (!inSelectedWeek(entry.activeWeeks)) return false;
      final first = entry.slots.isEmpty ? null : entry.slots.first;
      return passesConflictFilter(
        first == null
            ? null
            : isConflicting(
                dayIndex: first.dayIndex,
                startSection: first.startSection,
                sectionCount: first.sectionCount,
                weeks: entry.activeWeeks,
              ),
      );
    }).toList();
  }

  /// 进入页面时的准备：定位到当前周，并在没有名单时自动补拉一次。
  @override
  void prepare() {
    super.prepare();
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

  /// 返回搜索态（清掉已选教师与其课程）。
  void clearSelection() {
    selectedTeacher = null;
    teacherCourses = const [];
    teacherCoursesError = null;
    isLoadingTeacherCourses = false;
    notifyListeners();
  }

  /// 拉取某教师本学期课表：一次 GET，结果全部留在本地状态里。
  Future<void> loadTeacherCourses(TeacherRef teacher) async {
    ++_teacherRequestVersion;
    selectedTeacher = teacher;
    teacherCourses = const [];
    teacherCoursesError = null;

    final blocked = blockReason();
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

  /// 未登录 / 研究生账号的统一拦截理由；返回 null 表示可以发请求。
  @override
  String? blockReason() {
    if (isGraduateAccount) {
      return '研究生暂不支持教师课表查询';
    }
    if (!isLoggedIn) {
      return '请先登录教务系统';
    }
    return null;
  }
}
