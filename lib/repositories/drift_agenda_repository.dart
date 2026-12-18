import 'dart:async';

import 'package:drift/drift.dart';

import '../data/agenda_database.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';
import '../models/agenda_view_mode.dart';
import '../services/preferences_service.dart';
import 'agenda_repository.dart';
import 'preferences_agenda_repository.dart';

/// 移动端与桌面端的 Drift 实现。
///
/// 行与 [AgendaEntry] 的转换集中在这里；业务规则（排序、软删除、计数、
/// 跨分区合并）全部由 [AgendaRepository] 承担，本类只实现四个存储原语。
class DriftAgendaRepository extends AgendaRepository {
  DriftAgendaRepository({
    required this.database,
    required super.accountId,
    PreferencesService? preferences,
    super.now,
    bool ownsDatabase = false,
  }) : _preferences = preferences,
       _ownsDatabase = ownsDatabase;

  final AgendaDatabase database;

  /// 呈现方式仍存在偏好里：它是一条界面偏好，不属于四张业务表。
  final PreferencesService? _preferences;

  /// 为 true 时 [dispose] 会关闭数据库连接（应用装配时由本仓库负责）。
  final bool _ownsDatabase;

  AgendaViewMode _inMemoryViewMode = AgendaViewMode.timeline;
  AgendaCalendarDensity _inMemoryCalendarDensity =
      AgendaCalendarDensity.comfortable;

  @override
  Future<List<AgendaEntry>> readRows(String accountId) async {
    final query = database.select(database.agendaEntries)
      ..where((table) => table.accountId.equals(accountId));
    final rows = await query.get();
    if (rows.isEmpty) return const [];
    final reminders = await _readReminders(rows.map((row) => row.id).toList());
    return [
      for (final row in rows) _toEntry(row, reminders[row.id] ?? const []),
    ];
  }

  /// 读出这批条目挂的提醒，按「提前分钟数」升序整理。
  Future<Map<String, List<int>>> _readReminders(List<String> entryIds) async {
    if (entryIds.isEmpty) return const {};
    final rows = await (database.select(
      database.agendaReminders,
    )..where((table) => table.entryId.isIn(entryIds))).get();
    final grouped = <String, List<int>>{};
    for (final row in rows) {
      final offset = row.offsetMinutes;
      if (offset == null) continue;
      final minutesBefore = offset > 0 ? offset : -offset;
      grouped.putIfAbsent(row.entryId, () => <int>[]).add(minutesBefore);
    }
    for (final list in grouped.values) {
      list.sort();
    }
    return grouped;
  }

  @override
  Future<void> writeRows(String accountId, List<AgendaEntry> rows) async {
    await database.transaction(() async {
      final existing = await (database.select(
        database.agendaEntries,
      )..where((table) => table.accountId.equals(accountId))).get();
      final nextIds = {for (final row in rows) row.id};
      final stale = [
        for (final row in existing)
          if (!nextIds.contains(row.id)) row.id,
      ];
      if (stale.isNotEmpty) {
        await (database.delete(
          database.agendaEntries,
        )..where((table) => table.id.isIn(stale))).go();
      }
      await database.batch((batch) {
        batch.insertAllOnConflictUpdate(database.agendaEntries, [
          for (final entry in rows) _toCompanion(accountId, entry),
        ]);
      });
      await _syncReminders(rows);
    });
  }

