import '../repositories/exams_repository.dart';
import '../repositories/schedule_repository.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter/material.dart' show Color;
import '../data/schedule_data.dart';
import '../models/course_adjustment.dart';
import '../models/course_adjustment_resolver.dart';
import '../models/background_image_transform.dart';
import '../models/exam_entry.dart';
import '../models/course_block_data.dart';
import '../models/course_override.dart';
import 'dart:typed_data';
import 'view_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';

class ScheduleViewModel extends ViewModel {
  final DateTime Function() _now;
  final ExamsRepository _exams;
  final ScheduleRepository _schedule;
  ScheduleViewModel(
    this._account,
    this._schedule,
    this._exams,
    this._settings, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super([_account, _schedule, _exams, _settings]) {
    _syncWeekWithSemesterStartDate();
  }
  final AccountRepository _account;
  final SettingsRepository _settings;

  /// 本地调整的命中与套用规则（与周次变化提醒共用同一份实现）。
  late final CourseAdjustmentResolver _adjustments = CourseAdjustmentResolver(
    (course) => _schedule.adjustmentsFor(course),
  );
  List<ExamEntry> get exams => _exams.exams;
  bool get hasLiveData => _schedule.hasLiveData;

  /// 是否正在从远程取数据（登录/拉取期间为 true）。
  ///
  /// 冷启动时先展示缓存，此时用它提示“正在尝试从远程获取”，
  /// 让用户知道看到的不是最终结果。
  bool get isSyncing => _account.isLoading || _schedule.isRefreshing;

  /// 未登录且正在登录 / 同步：此时课表页显示「同步中」而不是本地课表。
  bool get isSigningIn => isSyncing && !isLoggedIn;

  /// 课表页抬头标题。
  ///
  /// 自动登录期间不能显示「本地自定义课表」：本地课程仍可展示，但抬头必须
  /// 明确处在同步中，避免看起来像登录已经结束。
  String get headerTitle {
    if (isLoggedIn) return semesterName ?? '未知学期';
    if (isSigningIn) return '同步中…';
    if (hasLiveData) return '${semesterName ?? '未知学期'}（缓存）';
    return '本地自定义课表';
  }

  bool get hasSemesterStartDate => _settings.hasSemesterStartDate;
  bool get showSectionStartTime => _settings.showSectionStartTime;
  bool get showSectionEndTime => _settings.showSectionEndTime;

  /// 课表卡片底部是否显示节次行（如「1-2节」）。
  bool get showCardSectionRange => _settings.showCardSectionRange;
  bool get overlapOffsetEnabled => _settings.overlapOffsetEnabled;
  bool get showNowIndicator => _settings.showNowIndicator;
  bool get todayColumnTint => _settings.todayColumnTint;
  String get progressFillStyle => _settings.progressFillStyle;
  String get todayColumnEdge => _settings.todayColumnEdge;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  Uint8List? get scheduleBackgroundBytes => _settings.scheduleBackgroundBytes;
  String? get scheduleBackgroundVideoPath =>
      _settings.scheduleBackgroundVideoPath;
  double get scheduleBackgroundOpacity => _settings.scheduleBackgroundOpacity;
  BackgroundImageTransform get scheduleBackgroundTransform =>
      _settings.scheduleBackgroundTransform;
  List<CourseBlockData> get scheduleCourses => _schedule.scheduleCourses;
  String? get semesterName => _schedule.semesterName;

  /// 教务给出的学期列表（登录并同步过一次课表后才有），用于学期报告页切换。
  ///
  /// 本地只缓存**一个**学期的课表，所以切到别的学期必须走教务重新拉取；
  /// 这个列表只是「可选项」，不代表那些学期的数据已经在本机。
  List<String> get semesterNames => _schedule.semesterNames;

  /// 学期报告专用：读取某个学期的课表，**不改变 App 当前学期**。
  ///
  /// 报告页的学期切换只影响这一页，课表页、桌面小组件、课前提醒都不动。
  Future<List<CourseBlockData>> fetchSemesterForReport(String semester) =>
      _schedule.fetchSemesterForReport(semester);

  /// 当前学期「课程号 → 教师」；同步完课表后由 SessionActions 记进对照表。
  Map<String, String> get courseTeachers => _schedule.courseTeachers;
  DateTime? get semesterStartDate => _settings.semesterStartDate;
  String? get studentName => _schedule.studentName;
  Future<CourseBlockData> Function(
    CourseBlockData, {
    required String note,
    Set<int>? weeks,
    Set<int>? clearWeeks,
  })
  get updateCourseNote => _schedule.updateCourseNote;
  static const int minWeek = 1;
  static const int maxWeek = 25;
  static const Color _examCardColor = Color(0xFFF6B38A);

  int selectedWeek = 1;
  String? _lastAppliedSemesterStartDateKey;
  bool _hideStudentName = false;
  bool get hideStudentName => _hideStudentName;
  set hideStudentName(bool value) {
    if (_hideStudentName == value) return;
    _hideStudentName = value;
    notifyListeners();
  }

  bool _showWholeSemester = false;
  bool get showWholeSemester => _showWholeSemester;
  set showWholeSemester(bool value) {
    if (_showWholeSemester == value) return;
    _showWholeSemester = value;
    notifyListeners();
  }

  /// 当前周的有效课程列表：在教务数据上套用本地调整后的结果。
  ///
  /// 整学期视图展示「默认形态」，只套用全学期调整；局部周次的调整
  /// 切到对应周的单周视图才会生效。
  List<CourseBlockData> visibleCourses(List<CourseBlockData> courses) {
    if (showWholeSemester) {
      return courses.map((course) => _effective(course, null)).toList();
    }
    return visibleCoursesForWeek(courses, selectedWeek);
  }

  /// 指定周次的有效课程列表。
  ///
  /// 周课表横向分页时，相邻页要用「那一周」的数据预先建好，不能全按
  /// `selectedWeek` 取——否则滑入的那一页显示的还是上一周的内容。
  List<CourseBlockData> visibleCoursesForWeek(
    List<CourseBlockData> courses,
    int week,
  ) {
    return courses
        .where((course) => course.activeWeeks.contains(week))
        .map((course) => _effective(course, week))
        .toList();
  }

  /// 单个课程块的有效形态：套用命中该课、该星期、该周次的本地调整。
  CourseBlockData effectiveCourse(CourseBlockData course, {int? week}) {
    return _effective(
      course,
      week ?? (showWholeSemester ? null : selectedWeek),
    );
  }

  CourseBlockData _effective(CourseBlockData course, int? week) {
    // 命中与套用规则在 CourseAdjustmentResolver 里：周次变化提醒要在同一份
    // 「用户实际看到的课表」上做对比，两处必须共用一套，不能各写一遍。
    return _adjustments.effective(course, week);
  }

  /// 命中规则：星期一致且周次匹配；指定周次的调整优先于全学期调整，
  /// 多条命中时取最近编辑的一条。
  CourseAdjustment? _matchAdjustment(CourseBlockData course, int? week) {
    return _adjustments.match(course, week);
  }

  /// 详情页用：当前正作用于该卡片的调整（无则 null）。
  CourseAdjustment? appliedAdjustment(CourseBlockData course) {
    return _matchAdjustment(course, showWholeSemester ? null : selectedWeek);
  }

  /// 详情页用：教务原始数据（未套用本地调整）。
  CourseBlockData? originalCourseOf(CourseBlockData course) =>
      _schedule.originalCourseOf(course);

  /// 教务课程的本地编辑（与自定义课程共用同一编辑器）。
  ///
  /// [base] 为编辑器打开时的课程块，用来确定修改属于哪一个周次段。
  Future<void> upsertCourseOverride(
    CourseBlockData course, {
    CourseBlockData? base,
  }) => _schedule.upsertCourseOverride(course, base: base);

  Future<void> Function(CourseBlockData) get removeCourseOverride =>
      _schedule.removeCourseOverride;
  CourseOverride? Function(CourseBlockData) get courseOverrideOf =>
      _schedule.courseOverrideOf;

  /// 编辑基准：教务原值套用已有修改记录，不含本地调整。
  CourseBlockData? editableBaseOf(CourseBlockData course) =>
      _schedule.editableBaseOf(course);

  /// 「已编辑的教务课程」列表数据。
  List<CourseOverrideEntry> get courseOverrideEntries =>
      _schedule.courseOverrideEntries;

  /// 按记录键撤回一条修改。
  Future<void> removeCourseOverrideByKey(String key) =>
      _schedule.removeCourseOverrideByKey(key);

  List<CourseAdjustment> adjustmentsFor(CourseBlockData course) =>
      _schedule.adjustmentsFor(course);

  Future<void> upsertAdjustment(CourseAdjustment adjustment) =>
      _schedule.upsertAdjustment(adjustment);

  Future<void> removeAdjustment(String id) => _schedule.removeAdjustment(id);

  /// 重置某门课：清空它的全部本地调整，恢复为教务原值。
  Future<void> clearAdjustments(CourseBlockData course) =>
      _schedule.clearAdjustments(course);

  List<CourseBlockData> examCourses() {
    return buildExamCourses(
      exams: exams,
      semesterStartDate: semesterStartDate,
      minWeek: minWeek,
      maxWeek: maxWeek,
    );
  }

  /// 把考试安排折成课表条目。
  ///
  /// 位置按真实钟点：教务给的 `13:30~15:30` 不对应任何上课节次，所以条目带
  /// [CourseBlockData.clockStartMinute] / [CourseBlockData.clockEndMinute]，
  /// 课表用时间轴把它摆在 13:30 该在的高度，而不是硬折到第 6 节 14:00 的
  /// 格子里（那会盖住 14:00 真正在上的课）。`startSection` 只在拿不到节次
  /// 时间表时兜底。
  @visibleForTesting
  static List<CourseBlockData> buildExamCourses({
    required List<ExamEntry> exams,
    required DateTime? semesterStartDate,
    required int minWeek,
    required int maxWeek,
  }) {
    final startDate = semesterStartDate;
    if (startDate == null || exams.isEmpty) {
      return const [];
    }

    final normalizedStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    );
    final examCourses = <CourseBlockData>[];

    for (final exam in exams) {
      final parsed = _parseExamSchedule(exam.displayExamTime);
      if (parsed == null) {
        continue;
      }
      final examDate = DateTime(
        parsed.date.year,
        parsed.date.month,
        parsed.date.day,
      );
      final dayOffset = examDate.difference(normalizedStart).inDays;
      if (dayOffset < 0) {
        continue;
      }
      final week = dayOffset ~/ 7 + 1;
      final dayIndex = dayOffset % 7;
      if (week < minWeek ||
          week > maxWeek ||
          dayIndex < 0 ||
          dayIndex >= scheduleDays.length) {
        continue;
      }

      final startSection = _sectionIndexForTime(
        parsed.startHour,
        parsed.startMinute,
      );
      final endSection = _sectionIndexForEndTime(
        parsed.endHour,
        parsed.endMinute,
      );
      if (startSection == null ||
          endSection == null ||
          endSection < startSection) {
        continue;
      }

      // 备注里不再抄一遍考试时间：时间由 examTimeText 按教务原文展示，
      // 两处都写反而会因为格式（~ / -、有没有日期）不一致而对不上。
      final noteParts = <String>[
        if (exam.displaySeatNumber.isNotEmpty) '座位 ${exam.displaySeatNumber}',
      ];
      examCourses.add(
        CourseBlockData(
          id: 'exam|${exam.courseCode}|${exam.examTime}',
          source: CourseDataSource.exam,
          title: '${exam.title}（考试）',
          note: noteParts.join('  '),
          location: exam.displayExamRoom.isEmpty
              ? '考试地点待定'
              : exam.displayExamRoom,
          teacher: '考试安排',
          courseCode: exam.courseCode,
          dayIndex: dayIndex,
          startSection: startSection,
          sectionCount: endSection - startSection + 1,
          color: _examCardColor,
          activeWeeks: [week],
          examTimeText: exam.displayExamTime,
          // 位置按真实钟点摆，节次只是拿不到时间轴时的兜底：13:30 的考试
          // 折到「第 6 节」是 14:00 起，画进格子会同时盖住 14:00 的课。
          clockStartMinute: parsed.startHour * 60 + parsed.startMinute,
          clockEndMinute: parsed.endHour * 60 + parsed.endMinute,
        ),
      );
    }

    examCourses.sort((left, right) {
      final dayCompare = left.dayIndex.compareTo(right.dayIndex);
      if (dayCompare != 0) {
        return dayCompare;
      }
      final startCompare = left.startSection.compareTo(right.startSection);
      if (startCompare != 0) {
        return startCompare;
      }
      final durationCompare = right.sectionCount.compareTo(left.sectionCount);
      if (durationCompare != 0) {
        return durationCompare;
      }
      return left.title.compareTo(right.title);
    });

    return examCourses;
  }

