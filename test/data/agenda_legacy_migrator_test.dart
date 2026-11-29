import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/agenda_legacy_migrator.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/repositories/agenda_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';

void main() {
  late _MemoryPreferences storage;
  late MemoryAgendaRepository repository;
  late AgendaLegacyMigrator migrator;

  setUp(() {
    storage = _MemoryPreferences();
    repository = MemoryAgendaRepository();
    migrator = AgendaLegacyMigrator(
      storage: storage,
      repository: repository,
    );
  });

  test('未登录时旧数据归入 guest 分区', () async {
    storage.setStringSync(
      AgendaLegacyMigrator.legacyKey,
      _encode([_event(id: 'a', date: DateTime(2026, 12, 1))]),
    );

    final report = await migrator.run(accountId: AgendaAccounts.guest);

    expect(report.imported, 1);
    expect(repository.accountId, AgendaAccounts.guest);
    expect(repository.entries.map((entry) => entry.id), ['a']);
  });

  test('已登录时旧数据归入学号分区', () async {
    storage.setStringSync(
      AgendaLegacyMigrator.legacyKey,
      _encode([_event(id: 'a', date: DateTime(2026, 12, 1))]),
    );

    final report = await migrator.run(accountId: '2026000001');

    expect(report.imported, 1);
    expect(repository.accountId, '2026000001');
    expect(repository.entries.map((entry) => entry.id), ['a']);
    expect(await repository.liveEntryCount(AgendaAccounts.guest), 0);
  });

  test('重复执行是幂等空操作', () async {
    storage.setStringSync(
      AgendaLegacyMigrator.legacyKey,
      _encode([_event(id: 'a', date: DateTime(2026, 12, 1))]),
    );

    final first = await migrator.run(accountId: '2026000001');
    final second = await migrator.run(accountId: '2026000001');

    expect(first.imported, 1);
    expect(second.imported, 0);
    expect(second.skippedReason, 'already-migrated');
    expect(repository.entries.length, 1);
  });

  test('坏 JSON 不当作空数据：标记损坏且保留旧键', () async {
    storage.setStringSync(AgendaLegacyMigrator.legacyKey, '{不是数组');

    final report = await migrator.run(accountId: '2026000001');

    expect(report.corrupt, isTrue);
    expect(report.imported, 0);
    expect(repository.entries, isEmpty);
    // 红线：旧数据不能被静默丢弃。
    expect(
      storage.getString(AgendaLegacyMigrator.legacyKey),
      '{不是数组',
    );
  });

  test('跨零点条目迁移后保留次日结束时刻', () async {
    final overnight = AgendaEntry(
      id: 'night',
      kind: AgendaEntryKind.event,
      title: '通宵自习',
      date: DateTime(2026, 12, 1),
      startMinute: 22 * 60 + 30,
      endMinute: 25 * 60,
      createdAt: DateTime(2026, 11, 1),
    );
    storage.setStringSync(
      AgendaLegacyMigrator.legacyKey,
      _encode([overnight]),
    );

    await migrator.run(accountId: '2026000001');

    final migrated = repository.entries.single;
    expect(migrated.startMinute, 22 * 60 + 30);
    expect(migrated.endMinute, 25 * 60);
    expect(migrated.crossesMidnight, isTrue);
    expect(migrated.timeLabel, '22:30-次日 01:00');
  });

  test('演示分区不读也不迁旧键', () async {
    storage.setStringSync(
      AgendaLegacyMigrator.legacyKey,
      _encode([_event(id: 'a', date: DateTime(2026, 12, 1))]),
    );

    final report = await migrator.run(accountId: AgendaAccounts.demo);

    expect(report.skippedReason, 'demo');
    expect(report.imported, 0);
    expect(
      storage.getBool(AgendaLegacyMigrator.migratedKey),
      isNull,
      reason: '演示会话不能留下全局迁移标记',
    );
    expect(storage.getString(AgendaLegacyMigrator.legacyKey), isNotNull);
  });

  test('旧键备份超过保留期后清理', () async {
    storage.setStringSync(
      AgendaLegacyMigrator.legacyKey,
      _encode([_event(id: 'a', date: DateTime(2026, 12, 1))]),
    );
    storage.setBoolSync(AgendaLegacyMigrator.migratedKey, true);
    final tenDaysAgo = DateTime.now().subtract(const Duration(days: 10));
    storage.setStringSync(
      'agenda_legacy_v1_backup_at',
      '${tenDaysAgo.millisecondsSinceEpoch}',
    );

    final report = await migrator.run(accountId: '2026000001');

    expect(report.backupPurged, isTrue);
    expect(storage.getString(AgendaLegacyMigrator.legacyKey), isNull);
  });

  test('备份保留期内的旧键不动', () async {
    storage.setStringSync(AgendaLegacyMigrator.legacyKey, '[]');
    storage.setBoolSync(AgendaLegacyMigrator.migratedKey, true);
    storage.setStringSync(
      'agenda_legacy_v1_backup_at',
      '${DateTime.now().millisecondsSinceEpoch}',
    );

    final report = await migrator.run(accountId: '2026000001');

    expect(report.backupPurged, isFalse);
    expect(storage.getString(AgendaLegacyMigrator.legacyKey), '[]');
  });

  test('没有旧键时直接标记已迁移', () async {
    final report = await migrator.run(accountId: AgendaAccounts.guest);

    expect(report.skippedReason, 'no-legacy-key');
    expect(storage.getBool(AgendaLegacyMigrator.migratedKey), isTrue);
  });
}

String _encode(List<AgendaEntry> entries) =>
    jsonEncode([for (final entry in entries) entry.toJson()]);

AgendaEntry _event({required String id, required DateTime date}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.event,
    title: '日程',
    date: AgendaEntry.dayOnly(date),
    createdAt: DateTime(2026, 11, 1),
  );
}

class _MemoryPreferences implements PreferencesService {
  final Map<String, Object> _values = {};

  void setStringSync(String key, String value) => _values[key] = value;

  void setBoolSync(String key, bool value) => _values[key] = value;

  @override
  Future<PreferencesService> open() async => this;

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  double? getDouble(String key) => _values[key] as double?;

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setString(String key, String value) async {
    _values[key] = value;
    return true;
  }
}
