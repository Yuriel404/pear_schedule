import 'dart:async';

import '../data/schedule_data.dart';
import '../models/classroom_course_entry.dart';
import '../repositories/account_repository.dart';
import '../repositories/classroom_schedule_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/settings_repository.dart';
import 'view_model.dart';

/// 日期快捷选项。「现在」是筛选（只看当前大节有课的教室），其余几项是
/// 当天全天的排课；「具体日期」由日历或「周次 + 星期」面板折算而来
/// ——两条入口殊途同归，最终都只是一个日期，不再区分模式。
enum ClassroomScheduleQuickMode { now, today, tomorrow, dayAfter, pickedDate }

/// 教务的一天 6 个节次组，以及各自对应的钟点区间。
///
/// 区间取自 App 既有的节次时间（`scheduleTimes` / `scheduleEndTimes`）：
/// `010203` = 第 1-3 节，`111213` = 第 11-13 节。最后一组 `14` 在空闲教室页
/// 里标为「中午」，这里按其位置取 12:15–14:00，仅用于判断「此刻在上哪一节」。
class ClassroomSectionSlot {
  const ClassroomSectionSlot({
    required this.label,
    required this.startMinutes,
    required this.endMinutes,
  });

  final String label;
  final int startMinutes;
  final int endMinutes;
}

/// 「第一大节 ~ 第五大节」与教务 `jc1`/`jc2`（小节号）的对应关系。
///
/// 教务网格里的第五大节覆盖 11~13 小节，所以上限按 13 传，避免被截掉。
/// 选择「请选择」（null）时不传该参数，返回结果里包含中午时段的课。
const classroomSectionRanges = <(int, int)>[
  (1, 3),
  (4, 5),
  (6, 7),
  (8, 10),
  (11, 13),
];

/// 节次下拉的文案，与 [classroomSectionRanges] 一一对应。
const classroomSectionTitles = [
  '第一大节',
  '第二大节',
  '第三大节',
  '第四大节',
  '第五大节',
];

const classroomSectionSlots = [
  ClassroomSectionSlot(
    label: '第 1-3 节',
    startMinutes: 8 * 60,
    endMinutes: 10 * 60 + 25,
  ),
  ClassroomSectionSlot(
    label: '第 4-5 节',
    startMinutes: 10 * 60 + 40,
    endMinutes: 12 * 60 + 15,
  ),
  ClassroomSectionSlot(
    label: '第 6-7 节',
    startMinutes: 14 * 60,
    endMinutes: 15 * 60 + 35,
  ),
  ClassroomSectionSlot(
    label: '第 8-10 节',
    startMinutes: 15 * 60 + 50,
    endMinutes: 18 * 60 + 15,
  ),
  ClassroomSectionSlot(
    label: '第 11-13 节',
    startMinutes: 19 * 60,
    endMinutes: 21 * 60 + 25,
  ),
  ClassroomSectionSlot(
    label: '中午',
    startMinutes: 12 * 60 + 15,
    endMinutes: 14 * 60,
  ),
];

/// 当前时刻落在第几个节次组；课间、夜间等非教学时段返回 null。
///
/// 判断按**小节**的真实起止时间（`scheduleTimes` / `scheduleEndTimes`）走，
/// 而不是按大节区间：第 1-3 节之间还有 08:45–08:50 这类课间，按大节整段
/// 算会把课间休息的人误导成「正在上课」。中午（12:15–14:00）教务没有对应
/// 小节，单独用区间兜住。
int? classroomSectionSlotAt(DateTime time) {
  final minutes = time.hour * 60 + time.minute;
  for (var index = 0; index < scheduleTimes.length - 1; index++) {
    final start = _minutesOfClockText(scheduleTimes[index]);
    final end = _minutesOfClockText(scheduleEndTimes[index]);
    if (start == null || end == null) continue;
    if (minutes >= start && minutes <= end) {
      return _sectionGroupForSmallSection(index + 1);
    }
  }
  if (minutes >= 12 * 60 + 15 && minutes < 14 * 60) return 5;
  return null;
}

/// 小节号（1 起）→ 教务的 6 个节次组。
int _sectionGroupForSmallSection(int section) {
  if (section <= 3) return 0;
  if (section <= 5) return 1;
  if (section <= 7) return 2;
  if (section <= 10) return 3;
  if (section <= 13) return 4;
  return 5;
}

int? _minutesOfClockText(String text) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text.trim());
  if (match == null) return null;
  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  if (hour == null || minute == null) return null;
  return hour * 60 + minute;
}

