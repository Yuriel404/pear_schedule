import '../models/agenda_entry.dart';
import '../repositories/agenda_repository.dart';
import 'view_model.dart';

/// 日程页的一个分组。
enum AgendaGroup { today, thisWeek, later, unscheduled, completed }

class AgendaGroupData {
  const AgendaGroupData(this.group, this.entries);

  final AgendaGroup group;
  final List<AgendaEntry> entries;

  String get label {
    switch (group) {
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
  late final Future<void> _pendingRestore;

  DateTime _selectedDate;
  bool _showCompleted = false;
  int _createdCounter = 0;

  /// 首帧能否读到存档（测试里用来等待 restore 完成）。
  Future<void> get ready => _pendingRestore;

  List<AgendaEntry> get entries => _repository.entries;

  DateTime get selectedDate => _selectedDate;

  DateTime get today => AgendaEntry.dayOnly(_now());

  bool get showCompleted => _showCompleted;

  set showCompleted(bool value) {
    if (_showCompleted == value) return;
    _showCompleted = value;
    notifyListeners();
  }

  /// 选中日期的全部条目（已排序）。
  List<AgendaEntry> get selectedDayEntries =>
      _repository.entriesOn(_selectedDate);

  /// 待落时间轴的条目：有日期且有时刻。
  ///
  /// 已完成的待办**保留**在时间轴上（划线显示），不隐藏。曾经把它过滤掉，
  /// 结果是「一打钩条目就消失」，看起来像被删了。
  List<AgendaEntry> get selectedDayTimedEntries {
    final list = selectedDayEntries
        .where((entry) => entry.isTimed)
        .toList();
    list.sort(AgendaEntry.compareEntries);
    return list;
  }

  /// 落在选中日期顶部固定区的条目：全天日程、没有时刻的当天待办。
  ///
  /// 已完成的同样保留，与时间轴保持一致。
  List<AgendaEntry> get selectedDayAllDayEntries {
    final list = selectedDayEntries
        .where((entry) => !entry.isTimed)
        .toList();
    list.sort(AgendaEntry.compareEntries);
    return list;
  }

  /// 未安排日期的待办。
  List<AgendaEntry> get unscheduledEntries => [
    for (final entry in entries)
      if (entry.isUnscheduled && !(entry.isTodo && entry.done)) entry,
  ];

  int get unfinishedTodoCount =>
      entries.where((entry) => entry.isTodo && !entry.done).length;

  int unfinishedTodoCountForCourse(String courseKey) =>
      _repository.unfinishedTodoCountForCourse(courseKey);

  /// 日程页的分组列表。空分组不返回。
  List<AgendaGroupData> buildGroups() {
    final today = this.today;
    // 本周的最后一天（周日）。weekday 为 1..7，周日当天算本周内。
    final weekEnd = today.add(Duration(days: 7 - today.weekday));
    final buckets = <AgendaGroup, List<AgendaEntry>>{
      for (final group in AgendaGroup.values) group: <AgendaEntry>[],
    };
    final sorted = [...entries]..sort(AgendaEntry.compareEntries);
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
      if (!day.isAfter(today)) {
        // 逾期未完成的条目归入「今天」，避免出现一个看不到的分组。
        buckets[AgendaGroup.today]!.add(entry);
      } else if (!day.isAfter(weekEnd)) {
        buckets[AgendaGroup.thisWeek]!.add(entry);
      } else {
        buckets[AgendaGroup.later]!.add(entry);
      }
    }
    final result = <AgendaGroupData>[];
    for (final group in AgendaGroup.values) {
      final list = buckets[group]!;
      if (list.isEmpty) continue;
      if (group == AgendaGroup.completed && !_showCompleted) continue;
      result.add(AgendaGroupData(group, list));
    }
    return result;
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

  Future<void> save(AgendaEntry entry) async {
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
    // 新条目落在别的日期时，把选中日期跟过去，避免"点保存后什么都没变"。
    final date = normalized.date;
    if (date != null && !AgendaEntry.isSameDay(date, _selectedDate)) {
      _selectedDate = AgendaEntry.dayOnly(date);
    }
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await _repository.remove(id);
    notifyListeners();
  }

  Future<void> toggleDone(String id) async {
    await _repository.toggleDone(id);
    notifyListeners();
  }

  Future<int> clearCompleted() async {
    final removed = await _repository.clearCompleted();
    if (removed > 0) notifyListeners();
    return removed;
  }

  @override
  void onDataChanged() {
    // 仓库是唯一数据源，这里只转发通知；选中日期不做联动，避免用户正在看的
    // 日期被别的写入（例如从课程详情里新建）悄悄改掉。
    super.onDataChanged();
  }
}
