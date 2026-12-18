import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';
import '../models/agenda_view_mode.dart';
import 'repository.dart';

/// 数据分区标识。
///
/// 日程按分区隔离：正式学号一档，未登录用 [guest]，演示会话用 [demo]。
/// 换号只换分区，不同分区之间不共享任何一行。
abstract final class AgendaAccounts {
  /// 未登录时的分区。
  static const String guest = 'guest';

  /// 演示会话的分区。不参与旧数据迁移，退出演示或清理时整档删除。
  static const String demo = 'demo';

  /// 把账号状态折算成分区名。
  static String of({required bool demoActive, String? username}) {
    if (demoActive) return demo;
    final id = username?.trim() ?? '';
    return id.isEmpty ? guest : id;
  }
}

/// 日程与待办仓库的统一接口。
///
/// 具体存储有两种实现：移动端与桌面端走 Drift（`DriftAgendaRepository`），
/// Web 端走 SharedPreferences（`PreferencesAgendaRepository`）。所有业务规则
/// （排序、软删除、计数、跨分区合并）都写在 [AgendaRepository] 里，两个实现
/// 只负责「怎么读写当前分区的全部行」，因此行为天然一致。
abstract class AgendaRepository extends Repository {
  AgendaRepository({required String accountId, DateTime Function()? now})
    : _accountId = accountId,
      _now = now ?? DateTime.now;

  final DateTime Function() _now;
  String _accountId;

  List<AgendaEntry> _rows = const [];
  List<AgendaEntry> _entries = const [];
  List<AgendaRecurrenceOverride> _overrides = const [];
  AgendaViewMode _viewMode = AgendaViewMode.timeline;
  AgendaCalendarDensity _calendarDensity = AgendaCalendarDensity.comfortable;
  bool _loaded = false;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// 墓碑保留时长。超过这个时间的软删除记录在下一次载入时清掉，
  /// 既保证撤销窗口，又不让存档无限增长。
  static const Duration tombstoneRetention = Duration(days: 30);

  /// 当前数据分区。
  String get accountId => _accountId;

  /// 未软删除的条目，已按日期与时刻排序。
  List<AgendaEntry> get entries => List.unmodifiable(_entries);

  /// 当前分区的全部行，含软删除。撤销、回收站与同步需要它。
  ///
  /// 与 [entries] 的区别只在软删除：界面常规列表一律用 [entries]。
  List<AgendaEntry> get rows => List.unmodifiable(_rows);

  /// 数据变化通知。与 [ChangeNotifier] 并存：界面用监听，服务层用流。
  Stream<void> get changes => _changes.stream;

  /// 重复系列的「单次覆写」。键为 `<系列 id>@<日期键>`，查询实例时按它合并。
  List<AgendaRecurrenceOverride> get overrides => List.unmodifiable(_overrides);

  Map<String, Map<String, AgendaRecurrenceOverride>> get overrideIndex {
    final index = <String, Map<String, AgendaRecurrenceOverride>>{};
    for (final item in _overrides) {
      index.putIfAbsent(item.entryId, () => {})[item.instanceDateKey] = item;
    }
    return index;
  }

  AgendaViewMode get viewMode => _viewMode;

  AgendaCalendarDensity get calendarDensity => _calendarDensity;

  bool get isLoaded => _loaded;

  // ---------------------------------------------------------------------------
  // 存储原语：两个实现各自给出，语义完全相同。
  // ---------------------------------------------------------------------------

  /// 读取某个分区的全部行（含软删除）。
  @protected
  Future<List<AgendaEntry>> readRows(String accountId);

  /// 用 [rows] 完整覆盖某个分区的行集合。
  @protected
  Future<void> writeRows(String accountId, List<AgendaEntry> rows);

  /// 删除某个分区的全部行。
  @protected
  Future<void> deleteRows(String accountId);

  /// 读取某个分区的单次覆写。
  @protected
  Future<List<AgendaRecurrenceOverride>> readOverrides(String accountId);

  /// 用 [overrides] 完整覆盖某个分区的单次覆写。
  @protected
  Future<void> writeOverrides(
    String accountId,
    List<AgendaRecurrenceOverride> overrides,
  );

  @protected
  Future<AgendaViewMode> readViewMode();

  @protected
  Future<void> writeViewModeValue(AgendaViewMode mode);

  /// 月视图密度。默认实现给舒适档，具体仓库可在偏好里持久化。
  @protected
  Future<AgendaCalendarDensity> readCalendarDensity() async =>
      AgendaCalendarDensity.comfortable;

  @protected
  Future<void> writeCalendarDensityValue(AgendaCalendarDensity density) async {
    // 内存仓库没有额外存储，保留默认空实现即可。
  }

