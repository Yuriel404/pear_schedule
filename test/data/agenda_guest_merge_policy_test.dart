import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/agenda_guest_merge.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/repositories/agenda_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';

void main() {
  late _MemoryPreferences storage;
  late MemoryAgendaRepository repository;
  late AgendaGuestMergePolicy policy;

  const student = '2026000001';

  setUp(() {
    storage = _MemoryPreferences();
    repository = MemoryAgendaRepository();
    policy = AgendaGuestMergePolicy(
      storage: storage,
      repository: repository,
    );
  });

  test('游客分区有内容且没问过时提示', () async {
    await _seedGuest(repository);

    expect(await policy.shouldPrompt(student), isTrue);
  });

  test('选「暂不并入」后不再重复提示，游客数据保持原样', () async {
    await _seedGuest(repository);
    expect(await policy.shouldPrompt(student), isTrue);

    await policy.markPrompted(student);

    expect(await policy.shouldPrompt(student), isFalse);
    expect(await repository.liveEntryCount(AgendaAccounts.guest), 1);
  });

  test('已询问标记按账号隔离', () async {
    await _seedGuest(repository);
    await policy.markPrompted(student);

    expect(await policy.shouldPrompt('2026000002'), isTrue);
  });

  test('游客分区为空时不提示', () async {
    expect(await policy.shouldPrompt(student), isFalse);
  });

  test('游客与演示分区自身永远不提示', () async {
    await _seedGuest(repository);

    expect(await policy.shouldPrompt(AgendaAccounts.guest), isFalse);
    expect(await policy.shouldPrompt(AgendaAccounts.demo), isFalse);
  });

  test('合并后清空游客分区并记下已询问', () async {
    await _seedGuest(repository);

    final merged = await policy.merge(student);

    expect(merged, 1);
    expect(await repository.liveEntryCount(AgendaAccounts.guest), 0);
    expect(await policy.shouldPrompt(student), isFalse);
  });

  test('软删除的游客条目不算待合并内容', () async {
    await _seedGuest(repository);
    await repository.remove('guest-1');

    expect(await policy.shouldPrompt(student), isFalse);
  });
}

/// 往游客分区写一条日程。数据库里的 accountId 由仓库实例决定。
Future<void> _seedGuest(MemoryAgendaRepository repository) async {
  await repository.upsert(
    AgendaEntry(
      id: 'guest-1',
      kind: AgendaEntryKind.event,
      title: '游客日程',
      date: DateTime(2026, 12, 1),
      createdAt: DateTime(2026, 11, 1),
    ),
  );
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
