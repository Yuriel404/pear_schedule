import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/agenda_entry.dart';
import '../models/agenda_view_mode.dart';
import '../services/preferences_service.dart';
import 'repository.dart';

/// 日程与待办的本地存档。
///
/// 与课表仓库不同，这份数据**不按学号分档**：日程是用户自己写的内容，
/// 未登录也要能用，换号时不应该消失。它也不参与「清除远程缓存」。
abstract class AgendaRepository extends Repository {
  /// 全部条目，已按日期与时刻排序。
  List<AgendaEntry> get entries;

  Future<void> restore();

  /// 新增或按 id 覆盖一条。
  Future<void> upsert(AgendaEntry entry);

  Future<void> remove(String id);

  /// 勾选 / 取消勾选一条待办。
  Future<void> toggleDone(String id, {DateTime? now});

  /// 删除全部已完成待办，返回删除条数。
  Future<int> clearCompleted();

  /// 某一天的条目。
  List<AgendaEntry> entriesOn(DateTime date);

  /// 某门课未完成的待办条数。
  int unfinishedTodoCountForCourse(String courseKey);

  /// 某门课未过期的日程条数。已过去的日程不再提示，避免课表长期挂着圆点。
  int upcomingEventCountForCourse(String courseKey, DateTime today);

  /// 日程页上次使用的呈现方式。
  AgendaViewMode get viewMode;

  Future<void> setViewMode(AgendaViewMode mode);
}

class LocalAgendaRepository extends AgendaRepository {
  LocalAgendaRepository(this._storage);

  final PreferencesService _storage;
  List<AgendaEntry> _entries = const [];
  AgendaViewMode _viewMode = AgendaViewMode.timeline;
  bool _restored = false;

  /// 存档键。结构变更时新建 `_v2` 并迁移，不要在 `_v1` 上改字段语义。
  static const String storageKey = 'agenda_entries_v1';

  /// 呈现方式的偏好键。与条目分开存：它是一条界面偏好，不影响数据。
  static const String viewModeKey = 'agenda_view_mode';

  @override
  List<AgendaEntry> get entries => List.unmodifiable(_entries);

  @visibleForTesting
  bool get isRestored => _restored;

  @override
  Future<void> restore() async {
    final prefs = await _storage.open();
    _entries = AgendaEntry.decodeAll(prefs.getString(storageKey));
    _viewMode = AgendaViewMode.values.firstWhere(
      (value) => value.name == prefs.getString(viewModeKey),
      orElse: () => AgendaViewMode.timeline,
    );
    _restored = true;
    notifyListeners();
  }

  @override
  Future<void> upsert(AgendaEntry entry) async {
    final next = [..._entries];
    final index = next.indexWhere((item) => item.id == entry.id);
    if (index >= 0) {
      next[index] = entry;
    } else {
      next.add(entry);
    }
    next.sort(AgendaEntry.compareEntries);
    await _commit(next);
  }

  @override
  Future<void> remove(String id) async {
    final next = _entries.where((item) => item.id != id).toList();
    if (next.length == _entries.length) return;
    await _commit(next);
  }

  @override
  Future<void> toggleDone(String id, {DateTime? now}) async {
    final index = _entries.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final entry = _entries[index];
    if (!entry.isTodo) return;
    final stamp = now ?? DateTime.now();
    final done = !entry.done;
    final next = [..._entries];
    next[index] = entry.copyWith(
      done: done,
      completedAt: done ? stamp : null,
      clearCompletedAt: !done,
    );
    await _commit(next);
  }

  @override
  Future<int> clearCompleted() async {
    final remaining = _entries
        .where((item) => !(item.isTodo && item.done))
        .toList();
    final removed = _entries.length - remaining.length;
    if (removed == 0) return 0;
    await _commit(remaining);
    return removed;
  }

  @override
  List<AgendaEntry> entriesOn(DateTime date) {
    final target = AgendaEntry.dayOnly(date);
    return [
      for (final entry in _entries)
        if (entry.date != null && AgendaEntry.isSameDay(entry.date!, target))
          entry,
    ];
  }

  @override
  int unfinishedTodoCountForCourse(String courseKey) {
    final key = courseKey.trim();
    if (key.isEmpty) return 0;
    return _entries
        .where((item) => item.isTodo && !item.done && item.courseKey == key)
        .length;
  }