  // ---------------------------------------------------------------------------
  // 生命周期
  // ---------------------------------------------------------------------------

  /// 载入当前分区。可重复调用。
  Future<void> restore() async {
    final loaded = await readRows(_accountId);
    final kept = _purgeExpiredTombstones(loaded);
    _rows = kept..sort(AgendaEntry.compareEntries);
    _overrides = await readOverrides(_accountId);
    _viewMode = await readViewMode();
    _calendarDensity = await readCalendarDensity();
    _loaded = true;
    if (kept.length != loaded.length) {
      // 墓碑过期只影响存档体积，写失败不影响本次使用。
      try {
        await writeRows(_accountId, _rows);
      } catch (_) {
        // 忽略：下一次任何写入都会带上当前行集合。
      }
    }
    _publish();
  }

  /// 切换数据分区。分区没变时是空操作。
  Future<void> switchAccount(String nextAccountId) async {
    if (nextAccountId == _accountId && _loaded) return;
    _accountId = nextAccountId;
    _loaded = false;
    _rows = const [];
    _entries = const [];
    _overrides = const [];
    _publish();
    await restore();
  }

  /// 清空当前分区（存储清理、退出演示）。
  Future<void> deleteAll() async {
    await deleteRows(_accountId);
    await writeOverrides(_accountId, const []);
    _rows = const [];
    _entries = const [];
    _overrides = const [];
    _publish();
  }

  /// 清空指定分区。当前分区被清空时同步清掉内存缓存。
  Future<void> wipePartition(String targetAccountId) async {
    await deleteRows(targetAccountId);
    await writeOverrides(targetAccountId, const []);
    if (targetAccountId != _accountId) return;
    _rows = const [];
    _entries = const [];
    _publish();
  }

