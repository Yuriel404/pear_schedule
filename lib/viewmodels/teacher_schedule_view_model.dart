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
/// 流程：教师名单在本地（先同步一次，全局缓存）→ 输入姓名本地过滤 →
/// 点选教师后进入结果子页面，**一次 GET** 拉该教师本学期全部课程，之后都在本地
/// 筛选。教务下拉里只有姓名与内部编号（不是工号），因此只支持按姓名检索。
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
  }) {
    // 名单的恢复与同步都在仓库里异步完成；不转发它的通知，页面会一直停在
    // 进入时的状态，直到用户输入姓名触发一次本页重绘才突然显示出结果。
    _repository.addListener(_onDirectoryChanged);
  }

  final TeacherScheduleRepository _repository;

  // —— 搜索与结果 ——
  String teacherQuery = '';
  List<TeacherCourseEntry> teacherCourses = const [];
  TeacherRef? selectedTeacher;
  bool isLoadingTeacherCourses = false;
  String? teacherCoursesError;

  int _teacherRequestVersion = 0;

  void _onDirectoryChanged() => notifyListeners();

  @override
  void dispose() {
    _repository.removeListener(_onDirectoryChanged);
    super.dispose();
  }

  bool get hasDirectoryCache => _repository.hasCache;
  bool get isSyncingDirectory => _repository.isSyncing;
  String? get directoryFeedback => _repository.syncFeedback;
  bool get lastDirectorySyncSucceeded => _repository.lastSyncSucceeded;

  /// 名单不可用时的引导文案；准备中或可用时为 null。
  String? get directoryHint {
    // 本地缓存还没读完时只是“正在准备”，不能提前报成未同步、诱导用户重试。
    if (!_repository.isReady || isSyncingDirectory || hasDirectoryCache) {
      return null;
    }
    final feedback = directoryFeedback;
    if (feedback != null && !lastDirectorySyncSucceeded) return feedback;
    return '教师列表未同步，点此重试';
  }

  /// 本地名单里的教师总数，用于同步结果回显。
  int get totalTeacherCount => _repository.teachers.length;

  /// 院系编号 → 名称；编号为空、或这份名单没抓到院系表时返回 null。
  ///
  /// 院系表来自教师名单页的院系下拉（实时抓取，不写死），见 [DepartmentRef]。
  String? departmentNameOf(String? code) => _repository.departmentNameOf(code);

  /// 某位教师所在院系的名称。
  ///
  /// 名单下拉里没有院系，只有查过他的课表才知道——所以第一次查之前是 null，
  /// 查过之后就一直有（院系编号回填进了名单缓存）。
  String? departmentNameOfTeacher(TeacherRef teacher) =>
      departmentNameOf(teacher.departmentCode);

  /// 空态文案：说清楚**查的是谁、哪个学期、哪一周**。
  ///
  /// 「该教师本学期没有排课」太空——用户分不清是这位老师真的没课，还是学期 /
  /// 周次筛选把它筛掉了。把条件写进句子里，一眼能看出该改哪一个。
  String emptyCoursesMessageFor(TeacherRef teacher) {
    final semester = semesterName?.trim() ?? '';
    final week = selectedWeek == null ? '全部周次' : '第 $selectedWeek 周';
    return '没有查询${teacher.name}在'
        '${semester.isEmpty ? '本学期' : semester} $week的排课记录';
  }

  /// 结果页标题，形如「机械工程学院 任杰老师 课表」。
  ///
  /// 院系查不到时退回「任杰老师 课表」：宁可短一点，也不要把 `001` 这种编号
  /// 当成院系名显示出来。
  String resultTitleFor(TeacherRef teacher) {
    final department = departmentNameOfTeacher(teacher);
    final suffix = '${teacher.name}老师 课表';
    return department == null ? suffix : '$department $suffix';
  }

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
      // 课表结果里有「教师所在院系」列：把它记回名单缓存，之后搜索同一位老师
      // 就能直接显示院系，不必再查一次课表。
      final departmentCode = _firstDepartmentCode(entries);
      if (departmentCode != null) {
        unawaited(
          _repository.rememberTeacherDepartment(teacher.id, departmentCode),
        );
      }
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

  /// 课表结果里第一条非空的「教师所在院系」编号。
  ///
  /// 同一位教师的多门课院系列应该一致，取第一条够用；全为空（教务没给）返回 null。
  static String? _firstDepartmentCode(List<TeacherCourseEntry> entries) {
    for (final entry in entries) {
      final code = entry.department.trim();
      if (code.isNotEmpty) return code;
    }
    return null;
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
            courseCode: entry.courseCodeForDisplay,
            // 合班课时是多个班，用「、」连起来：列表与详情都显示这一项。
            className: entry.classNames.join('、'),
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