  @override
  int upcomingEventCountForCourse(String courseKey, DateTime today) {
    final key = courseKey.trim();
    if (key.isEmpty) return 0;
    final day = AgendaEntry.dayOnly(today);
    return _entries.where((item) {
      if (!item.isEvent || item.courseKey != key) return false;
      final date = item.date;
      return date == null || !AgendaEntry.dayOnly(date).isBefore(day);
    }).length;
  }

  @override
  AgendaViewMode get viewMode => _viewMode;

  @override
  Future<void> setViewMode(AgendaViewMode mode) async {
    if (_viewMode == mode) return;
    _viewMode = mode;
    notifyListeners();
    final prefs = await _storage.open();
    await prefs.setString(viewModeKey, mode.name);
  }

  Future<void> _commit(List<AgendaEntry> next) async {
    _entries = next;
    notifyListeners();
    // 写盘失败不回滚内存：界面已经按新值渲染，回滚只会让用户看到「点了没反应」。
    // 下一次写入会带上当前内存里的完整列表。
    final prefs = await _storage.open();
    final encoded = AgendaEntry.encodeAll(next);
    if (encoded.isEmpty) {
      await prefs.remove(storageKey);
      return;
    }
    await prefs.setString(storageKey, encoded);
  }
}

/// 测试与备份恢复用的内存实现。
class MemoryAgendaRepository extends AgendaRepository {
  MemoryAgendaRepository([List<AgendaEntry> initial = const []])
    : _entries = [...initial]..sort(AgendaEntry.compareEntries);

  List<AgendaEntry> _entries;

  @override
  List<AgendaEntry> get entries => List.unmodifiable(_entries);

  @override
  Future<void> restore() async {}

  @override
  Future<void> upsert(AgendaEntry entry) async {
    final next = [..._entries];
    final index = next.indexWhere((item) => item.id == entry.id);
    if (index >= 0) {
      next[index] = entry;
    } else {
      next.add(entry);
    }
    next.sort(AgendaEntry.compareEntries);
    _entries = next;
    notifyListeners();
  }

  @override
  Future<void> remove(String id) async {
    _entries = _entries.where((item) => item.id != id).toList();
    notifyListeners();
  }

  @override
  Future<void> toggleDone(String id, {DateTime? now}) async {
    final index = _entries.indexWhere((item) => item.id == id);
    if (index < 0 || !_entries[index].isTodo) return;
    final entry = _entries[index];
    final done = !entry.done;
    final next = [..._entries];
    next[index] = entry.copyWith(
      done: done,
      completedAt: done ? (now ?? DateTime.now()) : null,
      clearCompletedAt: !done,
    );
    _entries = next;
    notifyListeners();
  }

  @override
  Future<int> clearCompleted() async {
    final remaining = _entries
        .where((item) => !(item.isTodo && item.done))
        .toList();
    final removed = _entries.length - remaining.length;
    if (removed == 0) return 0;
    _entries = remaining;
    notifyListeners();
    return removed;
  }

  @override
  List<AgendaEntry> entriesOn(DateTime date) {
    final target = AgendaEntry.dayOnly(date);
    return [
      for (final entry in _entries)
        if (entry.date != null && AgendaEntry.isSameDay(entry.date!, target))
          entry,
    ];
  }

  @override
  int unfinishedTodoCountForCourse(String courseKey) {
    final key = courseKey.trim();
    if (key.isEmpty) return 0;
    return _entries
        .where((item) => item.isTodo && !item.done && item.courseKey == key)
        .length;
  }

  @override
  int upcomingEventCountForCourse(String courseKey, DateTime today) {
    final key = courseKey.trim();
    if (key.isEmpty) return 0;
    final day = AgendaEntry.dayOnly(today);
    return _entries.where((item) {
      if (!item.isEvent || item.courseKey != key) return false;
      final date = item.date;
      return date == null || !AgendaEntry.dayOnly(date).isBefore(day);
    }).length;
  }

  @override
  AgendaViewMode viewMode = AgendaViewMode.timeline;

  @override
  Future<void> setViewMode(AgendaViewMode mode) async {
    if (viewMode == mode) return;
    viewMode = mode;
    notifyListeners();
  }
}

/// 供备份 / 调试查看的 JSON 文本。
String encodeAgendaForExport(List<AgendaEntry> entries) =>
    const JsonEncoder.withIndent('  ').convert([
      for (final entry in entries) entry.toJson(),
    ]);