  @override
  void dispose() {
    _changes.close();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 写入
  // ---------------------------------------------------------------------------

  /// 新增或按 id 覆盖。仓库统一维护 `updatedAt` 与 `version`，
  /// 调用方不需要自己递增。
  Future<void> upsert(AgendaEntry entry) async {
    final stamp = _now();
    final existing = _rowById(entry.id);
    final next = entry.copyWith(
      updatedAt: stamp,
      version: (existing?.version ?? 0) + 1,
      clearDeletedAt:
          !entry.isDeleted && existing != null && existing.isDeleted,
    );
    final list = [..._rows];
    final index = list.indexWhere((row) => row.id == entry.id);
    if (index >= 0) {
      list[index] = next;
    } else {
      list.add(next);
    }
    await _commit(list);
  }

  /// 软删除一条。
  Future<void> remove(String id) => removeMany([id]);

  /// 批量软删除。已经删过的条目会被跳过。
  Future<void> removeMany(Iterable<String> ids) async {
    final targets = ids.toSet();
    if (targets.isEmpty) return;
    final stamp = _now();
    final list = [..._rows];
    var changed = false;
    for (var index = 0; index < list.length; index++) {
      final row = list[index];
      if (!targets.contains(row.id) || row.isDeleted) continue;
      list[index] = row.copyWith(
        deletedAt: stamp,
        updatedAt: stamp,
        version: row.version + 1,
      );
      changed = true;
    }
    if (!changed) return;
    await _commit(list);
  }

  /// 撤销软删除。
  Future<void> restoreDeleted(Iterable<String> ids) async {
    final targets = ids.toSet();
    if (targets.isEmpty) return;
    final stamp = _now();
    final list = [..._rows];
    var changed = false;
    for (var index = 0; index < list.length; index++) {
      final row = list[index];
      if (!targets.contains(row.id) || !row.isDeleted) continue;
      list[index] = row.copyWith(
        clearDeletedAt: true,
        updatedAt: stamp,
        version: row.version + 1,
      );
      changed = true;
    }
    if (!changed) return;
    await _commit(list);
  }

  /// 批量导入。id 已存在时保留本地版本，只补入缺少的条目，返回新增条数。
  ///
  /// 迁移与外部导入共用这条路径：导入不该覆盖用户已经在用的数据。
  Future<int> importEntries(Iterable<AgendaEntry> incoming) async {
    final stamp = _now();
    final byId = {for (final row in _rows) row.id: row};
    var added = 0;
    for (final entry in incoming) {
      if (byId.containsKey(entry.id)) continue;
      byId[entry.id] = entry.copyWith(updatedAt: stamp, version: 1);
      added++;
    }
    if (added == 0) return 0;
    await _commit(byId.values.toList());
    return added;
  }

  /// 勾选 / 取消勾选一条待办。
  Future<void> toggleDone(String id, {DateTime? now}) async {
    final index = _rows.indexWhere((row) => row.id == id);
    if (index < 0) return;
    final entry = _rows[index];
    if (!entry.isTodo || entry.isDeleted) return;
    final stamp = now ?? _now();
    final done = !entry.done;
    final list = [..._rows];
    list[index] = entry.copyWith(
      done: done,
      completedAt: done ? stamp : null,
      clearCompletedAt: !done,
      updatedAt: stamp,
      version: entry.version + 1,
    );
    await _commit(list);
  }

  /// 清空已完成待办，返回受影响条数。走软删除，可撤销。
  Future<int> clearCompleted() async {
    final stamp = _now();
    var removed = 0;
    final list = [..._rows];
    for (var index = 0; index < list.length; index++) {
      final row = list[index];
      if (!row.isTodo || !row.done || row.isDeleted) continue;
      list[index] = row.copyWith(
        deletedAt: stamp,
        updatedAt: stamp,
        version: row.version + 1,
      );
      removed++;
    }
    if (removed == 0) return 0;
    await _commit(list);
    return removed;
  }

  /// 写入一条单次覆写（同一天同一条目覆盖旧的）。
  Future<void> upsertOverride(AgendaRecurrenceOverride override) async {
    final next = [..._overrides];
    final index = next.indexWhere(
      (item) =>
          item.entryId == override.entryId &&
          item.instanceDateKey == override.instanceDateKey,
    );
    if (index >= 0) {
      next[index] = override;
    } else {
      next.add(override);
    }
    await _commitOverrides(next);
  }

  /// 删除某一天的覆写（撤销完成、恢复被取消的那一次）。
  Future<void> removeOverride(String entryId, String instanceDateKey) async {
    final next = [
      for (final item in _overrides)
        if (item.entryId != entryId || item.instanceDateKey != instanceDateKey)
          item,
    ];
    if (next.length == _overrides.length) return;
    await _commitOverrides(next);
  }

  /// 删除一个系列的全部覆写。删除整个系列时调用，避免孤儿行。
  Future<void> removeOverridesForEntry(String entryId) async {
    final next = [
      for (final item in _overrides)
        if (item.entryId != entryId) item,
    ];
    if (next.length == _overrides.length) return;
    await _commitOverrides(next);
  }

  Future<void> _commitOverrides(List<AgendaRecurrenceOverride> next) async {
    final previous = _overrides;
    _overrides = next;
    notifyListeners();
    try {
      await writeOverrides(_accountId, next);
    } catch (_) {
      _overrides = previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> setViewMode(AgendaViewMode mode) async {
    if (_viewMode == mode) return;
    _viewMode = mode;
    notifyListeners();
    await writeViewModeValue(mode);
  }

  Future<void> setCalendarDensity(AgendaCalendarDensity density) async {
    if (_calendarDensity == density) return;
    _calendarDensity = density;
    notifyListeners();
    await writeCalendarDensityValue(density);
  }

  // ---------------------------------------------------------------------------
  // 查询
  // ---------------------------------------------------------------------------

  /// 某一天的条目（不含软删除）。
  List<AgendaEntry> entriesOn(DateTime date) {
    final target = AgendaEntry.dayOnly(date);
    return [
      for (final entry in _entries)
        if (entry.date != null && AgendaEntry.isSameDay(entry.date!, target))
          entry,
    ];
  }

  /// 某门课未完成的待办条数。
  int unfinishedTodoCountForCourse(String courseKey) {
    final key = courseKey.trim();
    if (key.isEmpty) return 0;
    return _entries
        .where((item) => item.isTodo && !item.done && item.courseKey == key)
        .length;
  }

  /// 某门课未过期的日程条数。已过去的日程不再提示，避免课表长期挂着圆点。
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

  /// 某门课是否有逾期未完成待办。
  bool hasOverdueTodoForCourse(String courseKey, DateTime today) {
    final key = courseKey.trim();
    if (key.isEmpty) return false;
    final day = AgendaEntry.dayOnly(today);
    return _entries.any((item) {
      if (!item.isTodo || item.done || item.courseKey != key) return false;
      final date = item.date;
      return date != null && AgendaEntry.dayOnly(date).isBefore(day);
    });
  }

  /// 某个分区序列化后的字节数，供存储清理页显示占用。
  Future<int> partitionBytes(String accountId) async {
    final rows = await readRows(accountId);
    if (rows.isEmpty) return 0;
    return utf8.encode(AgendaEntry.encodeAll(rows)).length;
  }

  /// 某个分区里未软删除的条目数。用于判断游客分区要不要提示合并。
  Future<int> liveEntryCount(String accountId) async {
    final rowsOfAccount = await readRows(accountId);
    return rowsOfAccount.where((row) => !row.isDeleted).length;
  }

  // ---------------------------------------------------------------------------
  // 游客数据合并
  // ---------------------------------------------------------------------------

  /// 把 [AgendaAccounts.guest] 分区的条目并入 [targetAccountId]。
  ///
  /// 按 id 去重：目标分区已有的条目保留目标侧的版本，只有不存在时才复制过去。
  /// 合并完成后清空游客分区，返回并入的条数。
  Future<int> mergeGuestIntoAccount(String targetAccountId) async {
    final target = targetAccountId.trim();
    if (target.isEmpty || target == AgendaAccounts.guest) return 0;

    final guestRows = await readRows(AgendaAccounts.guest);
    final live = [
      for (final row in guestRows)
        if (!row.isDeleted) row,
    ];
    if (live.isEmpty) {
      if (guestRows.isNotEmpty) {
        await deleteRows(AgendaAccounts.guest);
      }
      return 0;
    }

    final targetRows = await readRows(target);
    final merged = {for (final row in targetRows) row.id: row};
    var count = 0;
    for (final row in live) {
      if (merged.containsKey(row.id)) continue;
      merged[row.id] = row;
      count++;
    }
    if (count > 0) {
      await writeRows(target, merged.values.toList());
    }
    await deleteRows(AgendaAccounts.guest);
    if (target == _accountId) {
      await restore();
    }
    return count;
  }

  // ---------------------------------------------------------------------------
  // 内部
  // ---------------------------------------------------------------------------

  AgendaEntry? _rowById(String id) {
    for (final row in _rows) {
      if (row.id == id) return row;
    }
    return null;
  }

  List<AgendaEntry> _purgeExpiredTombstones(List<AgendaEntry> input) {
    final cutoff = _now().subtract(tombstoneRetention);
    return [
      for (final row in input)
        if (row.deletedAt == null || row.deletedAt!.isAfter(cutoff)) row,
    ];
  }

  Future<void> _commit(List<AgendaEntry> next) async {
    final sorted = [...next]..sort(AgendaEntry.compareEntries);
    final previous = _rows;
    _rows = sorted;
    _publish();
    try {
      await writeRows(_accountId, sorted);
    } catch (_) {
      // 写盘失败回滚内存：界面不能停在一个磁盘上没有的状态上。
      _rows = previous;
      _publish();
      rethrow;
    }
  }

  void _publish() {
    _entries = [
      for (final row in _rows)
        if (!row.isDeleted) row,
    ];
    notifyListeners();
    if (!_changes.isClosed) _changes.add(null);
  }
}

/// 测试与备份恢复用的内存实现。
///
/// 分区隔离与真实实现一致：不同 [accountId] 各存一份列表。
class MemoryAgendaRepository extends AgendaRepository {
  MemoryAgendaRepository({
    super.accountId = AgendaAccounts.guest,
    Map<String, List<AgendaEntry>>? seed,
    super.now,
  }) : _seed = {
         for (final entry in (seed ?? const {}).entries)
           entry.key: [...entry.value],
       };

  /// 便捷构造：只给一个分区的初始数据。
  MemoryAgendaRepository.withEntries(
    List<AgendaEntry> initial, {
    String accountId = AgendaAccounts.guest,
    DateTime Function()? now,
  }) : this(accountId: accountId, seed: {accountId: initial}, now: now);

  final Map<String, List<AgendaEntry>> _seed;
  final Map<String, List<AgendaRecurrenceOverride>> _overrideSeed = {};
  AgendaViewMode _storedViewMode = AgendaViewMode.timeline;

  @override
  Future<List<AgendaRecurrenceOverride>> readOverrides(
    String accountId,
  ) async => [...?_overrideSeed[accountId]];

  @override
  Future<void> writeOverrides(
    String accountId,
    List<AgendaRecurrenceOverride> overrides,
  ) async {
    _overrideSeed[accountId] = [...overrides];
  }

  @override
  Future<List<AgendaEntry>> readRows(String accountId) async => [
    ...?_seed[accountId],
  ];

  @override
  Future<void> writeRows(String accountId, List<AgendaEntry> rows) async {
    _seed[accountId] = [...rows];
  }

  @override
  Future<void> deleteRows(String accountId) async {
    _seed.remove(accountId);
  }

  @override
  Future<AgendaViewMode> readViewMode() async => _storedViewMode;

  @override
  Future<void> writeViewModeValue(AgendaViewMode mode) async {
    _storedViewMode = mode;
  }
}