  static _ParsedExamSchedule? _parseExamSchedule(String value) {
    final normalized = value
        .replaceAll('：', ':')
        .replaceAll('～', '~')
        .replaceAll('—', '-')
        .replaceAll('－', '-')
        .trim();
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})\s+(\d{1,2}):(\d{2})\s*[~-]\s*(\d{1,2}):(\d{2})$',
    ).firstMatch(normalized);
    if (match == null) {
      return null;
    }

    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    final startHour = int.tryParse(match.group(4)!);
    final startMinute = int.tryParse(match.group(5)!);
    final endHour = int.tryParse(match.group(6)!);
    final endMinute = int.tryParse(match.group(7)!);
    if (year == null ||
        month == null ||
        day == null ||
        startHour == null ||
        startMinute == null ||
        endHour == null ||
        endMinute == null) {
      return null;
    }

    return _ParsedExamSchedule(
      date: DateTime(year, month, day),
      startHour: startHour,
      startMinute: startMinute,
      endHour: endHour,
      endMinute: endMinute,
    );
  }

  static int? _sectionIndexForTime(int hour, int minute) {
    final target = hour * 60 + minute;
    for (var index = 0; index < scheduleTimes.length - 1; index++) {
      final sectionEnd = _timeToMinutes(scheduleEndTimes[index]);
      if (sectionEnd == null) {
        continue;
      }
      if (target <= sectionEnd) {
        return index;
      }
    }
    return scheduleTimes.length >= 2 ? scheduleTimes.length - 2 : null;
  }

  static int? _sectionIndexForEndTime(int hour, int minute) {
    final target = hour * 60 + minute;
    for (var index = scheduleEndTimes.length - 2; index >= 0; index--) {
      final sectionStart = _timeToMinutes(scheduleTimes[index]);
      if (sectionStart == null) {
        continue;
      }
      if (target >= sectionStart) {
        return index;
      }
    }
    return 0;
  }

  static int? _timeToMinutes(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
    if (match == null) {
      return null;
    }
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) {
      return null;
    }
    return hour * 60 + minute;
  }

  void _syncWeekWithSemesterStartDate() {
    final startDate = semesterStartDate;
    final key = startDate == null ? null : _dateKey(startDate);
    if (_lastAppliedSemesterStartDateKey == key) {
      return;
    }

    _lastAppliedSemesterStartDateKey = key;
    if (startDate == null) {
      return;
    }

    final today = _now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    );
    final dayOffset = normalizedToday.difference(normalizedStart).inDays;
    final autoWeek = (dayOffset ~/ 7 + 1).clamp(minWeek, maxWeek).toInt();

    updateState(() {
      selectedWeek = autoWeek;
    });
  }

  List<String>? headerDates() => headerDatesForWeek(selectedWeek);

  /// 指定周次的表头日期（`MM/DD`）；没有开学日期时为 null。
  ///
  /// 周课表分页时每页各取各的，相邻页不会共用当前选中周的日期。
  List<String>? headerDatesForWeek(int week) {
    final startDate = semesterStartDate;
    if (startDate == null) {
      return null;
    }
    final weekStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    ).add(Duration(days: (week - 1) * 7));
    return [
      for (var index = 0; index < scheduleDays.length; index++)
        _formatHeaderDate(weekStart.add(Duration(days: index))),
    ];
  }

  int? highlightedDayIndex() => highlightedDayIndexForWeek(selectedWeek);

  /// 指定周次里的「今天」列；今天不在这一周时为 null。
  int? highlightedDayIndexForWeek(int week) {
    final startDate = semesterStartDate;
    if (startDate == null) {
      return null;
    }
    final today = _now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    );
    final dayOffset = normalizedToday.difference(normalizedStart).inDays;
    final autoWeek = (dayOffset ~/ 7 + 1);
    if (autoWeek != week) {
      return null;
    }
    final dayIndex = dayOffset % 7;
    if (dayIndex < 0 || dayIndex >= scheduleDays.length) {
      return null;
    }
    return dayIndex;
  }

  String _formatHeaderDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$month/$day';
  }

  String _dateKey(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  @override
  void onDataChanged() {
    _syncWeekWithSemesterStartDate();
    super.onDataChanged();
  }

  void changeWeek(int delta) {
    final next = (selectedWeek + delta).clamp(minWeek, maxWeek);
    updateState(() {
      selectedWeek = next;
    });
  }

  /// 跳到指定周（单周视图）。桌面命令面板与「跳转到第 N 周」共用。
  void selectWeek(int week) {
    final next = week.clamp(minWeek, maxWeek);
    if (next == selectedWeek && !showWholeSemester) return;
    updateState(() {
      selectedWeek = next;
      _showWholeSemester = false;
    });
  }

  /// 开学日期推算出的“当前周”；没有开学日期时为 null。
  ///
  /// 界面用它判断“正在看的是不是本周”，并在非本周时提供「回到本周」入口。
  int? get currentWeek {
    final startDate = semesterStartDate;
    if (startDate == null) return null;
    final today = _now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    );
    final dayOffset = normalizedToday.difference(normalizedStart).inDays;
    return (dayOffset ~/ 7 + 1).clamp(minWeek, maxWeek).toInt();
  }

  /// 跳转到开学日期推算出的“当前周”（单周视图）。双击底部「课表」时调用。
  void jumpToCurrentWeek() {
    final week = currentWeek;
    if (week == null) return;
    updateState(() {
      _showWholeSemester = false;
      selectedWeek = week;
    });
  }

  /// 日程页点「周」时发一次切回周课表的请求；课表页监听它退出单日视图。
  final ValueNotifier<int> weekViewRequest = ValueNotifier<int>(0);

  /// 从日程页的某个日期回到原课表周视图：对齐到该日期所在周并退出整学期。
  ///
  /// 没有开学日期时无法换算周次，仍保留当前周，只把课表页从单日 / 整学期
  /// 拉回单周课表。
  void requestWeekView(DateTime date) {
    final start = semesterStartDate;
    if (start != null) {
      final offset = _epochDay(date) - _epochDay(start);
      final week = (offset ~/ 7 + 1).clamp(minWeek, maxWeek).toInt();
      if (week != selectedWeek || _showWholeSemester) {
        updateState(() {
          selectedWeek = week;
          _showWholeSemester = false;
        });
      }
    } else if (_showWholeSemester) {
      updateState(() => _showWholeSemester = false);
    }
    weekViewRequest.value += 1;
  }

  static int _epochDay(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
  }

  @override
  void dispose() {
    weekViewRequest.dispose();
    super.dispose();
  }
}

class _ParsedExamSchedule {
  const _ParsedExamSchedule({
    required this.date,
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
  });

  final DateTime date;
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
}
