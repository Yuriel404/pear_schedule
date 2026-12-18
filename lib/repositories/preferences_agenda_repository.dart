import 'dart:convert';

import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';
import '../models/agenda_view_mode.dart';
import '../services/preferences_service.dart';
import 'agenda_repository.dart';

/// Web 端与「无 Drift 环境」使用的存档实现。
///
/// 每个数据分区一个键：`agenda_entries_v2_<accountId>`，值是条目的 JSON 数组，
/// 与旧版 `agenda_entries_v1` 的结构兼容（新增字段都是可选的）。写入是
/// 「整表覆盖」，写失败时由基类回滚内存。
class PreferencesAgendaRepository extends AgendaRepository {
  PreferencesAgendaRepository(
    this._storage, {
    required super.accountId,
    super.now,
  });

  final PreferencesService _storage;

  /// 分区键前缀。旧版无分区的 `agenda_entries_v1` 由
  /// `AgendaLegacyMigrator` 迁到新键，迁移后旧键保留一段时间作备份。
  static const String storageKeyPrefix = 'agenda_entries_v2_';

  /// 呈现方式的偏好键。它是一条界面偏好，不属于任何数据分区。
  static const String viewModeKey = 'agenda_view_mode';

  /// 月视图密度的偏好键，同样不随数据分区切换。
  static const String calendarDensityKey = 'agenda_calendar_density';

  /// 单次覆写的分区键前缀。
  static const String overrideKeyPrefix = 'agenda_overrides_v2_';

  static String storageKeyOf(String accountId) => '$storageKeyPrefix$accountId';

  static String overrideKeyOf(String accountId) =>
      '$overrideKeyPrefix$accountId';

  @override
  Future<List<AgendaEntry>> readRows(String accountId) async {
    final prefs = await _storage.open();
    return AgendaEntry.decodeAll(prefs.getString(storageKeyOf(accountId)));
  }

  @override
  Future<void> writeRows(String accountId, List<AgendaEntry> rows) async {
    final prefs = await _storage.open();
    final key = storageKeyOf(accountId);
    final encoded = AgendaEntry.encodeAll(rows);
    if (encoded.isEmpty) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(key, encoded);
  }

  @override
  Future<void> deleteRows(String accountId) async {
    final prefs = await _storage.open();
    await prefs.remove(storageKeyOf(accountId));
  }

  @override
  Future<List<AgendaRecurrenceOverride>> readOverrides(String accountId) async {
    final prefs = await _storage.open();
    final raw = prefs.getString(overrideKeyOf(accountId))?.trim() ?? '';
    if (raw.isEmpty) return const [];
    try {
      final payload = jsonDecode(raw);
      if (payload is! List) return const [];
      return [
        for (final item in payload) ?AgendaRecurrenceOverride.fromJson(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> writeOverrides(
    String accountId,
    List<AgendaRecurrenceOverride> overrides,
  ) async {
    final prefs = await _storage.open();
    final key = overrideKeyOf(accountId);
    if (overrides.isEmpty) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(
      key,
      jsonEncode([for (final item in overrides) item.toJson()]),
    );
  }

  @override
  Future<AgendaViewMode> readViewMode() async {
    final prefs = await _storage.open();
    final stored = prefs.getString(viewModeKey);
    return AgendaViewMode.values.firstWhere(
      (value) => value.name == stored,
      orElse: () => AgendaViewMode.timeline,
    );
  }

  @override
  Future<void> writeViewModeValue(AgendaViewMode mode) async {
    final prefs = await _storage.open();
    await prefs.setString(viewModeKey, mode.name);
  }

  @override
  Future<AgendaCalendarDensity> readCalendarDensity() async {
    final prefs = await _storage.open();
    final stored = prefs.getString(calendarDensityKey);
    return AgendaCalendarDensity.values.firstWhere(
      (value) => value.name == stored,
      orElse: () => AgendaCalendarDensity.comfortable,
    );
  }

  @override
  Future<void> writeCalendarDensityValue(AgendaCalendarDensity density) async {
    final prefs = await _storage.open();
    await prefs.setString(calendarDensityKey, density.name);
  }
}
