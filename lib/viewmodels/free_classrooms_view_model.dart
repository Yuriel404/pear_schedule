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

  static const int _minWeek = 1;
  static const int _maxWeek = 25;

  String selectedCampus = campusBuildings.keys.first;
  String selectedBuilding = campusBuildings.values.first.first;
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
    final selectionSummary =
        '已选择 $selectedCampus / $selectedBuilding / ${selectedSections.isEmpty ? '未选择时间' : selectedSections.join('、')}';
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
        week: _currentWeek(),
        weekday: _now().weekday,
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
      return _minWeek;
    }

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

const _xwBuildingTokens = {
  '第一教学楼': ['I-', 'Ⅰ-', '一教'],
  '第二教学楼': ['II-', 'Ⅱ-', '二教'],
  '第三教学楼': ['III-', 'Ⅲ-', '三教'],
  '第四教学楼': ['IV-', 'Ⅳ-', 'IV-智'],
};
