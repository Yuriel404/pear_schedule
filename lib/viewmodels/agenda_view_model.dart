import 'dart:async';

import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';
import '../models/agenda_view_mode.dart';
import '../services/agenda_recurrence_engine.dart';
import '../repositories/agenda_repository.dart';
import 'view_model.dart';

/// 日程页的一个分组。
enum AgendaGroup { overdue, today, thisWeek, later, unscheduled, completed }

class AgendaGroupData {
  const AgendaGroupData(this.group, this.entries);

  final AgendaGroup group;
  final List<AgendaEntry> entries;

  String get label {
    switch (group) {
      case AgendaGroup.overdue:
        return '已逾期';
      case AgendaGroup.today:
        return '今天';
      case AgendaGroup.thisWeek:
        return '本周';
      case AgendaGroup.later:
        return '更晚';
      case AgendaGroup.unscheduled:
        return '未安排';
      case AgendaGroup.completed:
        return '已完成';
    }
  }
}

/// 保存结果。界面据此决定要不要提示「已保存至别的日期」。
class AgendaSaveResult {
  const AgendaSaveResult({required this.entry, required this.movedToOtherDay});

  final AgendaEntry entry;

  /// 条目落在了当前浏览日期之外。界面只提示，不替用户跳页。
  final bool movedToOtherDay;

  DateTime? get date => entry.date;
}

/// 一次拖拽改期的结果，供界面给出可撤销提示。
///
/// 普通条目直接覆盖；重复系列里的某一次会从系列中脱离成独立条目，原系列
/// 只取消那一天，因此撤回时要把新建条目删掉并恢复那一天的覆写。
class AgendaRescheduleResult {
  const AgendaRescheduleResult({
    required this.before,
    required this.after,
    this.detachedEntryId,
    this.seriesId,
    this.originalInstanceDateKey,
    this.previousOverride,
  });

  final AgendaEntry before;
  final AgendaEntry after;

  /// 重复实例被拆成独立条目时的新 id；普通条目为 null。
  final String? detachedEntryId;
  final String? seriesId;
  final String? originalInstanceDateKey;

  /// 移动前这一天已有的覆写（例如单独改过标题或完成状态），撤销时原样恢复。
  final AgendaRecurrenceOverride? previousOverride;

  bool get isDetachedInstance => detachedEntryId != null;
}