/// 同一间教室在某一天 / 某一节次下的课程集合。
class ClassroomRoomGroup {
  const ClassroomRoomGroup({required this.roomName, required this.courses});

  final String roomName;
  final List<ClassroomCourseEntry> courses;

  ClassroomCourseEntry get firstCourse => courses.first;
}

class ClassroomScheduleViewModel extends ViewModel {
  ClassroomScheduleViewModel(
    this._account,
    this._schedule,
    this._settings,
    this._repository, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super([_account, _schedule, _settings]);

  final AccountRepository _account;
  final ScheduleRepository _schedule;
  final SettingsRepository _settings;
  final ClassroomScheduleRepository _repository;
  final DateTime Function() _now;

  static const int minWeek = 1;
  static const int maxWeek = 25;

  /// 展示名 → 教务校区编号（教务沿用 `01` / `4y`，不随展示更名改变）。
  static const Map<String, String> campusCodes = {
    '钟山校区': '01',
    '江阴校区': '4y',
  };

  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  String? get semesterName => _schedule.semesterName;
  DateTime? get semesterStartDate => _settings.semesterStartDate;

  String selectedCampus = campusCodes.keys.first;
  String get campusCode => campusCodes[selectedCampus] ?? '01';

  List<ClassroomBuilding> buildings = const [];
  String? selectedBuildingId;
  String? selectedBuildingName;

  ClassroomScheduleQuickMode quickMode = ClassroomScheduleQuickMode.now;
  DateTime? pickedDate;

  List<ClassroomCourseEntry> entries = const [];
  bool isLoadingBuildings = false;
  bool isLoadingSchedule = false;
  String? error;
  String? buildingsError;
  bool hasLoaded = false;
  int? loadedWeek;

  /// 结果内的教室号筛选词（本地过滤，不发请求）。
  String roomFilter = '';

  /// 结果内的节次范围（0–5，对应 6 个节次组）；null 表示该侧不限。
  ///
  /// 用「区间」而不是多选：用户想看的通常也是一段（例如「第二大节到第四
  /// 大节」）。它是**请求条件**，会传给教务收窄 `jc1`/`jc2`，不是结果内过滤。
  int? sectionStartFilter;
  int? sectionEndFilter;

  /// 条件改过、但还没点「查询」：此时结果已清空，底部显示查询按钮。
  bool needsQuery = false;
  DateTime? lastLoadedAt;

  bool get hasRoomFilter => roomFilter.trim().isNotEmpty;

  bool get hasSectionRange =>
      sectionStartFilter != null || sectionEndFilter != null;

  /// 只有教室号属于「结果内筛选」；节次是请求条件，不算筛选。
  bool get hasAnyFilter => hasRoomFilter;

  /// 传给教务的 `jc1`：起始大节的第一个小节，未选为 null。
  int? get sectionQueryStart => sectionStartFilter == null
      ? null
      : classroomSectionRanges[sectionStartFilter!].$1;

  /// 传给教务的 `jc2`：结束大节的最后一个小节，未选为 null。
  int? get sectionQueryEnd => sectionEndFilter == null
      ? null
      : classroomSectionRanges[sectionEndFilter!].$2;

  int _requestId = 0;
  bool _initialized = false;

  bool get isNowMode => quickMode == ClassroomScheduleQuickMode.now;

  /// 今天对应的教学周（缺学期开始日期时退化为第 1 周）。
  int get currentWeek {
    final startDate = semesterStartDate;
    if (startDate == null) return minWeek;
    return _weekOfDate(startDate, _now());
  }

  DateTime get effectiveDate {
    final today = _dateOnly(_now());
    switch (quickMode) {
      case ClassroomScheduleQuickMode.now:
      case ClassroomScheduleQuickMode.today:
        return today;
      case ClassroomScheduleQuickMode.tomorrow:
        return today.add(const Duration(days: 1));
      case ClassroomScheduleQuickMode.dayAfter:
        return today.add(const Duration(days: 2));
      case ClassroomScheduleQuickMode.pickedDate:
        return _dateOnly(pickedDate ?? today);
    }
  }

  /// 实际查询的具体日期；没设置学期开始日期时为 null。
  DateTime? get selectedDate {
    if (semesterStartDate == null) return null;
    return effectiveDate;
  }

  /// 1=周一…7=周日（与 [DateTime.weekday] 一致）。
  int get effectiveWeekday => effectiveDate.weekday;

  String get weekdayLabel => scheduleDays[effectiveWeekday - 1];

  /// 要查询的教学周；缺学期开始日期时为 null。
  int? get targetWeek {
    final startDate = semesterStartDate;
    if (startDate == null) return null;
    return _weekOfDate(startDate, effectiveDate);
  }

  int get effectiveWeek => targetWeek ?? currentWeek;

  bool get isDateInRange {
    final startDate = semesterStartDate;
    if (startDate == null) return false;
    return _isDateInRange(startDate, effectiveDate);
  }

  /// 当前时刻所在的节次组；只在「现在」视角有意义。
  int? get currentSectionGroupIndex =>
      isNowMode ? classroomSectionSlotAt(_now()) : null;

  bool get isOutsideTeachingHours =>
      isNowMode && currentSectionGroupIndex == null;

  /// 结果区标题：直接说清在看哪一天，顶部就不用再摆一行日期文字。
  String get resultTitle {
    switch (quickMode) {
      case ClassroomScheduleQuickMode.now:
        return '正在上课';
      case ClassroomScheduleQuickMode.today:
        return '今天排课';
      case ClassroomScheduleQuickMode.tomorrow:
        return '明天排课';
      case ClassroomScheduleQuickMode.dayAfter:
        return '后天排课';
      case ClassroomScheduleQuickMode.pickedDate:
        final date = effectiveDate;
        return '${date.month} 月 ${date.day} 日排课';
    }
  }

  /// 顶部的小字说明。
  String get dateDetail {
    if (isNowMode) {
      final index = currentSectionGroupIndex;
      if (index == null) return '当前不在上课时段 · $weekdayLabel';
      return '当前 ${classroomSectionSlots[index].label} · $weekdayLabel';
    }
    final date = effectiveDate;
    return '${date.month} 月 ${date.day} 日 · $weekdayLabel';
  }

  /// 日期选择器的可选范围：第 1 周周一 ~ 第 [maxWeek] 周周日。
  DateTime? get firstSelectableDate {
    final startDate = semesterStartDate;
    if (startDate == null) return null;
    return DateTime(startDate.year, startDate.month, startDate.day);
  }

  DateTime? get lastSelectableDate => firstSelectableDate?.add(
    Duration(days: maxWeek * 7 - 1),
  );

  bool get canQuery =>
      isLoggedIn &&
      !isGraduateAccount &&
      selectedBuildingId != null &&
      semesterName?.trim().isNotEmpty == true &&
      semesterStartDate != null;

  /// 当天（或「现在」的当前节次）的教室列表，已按搜索词过滤。
  List<ClassroomRoomGroup> get rooms {
    if (!canQuery) return const [];
    final dayIndex = effectiveWeekday - 1;
    var dayEntries = entries.where((entry) => entry.dayIndex == dayIndex);

    if (isNowMode) {
      final group = currentSectionGroupIndex;
      if (group == null) return const [];
      dayEntries = dayEntries.where(
        (entry) => entry.sectionGroupIndex == group,
      );
    }

    final query = roomFilter.trim().toLowerCase();
    final grouped = <String, List<ClassroomCourseEntry>>{};
    for (final entry in dayEntries) {
      if (query.isNotEmpty && !entry.roomName.toLowerCase().contains(query)) {
        continue;
      }
      grouped.putIfAbsent(entry.roomName, () => []).add(entry);
    }

    final result = [
      for (final item in grouped.entries)
        ClassroomRoomGroup(
          roomName: item.key,
          courses: item.value
            ..sort(
              (left, right) =>
                  left.sectionGroupIndex.compareTo(right.sectionGroupIndex),
            ),
        ),
    ];
    if (isNowMode) {
      result.sort((left, right) => left.roomName.compareTo(right.roomName));
    } else {
      result.sort((left, right) {
        final bySection = left.firstCourse.sectionGroupIndex.compareTo(
          right.firstCourse.sectionGroupIndex,
        );
        if (bySection != 0) return bySection;
        return left.roomName.compareTo(right.roomName);
      });
    }
    return result;
  }

  /// 结果区为空时的原因文案；null 表示有内容或应由错误面板展示。
  String? get emptyMessage {
    if (!isLoggedIn) return '登录后可用';
    if (isGraduateAccount) return '研究生暂不支持教室课表查询';
    if (selectedBuildingId == null) return '请选择教学楼';
    if (semesterStartDate == null) return '未设置学期开始日期，无法定位当前教学周';
    if (!isDateInRange) return '所选日期不在本学期第 $minWeek~$maxWeek 周范围内';
    if (isLoadingSchedule) return null;
    if (needsQuery) return '点击下方「查询」查看该时段的教室排课';
    if (isOutsideTeachingHours) return '当前不在上课时段，可查看全天排课';
    if (hasRoomFilter && rooms.isEmpty) return '没有找到匹配的教室';
    if (!hasLoaded) return null;
    if (isNowMode) return '当前时段暂无排课';
    return '该日期暂无排课数据';
  }

  /// 单间教室的整周课程（已限制在已加载的那一周）。
  List<ClassroomCourseEntry> entriesForRoom(String roomName) {
    final result = entries
        .where((entry) => entry.roomName == roomName)
        .toList();
    result.sort((left, right) {
      final byDay = left.dayIndex.compareTo(right.dayIndex);
      if (byDay != 0) return byDay;
      return left.sectionGroupIndex.compareTo(right.sectionGroupIndex);
    });
    return result;
  }

  /// 进入页面时恢复上次的校区/教学楼，有记忆就自动查一次。
  Future<void> initialize() async {
    if (_initialized || isDisposed) return;
    _initialized = true;
    if (isGraduateAccount || !isLoggedIn) return;

    final selection = await _repository.readLastSelection();
    if (isDisposed) return;
    if (selection != null && campusCodes.containsKey(selection.campus)) {
      selectedCampus = selection.campus;
      selectedBuildingId = selection.buildingId;
      selectedBuildingName = selection.buildingName;
    }
    await _loadBuildings();
    if (isDisposed) return;
    if (selectedBuildingId != null) {
      // 恢复上次选择后自动查一次：进页面就能看到结果，不用先点按钮。
      await query();
    }
  }

  Future<void> selectCampus(String? campus) async {
    if (campus == null || campus == selectedCampus) return;
    selectedCampus = campus;
    selectedBuildingId = null;
    selectedBuildingName = null;
    _markDirty();
    await _loadBuildings();
  }

  Future<void> selectBuilding(ClassroomBuilding building) async {
    if (building.id == selectedBuildingId) return;
    selectedBuildingId = building.id;
    selectedBuildingName = building.name;
    _markDirty();
    unawaited(
      _repository.saveLastSelection(
        ClassroomScheduleSelection(
          campus: selectedCampus,
          buildingId: building.id,
          buildingName: building.name,
        ),
      ),
    );
  }

  void selectQuickMode(ClassroomScheduleQuickMode mode) {
    if (mode == quickMode) return;
    quickMode = mode;
    pickedDate = null;
    _markDirty();
  }



  /// 选中某个具体日期（日历入口）。
  void pickDate(DateTime date) {
    quickMode = ClassroomScheduleQuickMode.pickedDate;
    pickedDate = DateTime(date.year, date.month, date.day);
    _markDirty();
  }

  /// 「周次 + 星期」入口：折算成同一天再走 [pickDate]。
  ///
  /// 日历与周次只是两种选法，最终都只是一个日期，查询与回显口径完全一致，
  /// 因此不需要额外的「模式」状态。
  void selectWeekAndWeekday(int week, int weekday) {
    final startDate = semesterStartDate;
    if (startDate == null) return;
    pickDate(
      _dateOfWeek(
        startDate,
        week.clamp(minWeek, maxWeek),
        weekday.clamp(DateTime.monday, DateTime.sunday),
      ),
    );
  }

  /// 「查看全天排课」：退出「现在」的节次过滤，但留在今天。
  void showWholeDay() {
    if (!isNowMode) return;
    quickMode = ClassroomScheduleQuickMode.today;
    pickedDate = null;
    _markDirty();
  }

  /// 教室号筛选：只在已拿到的结果里做本地过滤，不发请求。
  void applyRoomFilter(String value) {
    final trimmed = value.trim();
    if (trimmed == roomFilter) return;
    roomFilter = trimmed;
    notifyListeners();
  }

  /// 节次范围（0–4，对应第一大节~第五大节；null = 该侧不限）。
  ///
  /// 它参与请求（`jc1`/`jc2`），因此和换楼、换日期一样走 [_markDirty]：
  /// 清空旧结果并让用户点「查询」，避免列表与条件对不上。
  /// 用户选反了（起 > 止）自动对调，不会出现「条件有效、列表却空」。
  void setSectionRange(int? start, int? end) {
    var low = start;
    var high = end;
    if (low != null && high != null && high < low) {
      final swap = low;
      low = high;
      high = swap;
    }
    if (low == sectionStartFilter && high == sectionEndFilter) return;
    sectionStartFilter = low;
    sectionEndFilter = high;
    _markDirty();
  }

  void clearFilters() {
    if (roomFilter.isEmpty) return;
    roomFilter = '';
    notifyListeners();
  }

  /// 用户点「查询」时执行；首次进入恢复上次选择后也会走一次。
  Future<void> query({bool force = false}) async {
    if (!canQuery) return;
    needsQuery = false;
    await _loadSchedule(force: force);
  }

  Future<void> refresh() async {
    if (!canQuery) return;
    await query(force: true);
  }

  /// 条件变了：清空上一次的结果，底部出现「查询」按钮。
  ///
  /// 保留旧结果会让列表与当前条件对不上（比如切到明天却还显示今天的课），
  /// 所以统一清空；教室号筛选也随之失效（结果没了，筛选无意义）。
  void _markDirty() {
    needsQuery = true;
    entries = const [];
    hasLoaded = false;
    loadedWeek = null;
    error = null;
    updateState(() {});
  }

  /// 教学楼列表加载失败后的重试（换校区走 [selectCampus]）。
  Future<void> retryBuildings() async {
    await _loadBuildings(force: true);
  }

  Future<void> _loadBuildings({bool force = false}) async {
    if (isDisposed || isGraduateAccount) return;
    final requestId = ++_requestId;
    updateState(() {
      isLoadingBuildings = true;
      buildingsError = null;
    });
    try {
      final list = await _repository.fetchBuildings(
        campusCode: campusCode,
        force: force,
      );
      if (isDisposed || requestId != _requestId) return;
      updateState(() {
        buildings = list;
        isLoadingBuildings = false;
        // 记忆里的楼栋可能已经不在列表里（教务调整过），清掉让它重新选。
        final stillExists = list.any(
          (building) => building.id == selectedBuildingId,
        );
        if (!stillExists) {
          selectedBuildingId = null;
          selectedBuildingName = null;
        }
      });
    } catch (error) {
      if (isDisposed || requestId != _requestId) return;
      updateState(() {
        isLoadingBuildings = false;
        buildingsError = _messageOf(error);
      });
    }
  }

  Future<void> _loadSchedule({bool force = false}) async {
    if (isDisposed || isGraduateAccount) return;
    final buildingId = selectedBuildingId;
    final semester = semesterName?.trim() ?? '';
    final week = targetWeek;
    if (buildingId == null) return;
    if (semester.isEmpty) {
      updateState(() {
        error = '当前学期信息缺失，请先同步课表';
      });
      return;
    }
    if (week == null || !isDateInRange) {
      updateState(() {
        error = '所选日期不在本学期第 $minWeek~$maxWeek 周范围内';
      });
      return;
    }

    final requestId = ++_requestId;
    updateState(() {
      isLoadingSchedule = true;
      error = null;
    });
    try {
      final result = await _repository.fetchSchedule(
        semesterName: semester,
        campusCode: campusCode,
        buildingId: buildingId,
        week: week,
        sectionStart: sectionQueryStart,
        sectionEnd: sectionQueryEnd,
        force: force,
      );
      if (isDisposed || requestId != _requestId) return;
      updateState(() {
        entries = result;
        isLoadingSchedule = false;
        hasLoaded = true;
        loadedWeek = week;
        lastLoadedAt = _now();
      });
    } catch (error) {
      if (isDisposed || requestId != _requestId) return;
      updateState(() {
        isLoadingSchedule = false;
        hasLoaded = true;
        entries = const [];
        loadedWeek = week;
        this.error = _messageOf(error);
      });
    }
  }

  static String _messageOf(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  /// 第 [week] 周星期 [weekday] 对应的日期（第 1 周周一为学期开始日期）。
  static DateTime _dateOfWeek(DateTime startDate, int week, int weekday) {
    final start = _dateOnly(startDate);
    return start.add(
      Duration(
        days: (week - minWeek) * 7 + weekday - DateTime.monday,
      ),
    );
  }

  /// 与空闲教室同一套学期约定：学期开始日期是第 1 周周一。
  static int _weekOfDate(DateTime startDate, DateTime day) {
    final start = _dateOnly(startDate);
    final target = _dateOnly(day);
    final offset = target.difference(start).inDays;
    return (offset ~/ 7 + 1).clamp(minWeek, maxWeek).toInt();
  }

  static bool _isDateInRange(DateTime startDate, DateTime day) {
    final start = _dateOnly(startDate);
    final target = _dateOnly(day);
    final offset = target.difference(start).inDays;
    final week = (offset / 7).floor() + 1;
    return week >= minWeek && week <= maxWeek;
  }
}
