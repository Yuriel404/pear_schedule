import 'dart:async';

import '../repositories/schedule_repository.dart';
import '../models/free_classroom_entry.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/classroom_repository.dart';

class FreeClassroomsViewModel extends ViewModel {
  final DateTime Function() _now;
  final ScheduleRepository _schedule;
  FreeClassroomsViewModel(
    this._account,
    this._schedule,
    this._settings,
    this._classrooms, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super([_account, _schedule, _settings]);
  final AccountRepository _account;
  final SettingsRepository _settings;
  final ClassroomRepository _classrooms;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  String? get semesterName => _schedule.semesterName;
  DateTime? get semesterStartDate => _settings.semesterStartDate;

  /// 实际生效的周次 / 星期：用户没选过就跟随今天。
  int get effectiveWeek {
    if (dateMode == FreeClassroomDateMode.date) {
      final startDate = semesterStartDate;
      if (startDate == null) return _currentWeek();
      return freeClassroomWeekOf(
        semesterStartDate: startDate,
        day: pickedDate ?? _now(),
      );
    }
    return selectedWeek ?? _currentWeek();
  }

  int get effectiveWeekday => dateMode == FreeClassroomDateMode.date
      ? (pickedDate ?? _now()).weekday
      : (selectedWeekday ?? _now().weekday);

  /// 实际查询的具体日期：
  /// - 日期模式：取所选日期（未选时跟随今天）；
  /// - 周次模式：由周次 + 星期折算；
  /// - 没设置学期开始日期时为 null。
  DateTime? get selectedDate {
    final startDate = semesterStartDate;
    if (startDate == null) return null;
    if (dateMode == FreeClassroomDateMode.date) {
      final date = pickedDate ?? _now();
      return DateTime(date.year, date.month, date.day);
    }
    return freeClassroomDate(
      semesterStartDate: startDate,
      week: effectiveWeek,
      weekday: effectiveWeekday,
    );
  }

  /// 日期模式下所选日期是否落在教务支持的周次范围内。
  ///
  /// 教务接口只认周次，第 [maxWeek] 周之后（或开学前）的日期没有对应周次，
  /// 这里提前拦下，避免静默夹到第 [maxWeek] 周查出一份不相干的结果。
  bool get isSelectedDateInRange {
    final startDate = semesterStartDate;
    final date = selectedDate;
    if (startDate == null || date == null) return true;
    return isFreeClassroomDateInRange(semesterStartDate: startDate, day: date);
  }

  /// 所选日期是不是今天（用于在日期后标注「今天」）。
  bool get isSelectedDayToday {
    final date = selectedDate;
    if (date == null) return false;
    final today = _now();
    return date.year == today.year &&
        date.month == today.month &&
        date.day == today.day;
  }

  /// 日期回显文案：`第 12 周  周三  10 月 28 日`；缺学期开始日期时只到星期。
  String get selectedDateLabel {
    final weekday = weekdayLabels[effectiveWeekday - minWeekday];
    final date = selectedDate;
    if (date == null) return '第 $effectiveWeek 周  $weekday';
    return '第 $effectiveWeek 周  $weekday  ${date.month} 月 ${date.day} 日';
  }

  Future<List<FreeClassroomEntry>> fetchFreeClassrooms({
    required String campusCode,
    required int week,
    required int weekday,
  }) {
    if (!isLoggedIn) throw Exception('当前未登录，请重新登录');
    if (isGraduateAccount) throw Exception('研究生暂不支持空闲教室查询');
    final semester = semesterName?.trim() ?? '';
    if (semester.isEmpty) throw Exception('当前学期信息缺失，请先同步课表');
    return _classrooms.fetch(
      semesterName: semester,
      campusCode: campusCode,
      week: week,
      weekday: weekday,
    );
  }

  static const int minWeek = 1;
  static const int maxWeek = 25;
  static const int minWeekday = DateTime.monday;
  static const int maxWeekday = DateTime.sunday;

  String selectedCampus = campusBuildings.keys.first;
  String selectedBuilding = campusBuildings.values.first.first;

  /// 查询日期的选择方式：按「周次 + 星期」还是按「具体月日」。
  FreeClassroomDateMode dateMode = FreeClassroomDateMode.week;

  /// 日期模式下显式选择的具体日期；null 表示跟随今天。
  ///
  /// 与 [selectedWeek] / [selectedWeekday] 的 null 语义一致：不选就每天按
  /// 当前日期重算，页面跨天不会停在昨天。
  DateTime? pickedDate;

  /// 查询的周次 / 星期（1 = 周一）。
  ///
  /// 为 null 表示「跟随今天」：每次查询都按当前日期重新推算，页面跨天也不会
  /// 停在昨天。用户显式选过之后固定为所选值。
  int? selectedWeek;
  int? selectedWeekday;

  // 默认不预选任何一节：让用户自己决定要查哪个时间段。
  final Set<String> selectedSections = {};
  String querySummary = '';
  bool isRefreshing = false;
  String? refreshError;
  bool hasQueried = false;
  DateTime? lastRefreshedAt;
  List<FreeClassroomEntry> results = const [];
  int _refreshRequestId = 0;
  String? _lastObservedSemesterName;
  bool? _lastObservedLoginState;
  bool _restoredLastSelection = false;

  /// 进入页面时恢复上次查询选择的校区/教学楼。
  ///
  /// 缓存不存在、校区已不在列表里、或教学楼不属于该校区时，
  /// 回退到默认值（第一个校区的第一栋楼）。
  void restoreLastSelection() {
    if (_restoredLastSelection) return;
    _restoredLastSelection = true;
    final campus = _settings.lastFreeClassroomCampus;
    final building = _settings.lastFreeClassroomBuilding;
    if (campus == null || !campusBuildings.containsKey(campus)) return;
    final buildings = campusBuildings[campus]!;
    selectedCampus = campus;
    selectedBuilding = building != null && buildings.contains(building)
        ? building
        : buildings.first;
    _refreshPreview();
    notifyListeners();
  }

  void _refreshPreview() {
    final dateText = isSelectedDayToday
        ? '$selectedDateLabel（今天）'
        : selectedDateLabel;
    final selectionSummary =
        '已选择 $selectedCampus / $selectedBuilding / $dateText / ${selectedSections.isEmpty ? '未选择时间' : selectedSections.join('、')}';
    if (isRefreshing) {
      querySummary = '正在刷新空闲教室数据\n$selectionSummary';
      return;
    }
    if (refreshError?.isNotEmpty ?? false) {
      querySummary = '刷新失败：$refreshError\n$selectionSummary';
      return;
    }
    if (hasQueried) {
      final refreshedText = lastRefreshedAt == null
          ? '已完成查询'
          : '已刷新 ${lastRefreshedAt!.hour.toString().padLeft(2, '0')}:${lastRefreshedAt!.minute.toString().padLeft(2, '0')}:${lastRefreshedAt!.second.toString().padLeft(2, '0')}';
      querySummary =
          '$refreshedText，找到 ${results.length} 间符合条件的空闲教室\n$selectionSummary';
      return;
    }
    querySummary = selectionSummary;
  }

  void _clearQueryResultState() {
    ++_refreshRequestId;
    isRefreshing = false;
    results = const [];
    hasQueried = false;
    refreshError = null;
    lastRefreshedAt = null;
  }

  void _handleStoreChanged() {
    final semesterChanged = _lastObservedSemesterName != semesterName;
    final loginStateChanged = _lastObservedLoginState != isLoggedIn;
    if (!semesterChanged && !loginStateChanged) {
      return;
    }
    _lastObservedSemesterName = semesterName;
    _lastObservedLoginState = isLoggedIn;
    if (isDisposed) {
      return;
    }
    updateState(() {
      _clearQueryResultState();
      _refreshPreview();
    });
  }

  Future<void> refreshFreeClassrooms() async {
    if (isDisposed || isGraduateAccount) {
      return;
    }

    final requestId = ++_refreshRequestId;
    if (dateMode == FreeClassroomDateMode.date) {
      if (semesterStartDate == null) {
        updateState(() {
          isRefreshing = false;
          hasQueried = true;
          results = const [];
          refreshError = '未设置学期开始日期，无法按日期查询（可在设置中同步）';
          lastRefreshedAt = null;
          _refreshPreview();
        });
        return;
      }
      if (!isSelectedDateInRange) {
        updateState(() {
          isRefreshing = false;
          hasQueried = true;
          results = const [];
          refreshError = '所选日期不在本学期第 $minWeek~$maxWeek 周范围内';
          lastRefreshedAt = null;
          _refreshPreview();
        });
        return;
      }
    }
    if (selectedSections.isEmpty) {
      updateState(() {
        isRefreshing = false;
        hasQueried = true;
        results = const [];
        refreshError = '请选择需要空闲教室的时间';
        lastRefreshedAt = null;
        _refreshPreview();
      });
      return;
    }

    // 记住这次查询的选择，下次进入页面时默认回显。
    unawaited(
      _settings.saveLastFreeClassroomSelection(
        campus: selectedCampus,
        building: selectedBuilding,
      ),
    );

    updateState(() {
      isRefreshing = true;
      hasQueried = true;
      results = const [];
      refreshError = null;
      _refreshPreview();
    });

    try {
      final entries = await fetchFreeClassrooms(
        campusCode: _campusCodeForLabel(selectedCampus),
        week: effectiveWeek,
        weekday: effectiveWeekday,
      );
      if (isDisposed || requestId != _refreshRequestId) {
        return;
      }
      final filteredResults = _applyFilters(entries);
      updateState(() {
        isRefreshing = false;
        refreshError = null;
        results = filteredResults;
        lastRefreshedAt = _now();
        _refreshPreview();
      });
    } catch (error) {
      if (isDisposed || requestId != _refreshRequestId) {
        return;
      }
      updateState(() {
        isRefreshing = false;
        results = const [];
        refreshError = error.toString().replaceFirst('Exception: ', '');
        _refreshPreview();
      });
    }
  }

  List<FreeClassroomEntry> _applyFilters(List<FreeClassroomEntry> entries) {
    final sections = selectedSections.toList(growable: false);
    final filtered = entries
        .where((entry) => _matchesSelectedBuilding(entry.roomName))
        .where((entry) => entry.isFreeForSections(sections))
        .toList();
    filtered.sort((left, right) => left.roomName.compareTo(right.roomName));
    return filtered;
  }

  bool _matchesSelectedBuilding(String roomName) {
    if (selectedCampus == '江阴校区') {
      return _resolveJiangyinBuilding(roomName) == selectedBuilding;
    }
    return _resolveXwBuilding(roomName) == selectedBuilding;
  }

  String? _resolveJiangyinBuilding(String roomName) {
    for (final building in campusBuildings['江阴校区']!) {
      final token = building.replaceAll('楼', '');
      if (roomName.startsWith('江阴$token')) {
        return building;
      }
    }
    return null;
  }

  String? _resolveXwBuilding(String roomName) {
    for (final entry in _xwBuildingTokens.entries) {
      for (final token in entry.value) {
        if (roomName.startsWith(token)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  /// 展示名 → 教务接口的校区编号（编号来自教务系统，保持不变）。
  String _campusCodeForLabel(String campusLabel) {
    switch (campusLabel) {
      case '钟山校区':
        return '01';
      case '江阴校区':
        return '4y';
      default:
        return '01';
    }
  }

  int _currentWeek() {
    final startDate = semesterStartDate;
    if (startDate == null) {
      return minWeek;
    }
    return freeClassroomWeekOf(semesterStartDate: startDate, day: _now());
  }

  @override
  void onDataChanged() {
    _handleStoreChanged();
    super.onDataChanged();
  }

  void selectCampus(String? value) {
    if (value == null || value == selectedCampus) return;
    selectedCampus = value;
    selectedBuilding = campusBuildings[value]!.first;
    _clearQueryResultState();
    _refreshPreview();
    notifyListeners();
  }

  void selectBuilding(String? value) {
    if (value == null) return;
    selectedBuilding = value;
    _clearQueryResultState();
    _refreshPreview();
    notifyListeners();
  }

  void selectWeek(int? value) {
    if (value == null) return;
    final week = value.clamp(minWeek, maxWeek).toInt();
    if (week == effectiveWeek) return;
    selectedWeek = week;
    _clearQueryResultState();
    _refreshPreview();
    notifyListeners();
  }

  void selectWeekday(int? value) {
    if (value == null) return;
    final weekday = value.clamp(minWeekday, maxWeekday).toInt();
    if (weekday == effectiveWeekday) return;
    selectedWeekday = weekday;
    _clearQueryResultState();
    _refreshPreview();
    notifyListeners();
  }

  /// 在「按周次」与「按日期」之间切换。
  ///
  /// 两种模式的选中项互相带入（周次 → 日期、日期 → 周次），切换后看到和
  /// 查到的仍是同一天；没有学期开始日期时无法把日期换算成周次，故不允许
  /// 进入日期模式。
  void selectDateMode(FreeClassroomDateMode mode) {
    if (mode == dateMode) return;
    if (mode == FreeClassroomDateMode.date) {
      if (semesterStartDate == null) return;
      // 注意顺序：selectedDate 依赖当前 dateMode，必须在赋值前取。
      pickedDate = selectedDate;
    } else {
      final date = pickedDate ?? _now();
      final startDate = semesterStartDate;
      if (startDate != null) {
        selectedWeek = freeClassroomWeekOf(
          semesterStartDate: startDate,
          day: date,
        );
      }
      selectedWeekday = date.weekday;
      pickedDate = null;
    }
    dateMode = mode;
    _clearQueryResultState();
    _refreshPreview();
    notifyListeners();
  }

  /// 选中某个具体日期（自动切到日期模式）。
  void selectDate(DateTime date) {
    if (semesterStartDate == null) return;
    pickedDate = DateTime(date.year, date.month, date.day);
    dateMode = FreeClassroomDateMode.date;
    _clearQueryResultState();
    if (!isSelectedDateInRange) {
      // 提前给出提示，而不是等用户点了查询才报错。
      refreshError = '所选日期不在本学期第 $minWeek~$maxWeek 周范围内';
    }
    _refreshPreview();
    notifyListeners();
  }

  /// 快捷日期：0 = 今天、1 = 明天、2 = 后天。
  void selectRelativeDate(int dayOffset) {
    final today = _now();
    selectDate(
      DateTime(
        today.year,
        today.month,
        today.day,
      ).add(Duration(days: dayOffset)),
    );
  }

  /// 某个日期是否就是当前命中的查询日期（用于快捷按钮高亮）。
  bool isDateSelected(DateTime date) {
    final current = selectedDate;
    if (current == null) return false;
    return current.year == date.year &&
        current.month == date.month &&
        current.day == date.day;
  }

  /// 快捷日期（0 = 今天、1 = 明天、2 = 后天）是否是当前命中的查询日期。
  bool isRelativeDateSelected(int dayOffset) {
    final today = _now();
    return isDateSelected(
      DateTime(
        today.year,
        today.month,
        today.day,
      ).add(Duration(days: dayOffset)),
    );
  }

  void selectSection(String section, bool selected) {
    if (selected) {
      selectedSections.add(section);
    } else {
      selectedSections.remove(section);
    }
    _clearQueryResultState();
    _refreshPreview();
    notifyListeners();
  }
}

/// 校区与教学楼（展示名）。孝陵卫校区已更名为钟山校区，
/// 教务接口仍用编号（见 [_campusCodeForLabel]），这里只改展示值。
const campusBuildings = {
  '钟山校区': ['第一教学楼', '第二教学楼', '第三教学楼', '第四教学楼'],
  '江阴校区': ['格物楼', '至善楼', '致道楼', '致理楼', '致新楼', '致源楼', '致远楼', '致真楼', '致知楼'],
};

const timeSections = ['第一大节', '第二大节', '第三大节', '第四大节', '第五大节', '中午'];

/// 星期文案，下标 0 对应周一（与 [DateTime.weekday] 的 1~7 对齐）。
const weekdayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/// 第 [week] 周星期 [weekday]（1 = 周一）对应的日期。
///
/// 学期开始日期约定为第 1 周周一（与课表头部日期、周次推算同源）。
DateTime freeClassroomDate({
  required DateTime semesterStartDate,
  required int week,
  required int weekday,
}) {
  final start = DateTime(
    semesterStartDate.year,
    semesterStartDate.month,
    semesterStartDate.day,
  );
  return start.add(
    Duration(
      days:
          (week - FreeClassroomsViewModel.minWeek) * 7 +
          weekday -
          FreeClassroomsViewModel.minWeekday,
    ),
  );
}

/// 某一天落在第几周：开学前算第 1 周，超出上限时夹到上限。
int freeClassroomWeekOf({
  required DateTime semesterStartDate,
  required DateTime day,
}) {
  final start = DateTime(
    semesterStartDate.year,
    semesterStartDate.month,
    semesterStartDate.day,
  );
  final target = DateTime(day.year, day.month, day.day);
  final dayOffset = target.difference(start).inDays;
  return (dayOffset ~/ 7 + 1)
      .clamp(FreeClassroomsViewModel.minWeek, FreeClassroomsViewModel.maxWeek)
      .toInt();
}

/// 某一天是否落在教务支持的周次范围（第 1~[FreeClassroomsViewModel.maxWeek]
/// 周）内。
///
/// 与 [freeClassroomWeekOf] 不同，这里不做夹取：开学前、或超过上限的日期
/// 都会返回 false，供 UI 禁用/提示，避免把用户选的日期静默换成别的周次。
bool isFreeClassroomDateInRange({
  required DateTime semesterStartDate,
  required DateTime day,
}) {
  final start = DateTime(
    semesterStartDate.year,
    semesterStartDate.month,
    semesterStartDate.day,
  );
  final target = DateTime(day.year, day.month, day.day);
  final dayOffset = target.difference(start).inDays;
  // 整除向下取整：开学前一天应落到第 0 周（越界），而不是第 1 周。
  final week = (dayOffset / 7).floor() + 1;
  return week >= FreeClassroomsViewModel.minWeek &&
      week <= FreeClassroomsViewModel.maxWeek;
}

/// 空闲教室的日期选择方式。
enum FreeClassroomDateMode {
  /// 按「周次 + 星期」选择。
  week,

  /// 按具体月日选择（由学期开始日期换算周次与星期）。
  date,
}

const _xwBuildingTokens = {
  '第一教学楼': ['I-', 'Ⅰ-', '一教'],
  '第二教学楼': ['II-', 'Ⅱ-', '二教'],
  '第三教学楼': ['III-', 'Ⅲ-', '三教'],
  '第四教学楼': ['IV-', 'Ⅳ-', 'IV-智'],
};