/// 日程与待办的界面状态。
///
/// 课程不在这个 ViewModel 里：课程属于课表仓库，日历视图由页面把「当天课程」
/// 传进来。这样日程模块不依赖教务数据，未登录时也能完整使用。
class AgendaViewModel extends ViewModel {
  AgendaViewModel(this._repository, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _selectedDate = AgendaEntry.dayOnly((now ?? DateTime.now)()),
      super([_repository]) {
    _pendingRestore = _repository.restore();
  }

  final AgendaRepository _repository;
  final DateTime Function() _now;

  /// 重复规则展开。系列本身只存一条记录，实例在查询时算出来。
  static const AgendaRecurrenceEngine _recurrence = AgendaRecurrenceEngine();
  late final Future<void> _pendingRestore;

  DateTime _selectedDate;
  // 默认显示已完成：勾选后条目原地划掉，用户能看见自己刚做完什么。
  // 曾默认隐藏，结果是「一打钩就消失」，看起来像被删了。
  bool _showCompleted = true;
  int _createdCounter = 0;

  /// 首帧能否读到存档（测试里用来等待 restore 完成）。
  Future<void> get ready => _pendingRestore;

  List<AgendaEntry> get entries => _repository.entries;

  DateTime get selectedDate => _selectedDate;

  DateTime get today => AgendaEntry.dayOnly(_now());

  /// 日程页的呈现方式，持久化在仓库里。
  AgendaViewMode get viewMode => _repository.viewMode;

  Future<void> setViewMode(AgendaViewMode mode) =>
      _repository.setViewMode(mode);

  /// 月视图密度，跟随仓库的界面偏好持久化。
  AgendaCalendarDensity get calendarDensity => _repository.calendarDensity;

  Future<void> setCalendarDensity(AgendaCalendarDensity density) =>
      _repository.setCalendarDensity(density);

  bool get showCompleted => _showCompleted;

  set showCompleted(bool value) {
    if (_showCompleted == value) return;
    _showCompleted = value;
    notifyListeners();
  }

  /// 把重复系列展开到某个区间。区间两端都含。
  List<AgendaEntry> entriesBetween(DateTime from, DateTime to) =>
      _recurrence.expand(
        _repository.entries,
        from: from,
        to: to,
        overrides: _repository.overrideIndex,
      );

  /// 选中日期的全部条目（已排序）。重复系列在这一天有实例时按实例出现。
  List<AgendaEntry> get selectedDayEntries => dayEntriesOn(_selectedDate);

  /// 某一天的全部条目。左右滑日时相邻页也要按自己的日期取数，
  /// 不能依赖当前选中日期。
  List<AgendaEntry> dayEntriesOn(DateTime date) {
    final day = AgendaEntry.dayOnly(date);
    return entriesBetween(day, day);
  }

  /// 某天有日期且有时刻的条目。
  ///
  /// 这里**不过滤**已完成待办：单日视图要按 `showCompleted` 决定它们的去向。
  /// 实际渲染时，`DayAgendaView` 会把已完成的待办抽到顶部折叠行，
  /// 时间轴上只画未完成的条目。
  List<AgendaEntry> timedEntriesOn(DateTime date) {
    final list = dayEntriesOn(date).where((entry) => entry.isTimed).toList();
    list.sort(AgendaEntry.compareEntries);
    return list;
  }

  /// 选中日期的时间轴条目。
  List<AgendaEntry> get selectedDayTimedEntries =>
      timedEntriesOn(_selectedDate);

  /// 某天顶部固定区的候选：全天日程、没有时刻的当天待办。
  ///
  /// 同样不过滤已完成待办，由 `DayAgendaView` 按 `showCompleted` 分流：
  /// 已完成的进顶部折叠行，其余才画成普通行。
  List<AgendaEntry> allDayEntriesOn(DateTime date) {
    final list = dayEntriesOn(date).where((entry) => !entry.isTimed).toList();
    list.sort(AgendaEntry.compareEntries);
    return list;
  }

  /// 选中日期顶部固定区的候选。
  List<AgendaEntry> get selectedDayAllDayEntries =>
      allDayEntriesOn(_selectedDate);

  /// 某天跨零点、从昨天延续过来的日程。
  ///
  /// 单日视图把它渲染成 00:00 到结束时刻的一段，块上标明接昨日；
  /// 存储仍然是前一天的一条记录，不复制数据。
  List<AgendaEntry> previousNightEntriesOn(DateTime date) {
    final day = AgendaEntry.dayOnly(date);
    final previous = AgendaEntry.dayOnly(day.subtract(const Duration(days: 1)));
    return [
      for (final entry in entriesBetween(previous, previous))
        if (entry.crossesMidnight) entry,
    ];
  }

  /// 选中日期前一天延续到当天的日程。
  List<AgendaEntry> get selectedDayPreviousNightEntries =>
      previousNightEntriesOn(_selectedDate);

  /// 当天已完成的待办。单日视图把它们集中放在顶部，不占时间轴列宽。
  List<AgendaEntry> get selectedDayCompletedTodos => [
    for (final entry in selectedDayEntries)
      if (entry.isTodo && entry.done) entry,
  ];

  /// 未安排日期的待办。
  List<AgendaEntry> get unscheduledEntries => [
    for (final entry in entries)
      if (entry.isUnscheduled && !(entry.isTodo && entry.done)) entry,
  ];

  int get unfinishedTodoCount =>
      entries.where((entry) => entry.isTodo && !entry.done).length;

  int unfinishedTodoCountForCourse(String courseKey) =>
      _repository.unfinishedTodoCountForCourse(courseKey);

  /// 某门课未过期的日程条数，用于课程卡上的第二个圆点。
  int upcomingEventCountForCourse(String courseKey) =>
      _repository.upcomingEventCountForCourse(courseKey, today);

  /// 日程页的分组列表。空分组不返回。
  List<AgendaGroupData> buildGroups() {
    final today = this.today;
    // 本周的最后一天（周日）。weekday 为 1..7，周日当天算本周内。
    final weekEnd = today.add(Duration(days: 7 - today.weekday));
    final buckets = <AgendaGroup, List<AgendaEntry>>{
      for (final group in AgendaGroup.values) group: <AgendaEntry>[],
    };
    // 重复系列要展开成实例才能分组。区间取前后一年半：
    // 往前覆盖逾期，往后覆盖「更晚」，再远的内容用搜索找。
    final sorted = [
      ...entriesBetween(
        today.subtract(const Duration(days: 540)),
        today.add(const Duration(days: 540)),
      ),
      // 没有日期的条目不属于任何区间，但它们必须出现在「未安排」里。
      for (final entry in _repository.entries)
        if (entry.date == null) entry,
    ]..sort(AgendaEntry.compareEntries);
    for (final entry in sorted) {
      if (entry.isTodo && entry.done) {
        buckets[AgendaGroup.completed]!.add(entry);
        continue;
      }
      final date = entry.date;
      if (date == null) {
        buckets[AgendaGroup.unscheduled]!.add(entry);
        continue;
      }
      final day = AgendaEntry.dayOnly(date);
      if (day.isBefore(today)) {
        // 只有「未完成的待办」算逾期，单独成组。
        // 已过去的日程不进逾期也不留在「今天」：日程没有完成状态，
        // 过期只表示时间已过，从默认清单里自然退出（时间轴回翻仍可查看）。
        if (entry.isTodo) {
          buckets[AgendaGroup.overdue]!.add(entry);
        }
      } else if (AgendaEntry.isSameDay(day, today)) {
        buckets[AgendaGroup.today]!.add(entry);
      } else if (!day.isAfter(weekEnd)) {
        buckets[AgendaGroup.thisWeek]!.add(entry);
      } else {
        buckets[AgendaGroup.later]!.add(entry);
      }
    }
    // 已完成按完成时间倒序：最近做完的排最前，符合「刚才那条在哪」的查找习惯。
    buckets[AgendaGroup.completed]!.sort((left, right) {
      final leftAt = left.completedAt ?? left.createdAt;
      final rightAt = right.completedAt ?? right.createdAt;
      return rightAt.compareTo(leftAt);
    });
    final result = <AgendaGroupData>[];
    for (final group in AgendaGroup.values) {
      final list = buckets[group]!;
      if (list.isEmpty) continue;
      if (group == AgendaGroup.completed && !_showCompleted) continue;
      result.add(AgendaGroupData(group, list));
    }
    return result;
  }

  /// 逾期未完成的待办（按原日期从早到晚），用于日视图与课表托盘置顶。
  List<AgendaEntry> get overdueTodoEntries {
    final list = [
      for (final entry in entries)
        if (_isOverdue(entry)) entry,
    ];
    list.sort(AgendaEntry.compareEntries);
    return list;
  }

  /// 逾期未完成的待办条数。
  int get overdueTodoCount => overdueTodoEntries.length;

  /// 某门课是否有逾期未完成的待办，用于课程卡圆点换成警示色。
  bool hasOverdueTodoForCourse(String courseKey) {
    if (courseKey.trim().isEmpty) return false;
    return entries.any(
      (entry) => entry.courseKey == courseKey && _isOverdue(entry),
    );
  }

  bool _isOverdue(AgendaEntry entry) {
    final date = entry.date;
    if (date == null || !entry.isTodo || entry.done) return false;
    return AgendaEntry.dayOnly(date).isBefore(today);
  }

  /// 上一次批量顺延前的快照，供撤销使用。
  List<AgendaEntry> _lastOverdueShift = const [];

  /// 把全部逾期未完成待办顺延到今天，返回条数。
  Future<int> shiftOverdueToToday() async {
    final overdue = [
      for (final entry in entries)
        if (_isOverdue(entry)) entry,
    ];
    if (overdue.isEmpty) return 0;
    final today = this.today;
    _lastOverdueShift = overdue;
    for (final entry in overdue) {
      await _repository.upsert(entry.copyWith(date: today));
    }
    notifyListeners();
    return overdue.length;
  }

  /// 撤销上一次顺延，返回恢复条数。
  Future<int> undoOverdueShift() async {
    final snapshot = _lastOverdueShift;
    if (snapshot.isEmpty) return 0;
    _lastOverdueShift = const [];
    for (final entry in snapshot) {
      await _repository.upsert(entry);
    }
    notifyListeners();
    return snapshot.length;
  }

  void selectDate(DateTime date) {
    final next = AgendaEntry.dayOnly(date);
    if (AgendaEntry.isSameDay(next, _selectedDate)) return;
    updateState(() => _selectedDate = next);
  }

  void shiftDay(int delta) {
    if (delta == 0) return;
    selectDate(_selectedDate.add(Duration(days: delta)));
  }

  void goToToday() => selectDate(today);

  /// 从通知深链进来时要高亮的那条。几秒后自动清掉，只做一次性提示。
  String? _highlightEntryId;
  String? get highlightEntryId => _highlightEntryId;
  Timer? _highlightTimer;

  /// 定位到某条并高亮。通知点击走这里。
  void focusEntry(String entryId) {
    _highlightEntryId = entryId;
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 4), () {
      _highlightEntryId = null;
      notifyListeners();
    });
    notifyListeners();
  }

  /// 新条目的稳定标识。
  String newId() {
    _createdCounter += 1;
    return 'agenda-${_now().microsecondsSinceEpoch}-$_createdCounter';
  }

  /// 新建日程时的默认值：从 [startMinute] 开始，长 60 分钟。
  AgendaEntry draftEvent({
    DateTime? date,
    int? startMinute,
    String courseKey = '',
    String courseTitle = '',
  }) {
    final day = date ?? _selectedDate;
    final start = startMinute;
    return AgendaEntry(
      id: newId(),
      kind: AgendaEntryKind.event,
      title: '',
      date: AgendaEntry.dayOnly(day),
      startMinute: start,
      endMinute: start == null ? null : (start + 60).clamp(0, 24 * 60),
      courseKey: courseKey,
      courseTitle: courseTitle,
      createdAt: _now(),
    );
  }

  /// 新建待办时的默认值：默认落在选中日期、不带时刻。
  ///
  /// 需要「未安排」的待办时，编辑器里可以把日期清空。
  AgendaEntry draftTodo({
    DateTime? date,
    int? dueMinute,
    String courseKey = '',
    String courseTitle = '',
  }) {
    final day = date ?? _selectedDate;
    return AgendaEntry(
      id: newId(),
      kind: AgendaEntryKind.todo,
      title: '',
      date: AgendaEntry.dayOnly(day),
      startMinute: dueMinute,
      courseKey: courseKey,
      courseTitle: courseTitle,
      createdAt: _now(),
    );
  }

  /// 保存条目。
  ///
  /// 不再修改 [selectedDate]：用户在「今天」顺手记一条下周的事，页面不应该
  /// 自己跳走。落在别的日期时通过返回值告诉界面，由界面弹提示并提供跳转。
  Future<AgendaSaveResult> save(AgendaEntry entry) async {
    final title = entry.title.trim();
    if (title.isEmpty) throw const FormatException('请输入标题');
    var normalized = entry.copyWith(title: title, note: entry.note.trim());
    // 日程必须有日期；因为编辑器不允许清空，这里只做兜底，避免存下看不到的条目。
    if (normalized.isEvent && normalized.date == null) {
      normalized = normalized.copyWith(date: _selectedDate);
    }
    if (normalized.isEvent && normalized.allDay) {
      normalized = normalized.copyWith(
        clearStartMinute: true,
        clearEndMinute: true,
      );
    }
    if (normalized.isEvent && normalized.startMinute == null) {
      normalized = normalized.copyWith(allDay: true);
    }
    if (normalized.isTodo) {
      normalized = normalized.copyWith(clearEndMinute: true, allDay: false);
    }
    await _repository.upsert(normalized);
    final date = normalized.date;
    final moved = date != null && !AgendaEntry.isSameDay(date, _selectedDate);
    notifyListeners();
    return AgendaSaveResult(entry: normalized, movedToOtherDay: moved);
  }

  /// 把带时刻的日程 / 待办拖到新的日期与时间。
  ///
  /// - 普通条目直接覆盖日期与起止时刻。
  /// - 重复系列里的某一次：取消原日期那一次，并在新位置生成一条不重复的
  ///   独立条目。这样不会悄悄改掉整个系列，也不会丢掉这一次的临时改动。
  /// - 返回 null 表示位置没有变化，界面不必写库或弹提示。
  Future<AgendaRescheduleResult?> rescheduleEntry(
    AgendaEntry entry, {
    required DateTime date,
    required int startMinute,
    required int endMinute,
  }) async {
    final day = AgendaEntry.dayOnly(date);
    final start = startMinute.clamp(0, 24 * 60 - 1).toInt();
    final int? end = entry.isTodo
        ? null
        : endMinute.clamp(start + 15, 48 * 60).toInt();
    final unchanged =
        entry.date != null &&
        AgendaEntry.isSameDay(entry.date!, day) &&
        entry.startMinute == start &&
        !entry.allDay &&
        (entry.isTodo || entry.effectiveEndMinute == end);
    if (unchanged) return null;

    final instanceDateKey = recurringInstanceDateKeyOf(entry.id);
    if (instanceDateKey.isNotEmpty) {
      final seriesId = recurringSeriesIdOf(entry.id);
      final previousOverride =
          _repository.overrideIndex[seriesId]?[instanceDateKey];
      final detachedId = newId();
      final after = AgendaEntry(
        id: detachedId,
        kind: entry.kind,
        title: entry.title,
        note: entry.note,
        location: entry.location,
        date: day,
        startMinute: start,
        endMinute: end,
        done: entry.done,
        courseKey: entry.courseKey,
        courseTitle: entry.courseTitle,
        createdAt: entry.createdAt,
        completedAt: entry.completedAt,
        deadline: entry.deadline,
        reminderOffsets: entry.reminderOffsets,
        updatedAt: _now(),
      );
      final now = _now();
      await _repository.upsertOverride(
        AgendaRecurrenceOverride(
          entryId: seriesId,
          instanceDateKey: instanceDateKey,
          cancelled: true,
          updatedAt: now,
        ),
      );
      await _repository.upsert(after);
      notifyListeners();
      return AgendaRescheduleResult(
        before: entry,
        after: after,
        detachedEntryId: detachedId,
        seriesId: seriesId,
        originalInstanceDateKey: instanceDateKey,
        previousOverride: previousOverride,
      );
    }

    final after = entry.copyWith(
      date: day,
      startMinute: start,
      endMinute: end,
      allDay: false,
      clearEndMinute: entry.isTodo,
    );
    await _repository.upsert(after);
    notifyListeners();
    return AgendaRescheduleResult(before: entry, after: after);
  }

  /// 撤销拖拽改期。
  Future<void> undoReschedule(AgendaRescheduleResult change) async {
    final detachedId = change.detachedEntryId;
    if (detachedId != null) {
      await _repository.remove(detachedId);
      final previous = change.previousOverride;
      if (previous != null) {
        await _repository.upsertOverride(previous);
      } else {
        await _repository.removeOverride(
          change.seriesId!,
          change.originalInstanceDateKey!,
        );
      }
    } else {
      await _repository.upsert(change.before);
    }
    notifyListeners();
  }

  /// 删除。重复实例走「取消这一次」，系列走「删除整条系列」。
  Future<void> remove(String id) async {
    final instanceDate = recurringInstanceDateKeyOf(id);
    if (instanceDate.isNotEmpty) {
      final now = _now();
      await _repository.upsertOverride(
        AgendaRecurrenceOverride(
          entryId: recurringSeriesIdOf(id),
          instanceDateKey: instanceDate,
          cancelled: true,
          updatedAt: now,
        ),
      );
      notifyListeners();
      return;
    }
    await _repository.remove(id);
    await _repository.removeOverridesForEntry(id);
    notifyListeners();
  }

  /// 撤销删除。实例的「删除」是取消这一次，撤销就是把那条覆写照旧恢复。
  Future<void> restoreDeleted(Iterable<String> ids) async {
    final seriesIds = <String>[];
    for (final id in ids) {
      final instanceDate = recurringInstanceDateKeyOf(id);
      if (instanceDate.isEmpty) continue;
      await _repository.removeOverride(recurringSeriesIdOf(id), instanceDate);
      seriesIds.add(id);
    }
    final plain = [
      for (final id in ids)
        if (!seriesIds.contains(id)) id,
    ];
    if (plain.isNotEmpty) {
      await _repository.restoreDeleted(plain);
    }
    notifyListeners();
  }

  /// 当前已完成待办的 id。清空前先取一份，撤销时按 id 恢复。
  List<String> get completedTodoIds => [
    for (final entry in entries)
      if (entry.isTodo && entry.done) entry.id,
  ];

  /// 勾选 / 取消勾选。重复实例的完成状态写成这一天的覆写，系列定义不动。
  Future<void> toggleDone(String id) async {
    final instanceDate = recurringInstanceDateKeyOf(id);
    if (instanceDate.isNotEmpty) {
      final current = selectedDayEntries
          .where((entry) => entry.id == id)
          .firstOrNull;
      final done = !(current?.done ?? false);
      final now = _now();
      await _repository.upsertOverride(
        AgendaRecurrenceOverride(
          entryId: recurringSeriesIdOf(id),
          instanceDateKey: instanceDate,
          done: done,
          completedAt: done ? now : null,
          updatedAt: now,
        ),
      );
      notifyListeners();
      return;
    }
    await _repository.toggleDone(id);
    notifyListeners();
  }

  Future<int> clearCompleted() async {
    final removed = await _repository.clearCompleted();
    if (removed > 0) notifyListeners();
    return removed;
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    super.dispose();
  }

  @override
  void onDataChanged() {
    // 仓库是唯一数据源，这里只转发通知；选中日期不做联动，避免用户正在看的
    // 日期被别的写入（例如从课程详情里新建）悄悄改掉。
    super.onDataChanged();
  }
}
