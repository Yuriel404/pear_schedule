import 'dart:async';

import 'package:drift/drift.dart';

import '../data/agenda_database.dart';
import '../models/agenda_entry.dart';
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

  @override
  Future<List<AgendaEntry>> readRows(String accountId) async {
    final query = database.select(database.agendaEntries)
      ..where((table) => table.accountId.equals(accountId));
    final rows = await query.get();
    return [for (final row in rows) _toEntry(row)];
  }

  @override
  Future<void> writeRows(String accountId, List<AgendaEntry> rows) async {
    await database.transaction(() async {
      final existing = await (database.select(database.agendaEntries)
            ..where((table) => table.accountId.equals(accountId)))
          .get();
      final nextIds = {for (final row in rows) row.id};
      final stale = [
        for (final row in existing)
          if (!nextIds.contains(row.id)) row.id,
      ];
      if (stale.isNotEmpty) {
        await (database.delete(database.agendaEntries)
              ..where((table) => table.id.isIn(stale)))
            .go();
      }
      await database.batch((batch) {
        batch.insertAllOnConflictUpdate(database.agendaEntries, [
          for (final entry in rows) _toCompanion(accountId, entry),
        ]);
      });
    });
  }

  @override
  Future<void> deleteRows(String accountId) async {
    await (database.delete(database.agendaEntries)
          ..where((table) => table.accountId.equals(accountId)))
        .go();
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

  /// 全文检索。只返回未软删除的条目。
  Future<List<AgendaEntry>> search(String query, {int limit = 50}) async {
    final rows = await database.search(accountId, query, limit: limit);
    return [for (final row in rows) _toEntry(row)];
  }

  @override
  void dispose() {
    if (_ownsDatabase) {
      // 连接关闭是异步的，这里不等待：进程退出或仓库重建时连接会自行释放。
      unawaited(database.close());
    }
    super.dispose();
  }

  AgendaEntry _toEntry(AgendaEntryRow row) {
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
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      deletedAt: row.deletedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.deletedAt!),
      version: row.version,
    );
  }

  AgendaEntriesCompanion _toCompanion(
    String accountId,
    AgendaEntry entry,
  ) {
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