  /// 提醒是子表：内容与条目的 reminderOffsets 保持一致。
  ///
  /// 条目行在写入时整体覆盖，提醒也整体覆盖；只在集合真的变了时才重建，
  /// 避免每次保存都白删一遍。
  Future<void> _syncReminders(List<AgendaEntry> rows) async {
    if (rows.isEmpty) return;
    final ids = [for (final row in rows) row.id];
    final desiredIds = <String>{
      for (final entry in rows)
        for (final minutesBefore in entry.reminderOffsets)
          _reminderRowId(entry.id, minutesBefore),
    };
    final existing = await (database.select(
      database.agendaReminders,
    )..where((table) => table.entryId.isIn(ids))).get();
    final current = {for (final row in existing) row.id};
    final unchanged =
        current.length == desiredIds.length && current.containsAll(desiredIds);
    if (unchanged) return;
    await (database.delete(
      database.agendaReminders,
    )..where((table) => table.entryId.isIn(ids))).go();
    if (desiredIds.isEmpty) return;
    await database.batch((batch) {
      batch.insertAll(database.agendaReminders, [
        for (final entry in rows)
          for (final minutesBefore in entry.reminderOffsets)
            AgendaRemindersCompanion.insert(
              id: _reminderRowId(entry.id, minutesBefore),
              entryId: entry.id,
              // 提前为负，准点为 0，与列语义一致。
              offsetMinutes: Value(-minutesBefore),
              osNotificationId: 0,
            ),
      ]);
    });
  }

  String _reminderRowId(String entryId, int minutesBefore) =>
      '$entryId#reminder#$minutesBefore';

  @override
  Future<void> deleteRows(String accountId) async {
    await (database.delete(
      database.agendaEntries,
    )..where((table) => table.accountId.equals(accountId))).go();
  }

  @override
  Future<List<AgendaRecurrenceOverride>> readOverrides(String accountId) async {
    // 覆写表按 entry_id 关联，没有 account 列：通过条目表限定分区。
    final owned = await (database.select(
      database.agendaEntries,
    )..where((table) => table.accountId.equals(accountId))).get();
    final ids = [for (final row in owned) row.id];
    if (ids.isEmpty) return const [];
    final rows = await (database.select(
      database.agendaRecurrenceOverrides,
    )..where((table) => table.entryId.isIn(ids))).get();
    return [for (final row in rows) _toOverride(row)];
  }

  @override
  Future<void> writeOverrides(
    String accountId,
    List<AgendaRecurrenceOverride> overrides,
  ) async {
    final owned = await (database.select(
      database.agendaEntries,
    )..where((table) => table.accountId.equals(accountId))).get();
    final ids = [for (final row in owned) row.id];
    await database.transaction(() async {
      if (ids.isNotEmpty) {
        await (database.delete(
          database.agendaRecurrenceOverrides,
        )..where((table) => table.entryId.isIn(ids))).go();
      }
      if (overrides.isEmpty) return;
      await database.batch((batch) {
        batch.insertAllOnConflictUpdate(database.agendaRecurrenceOverrides, [
          for (final item in overrides)
            if (ids.contains(item.entryId))
              AgendaRecurrenceOverridesCompanion(
                entryId: Value(item.entryId),
                instanceDateKey: Value(item.instanceDateKey),
                overrideTitle: Value(item.title),
                overrideStartMin: Value(item.startMinute),
                overrideEndMin: Value(item.endMinute),
                overrideLocation: Value(item.location),
                done: Value(item.done),
                completedAt: Value(item.completedAt?.millisecondsSinceEpoch),
                cancelled: Value(item.cancelled),
                updatedAt: Value(item.updatedAt.millisecondsSinceEpoch),
              ),
        ]);
      });
    });
  }

