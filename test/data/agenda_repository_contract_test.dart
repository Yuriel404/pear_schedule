import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/models/agenda_recurrence.dart';
import 'package:njust_schedule/models/agenda_view_mode.dart';
import 'package:njust_schedule/repositories/agenda_repository.dart';
import 'package:njust_schedule/repositories/drift_agenda_repository.dart';
import 'package:njust_schedule/repositories/preferences_agenda_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 日程仓库的共享契约。
///
/// 移动端（Drift）与 Web 端（SharedPreferences）是两套存储，但上层代码只认
/// [AgendaRepository]。这里用同一组断言同时验证两个实现，任何一边的行为漂移
/// 都会在这里直接失败。
void main() {
  _contractTests('Drift', _DriftHarness.new);
  _contractTests('Preferences', _PreferencesHarness.new);
}

typedef _HarnessFactory = _Harness Function();

void _contractTests(String label, _HarnessFactory factory) {
  group('$label 实现契约', () {
    late _Harness harness;
    late AgendaRepository repository;

    setUp(() async {
      harness = factory();
      repository = harness.repository('2026000001');
      await repository.restore();
    });

    tearDown(() async {
      await harness.dispose();
    });

    test('未软删除的条目按日期与时刻排序', () async {
      await repository.upsert(_event(id: 'b', date: DateTime(2026, 12, 2)));
      await repository.upsert(_event(id: 'a', date: DateTime(2026, 12, 1)));
      await repository.upsert(
        _event(id: 'a2', date: DateTime(2026, 12, 1), start: 9 * 60),
      );
      await repository.upsert(_todo(id: 'c'));

      // 无日期的排在最后；同一天里没有时刻的排在有时刻的前面。
      expect(repository.entries.map((entry) => entry.id), [
        'a',
        'a2',
        'b',
        'c',
      ]);
    });

    test('覆盖写入会递增 version 并刷新 updatedAt', () async {
      await repository.upsert(_event(id: 'e1', date: DateTime(2026, 12, 1)));
      final first = repository.entries.single;
      await repository.upsert(first.copyWith(title: '改过的标题'));
      final second = repository.entries.single;

      expect(second.title, '改过的标题');
      expect(second.version, first.version + 1);
      expect(
        second.effectiveUpdatedAt.isBefore(first.effectiveUpdatedAt),
        isFalse,
      );
    });

    test('软删除后条目从列表消失但仍在存档里', () async {
      await repository.upsert(_event(id: 'gone', date: DateTime(2026, 12, 1)));
      await repository.remove('gone');

      expect(repository.entries, isEmpty);
      expect(repository.rows.map((row) => row.id), ['gone']);
      expect(repository.rows.single.deletedAt, isNotNull);
    });

    test('撤销软删除后条目回到列表', () async {
      await repository.upsert(_event(id: 'back', date: DateTime(2026, 12, 1)));
      await repository.remove('back');
      await repository.restoreDeleted(['back']);

      expect(repository.entries.map((entry) => entry.id), ['back']);
      expect(repository.entries.single.deletedAt, isNull);
    });

    test('清空已完成只软删除已完成的待办', () async {
      await repository.upsert(_todo(id: 'done', date: DateTime(2026, 12, 1)));
      await repository.upsert(_todo(id: 'open', date: DateTime(2026, 12, 1)));
      await repository.upsert(_event(id: 'event', date: DateTime(2026, 12, 1)));
      await repository.toggleDone('done');

      final removed = await repository.clearCompleted();

      expect(removed, 1);
      expect(
        repository.entries.map((entry) => entry.id),
        containsAll(['open', 'event']),
      );
      expect(
        repository.rows.firstWhere((row) => row.id == 'done').isDeleted,
        isTrue,
      );
    });

    test('不同账号分区互不可见', () async {
      await repository.upsert(_event(id: 'mine', date: DateTime(2026, 12, 1)));

      final other = harness.repository('2026000002');
      addTearDown(other.dispose);
      await other.restore();

      expect(repository.entries.map((entry) => entry.id), ['mine']);
      expect(other.entries, isEmpty);
    });

    test('切换分区会换掉整个列表', () async {
      await repository.upsert(
        _event(id: 'student', date: DateTime(2026, 12, 1)),
      );
      await repository.switchAccount(AgendaAccounts.guest);

      expect(repository.entries, isEmpty);
      await repository.upsert(_event(id: 'guest', date: DateTime(2026, 12, 2)));
      await repository.switchAccount('2026000001');

      expect(repository.entries.map((entry) => entry.id), ['student']);
    });

    test('游客数据按 id 去重并入账号分区', () async {
      final guest = harness.repository(AgendaAccounts.guest);
      addTearDown(guest.dispose);
      await guest.restore();
      await guest.upsert(_event(id: 'shared', date: DateTime(2026, 12, 1)));
      await guest.upsert(_event(id: 'only-guest', date: DateTime(2026, 12, 2)));
      await repository.upsert(
        _event(id: 'shared', date: DateTime(2026, 12, 1), title: '账号侧版本'),
      );

      final merged = await repository.mergeGuestIntoAccount('2026000001');

      expect(merged, 1);
      expect(
        repository.entries.map((entry) => entry.id),
        containsAll(['shared', 'only-guest']),
      );
      expect(
        repository.entries.firstWhere((entry) => entry.id == 'shared').title,
        '账号侧版本',
      );
      expect(await repository.liveEntryCount(AgendaAccounts.guest), 0);
    });

    test('按日查询与课程计数只看未删除条目', () async {
      await repository.upsert(
        _todo(id: 't1', date: DateTime(2026, 12, 1), courseKey: 'code:1101'),
      );
      await repository.upsert(
        _todo(id: 't2', date: DateTime(2026, 12, 1), courseKey: 'code:1101'),
      );
      await repository.upsert(
        _event(id: 'e1', date: DateTime(2026, 12, 1), courseKey: 'code:1101'),
      );
      await repository.remove('t2');

      expect(
        repository.entriesOn(DateTime(2026, 12, 1)).map((entry) => entry.id),
        ['t1', 'e1'],
      );
      expect(repository.unfinishedTodoCountForCourse('code:1101'), 1);
      expect(
        repository.upcomingEventCountForCourse(
          'code:1101',
          DateTime(2026, 11, 30),
        ),
        1,
      );
      expect(
        repository.hasOverdueTodoForCourse('code:1101', DateTime(2026, 12, 2)),
        isTrue,
      );
    });

    test('单次覆写按分区保存，可改可删', () async {
      await repository.upsert(
        _event(id: 'series', date: DateTime(2026, 12, 1)),
      );
      await repository.upsertOverride(
        AgendaRecurrenceOverride(
          entryId: 'series',
          instanceDateKey: '2026-12-08',
          title: '改过的一次',
          updatedAt: DateTime(2026, 12, 1),
        ),
      );

      final reopened = harness.repository('2026000001');
      addTearDown(reopened.dispose);
      await reopened.restore();
      expect(reopened.overrides.length, 1);
      expect(reopened.overrides.single.title, '改过的一次');
      expect(reopened.overrideIndex['series']?['2026-12-08']?.title, '改过的一次');

      await reopened.removeOverride('series', '2026-12-08');
      expect(reopened.overrides, isEmpty);

      // 另一个分区看不到这条覆写。
      final other = harness.repository('2026000002');
      addTearDown(other.dispose);
      await other.restore();
      expect(other.overrides, isEmpty);
    });

    test('呈现方式可持久化', () async {
      expect(repository.viewMode, AgendaViewMode.timeline);
      await repository.setViewMode(AgendaViewMode.grouped);

      final reopened = harness.repository('2026000001');
      addTearDown(reopened.dispose);
      await reopened.restore();

      expect(reopened.viewMode, AgendaViewMode.grouped);
    });

    test('月视图密度可持久化', () async {
      expect(repository.calendarDensity, AgendaCalendarDensity.comfortable);
      await repository.setCalendarDensity(AgendaCalendarDensity.compact);

      final reopened = harness.repository('2026000001');
      addTearDown(reopened.dispose);
      await reopened.restore();

      expect(reopened.calendarDensity, AgendaCalendarDensity.compact);
    });

    test('超过保留期的墓碑在载入时清掉，保留期内的留着', () async {
      final now = DateTime.now();
      // 31 天前删除的一条，超过 30 天保留期。
      await repository.upsert(
        _event(
          id: 'stale',
          date: DateTime(2026, 1, 1),
        ).copyWith(deletedAt: now.subtract(const Duration(days: 31))),
      );
      // 刚刚删除的一条，撤销窗口还没过。
      await repository.upsert(_event(id: 'fresh', date: DateTime(2026, 1, 2)));
      await repository.remove('fresh');
      expect(repository.rows.length, 2);

      final reopened = harness.repository('2026000001');
      addTearDown(reopened.dispose);
      await reopened.restore();

      expect(reopened.rows.map((row) => row.id), ['fresh']);
    });
  });
}