  AgendaRecurrenceOverride _toOverride(AgendaRecurrenceOverrideRow row) {
    return AgendaRecurrenceOverride(
      entryId: row.entryId,
      instanceDateKey: row.instanceDateKey,
      title: row.overrideTitle,
      startMinute: row.overrideStartMin,
      endMinute: row.overrideEndMin,
      location: row.overrideLocation,
      done: row.done,
      completedAt: row.completedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.completedAt!),
      cancelled: row.cancelled,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );
  }

  @override
  Future<AgendaViewMode> readViewMode() async {
    final preferences = _preferences;
    if (preferences == null) return _inMemoryViewMode;
    final prefs = await preferences.open();
    final stored = prefs.getString(PreferencesAgendaRepository.viewModeKey);
    return AgendaViewMode.values.firstWhere(
      (value) => value.name == stored,
      orElse: () => AgendaViewMode.timeline,
    );
  }

  @override
  Future<void> writeViewModeValue(AgendaViewMode mode) async {
    _inMemoryViewMode = mode;
    final preferences = _preferences;
    if (preferences == null) return;
    final prefs = await preferences.open();
    await prefs.setString(PreferencesAgendaRepository.viewModeKey, mode.name);
  }

  @override
  Future<AgendaCalendarDensity> readCalendarDensity() async {
    final preferences = _preferences;
    if (preferences == null) return _inMemoryCalendarDensity;
    final prefs = await preferences.open();
    final stored = prefs.getString(
      PreferencesAgendaRepository.calendarDensityKey,
    );
    return AgendaCalendarDensity.values.firstWhere(
      (value) => value.name == stored,
      orElse: () => AgendaCalendarDensity.comfortable,
    );
  }

  @override
  Future<void> writeCalendarDensityValue(AgendaCalendarDensity density) async {
    _inMemoryCalendarDensity = density;
    final preferences = _preferences;
    if (preferences == null) return;
    final prefs = await preferences.open();
    await prefs.setString(
      PreferencesAgendaRepository.calendarDensityKey,
      density.name,
    );
  }

  /// 全文检索。只返回未软删除的条目。
  Future<List<AgendaEntry>> search(String query, {int limit = 50}) async {
    final rows = await database.search(accountId, query, limit: limit);
    if (rows.isEmpty) return const [];
    final reminders = await _readReminders(rows.map((row) => row.id).toList());
    return [
      for (final row in rows) _toEntry(row, reminders[row.id] ?? const []),
    ];
  }

  @override
  void dispose() {
    if (_ownsDatabase) {
      // 连接关闭是异步的，这里不等待：进程退出或仓库重建时连接会自行释放。
      unawaited(database.close());
    }
    super.dispose();
  }

  AgendaEntry _toEntry(AgendaEntryRow row, List<int> reminderOffsets) {
    return AgendaEntry(
      id: row.id,
      kind: row.kind == AgendaEntryKind.todo.name
          ? AgendaEntryKind.todo
          : AgendaEntryKind.event,
      title: row.title,
      note: row.note,
      location: row.location,
      date: AgendaEntry.parseDateKey(row.dateKey),
      startMinute: row.startMin,
      endMinute: row.endMin,
      allDay: row.allDay,
      done: row.done,
      courseKey: row.courseKey,
      courseTitle: row.courseTitle,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      completedAt: row.completedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.completedAt!),
      deadline: AgendaEntry.parseDateKey(row.deadlineKey),
      rrule: row.rrule,
      exdates: AgendaEntry.decodeDateKeys(row.exdatesJson),
      reminderOffsets: reminderOffsets,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      deletedAt: row.deletedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.deletedAt!),
      version: row.version,
    );
  }

  AgendaEntriesCompanion _toCompanion(String accountId, AgendaEntry entry) {
    return AgendaEntriesCompanion(
      id: Value(entry.id),
      accountId: Value(accountId),
      kind: Value(entry.kind.name),
      title: Value(entry.title),
      note: Value(entry.note),
      location: Value(entry.location),
      dateKey: Value(entry.date == null ? null : entry.dateKey),
      deadlineKey: Value(entry.deadline == null ? null : entry.deadlineKey),
      startMin: Value(entry.startMinute),
      endMin: Value(entry.endMinute),
      allDay: Value(entry.allDay),
      done: Value(entry.done),
      courseKey: Value(entry.courseKey),
      courseTitle: Value(entry.courseTitle),
      rrule: Value(entry.rrule),
      exdatesJson: Value(AgendaEntry.encodeDateKeys(entry.exdates)),
      createdAt: Value(entry.createdAt.millisecondsSinceEpoch),
      updatedAt: Value(entry.effectiveUpdatedAt.millisecondsSinceEpoch),
      completedAt: Value(entry.completedAt?.millisecondsSinceEpoch),
      deletedAt: Value(entry.deletedAt?.millisecondsSinceEpoch),
      version: Value(entry.version),
    );
  }
}