AgendaEntry _event({
  required String id,
  required DateTime date,
  int? start,
  String courseKey = '',
  String title = '日程',
}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.event,
    title: title,
    date: AgendaEntry.dayOnly(date),
    startMinute: start,
    endMinute: start == null ? null : start + 60,
    courseKey: courseKey,
    createdAt: DateTime(2026, 11, 1),
  );
}

AgendaEntry _todo({required String id, DateTime? date, String courseKey = ''}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.todo,
    title: '待办',
    date: date == null ? null : AgendaEntry.dayOnly(date),
    courseKey: courseKey,
    createdAt: DateTime(2026, 11, 1),
  );
}

abstract class _Harness {
  AgendaRepository repository(String accountId);
  Future<void> dispose();
}

class _DriftHarness implements _Harness {
  _DriftHarness() {
    _database = AgendaDatabase(NativeDatabase.memory());
    _storage = _MemoryPreferences();
  }

  late final AgendaDatabase _database;
  late final _MemoryPreferences _storage;

  @override
  AgendaRepository repository(String accountId) {
    return DriftAgendaRepository(
      database: _database,
      accountId: accountId,
      preferences: _storage,
    );
  }

  @override
  Future<void> dispose() async {
    await _database.close();
  }
}

class _PreferencesHarness implements _Harness {
  _PreferencesHarness() : _storage = _MemoryPreferences();

  final _MemoryPreferences _storage;

  @override
  AgendaRepository repository(String accountId) {
    return PreferencesAgendaRepository(_storage, accountId: accountId);
  }

  @override
  Future<void> dispose() async {}
}

class _MemoryPreferences implements PreferencesService {
  final Map<String, Object> _values = {};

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
