import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/background/dorm_energy_background_refresher.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/session_persistence.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeSessionPersistence implements SessionPersistence {
  @override
  Future<PersistedSession?> read() async => null;
  @override
  Future<void> write({
    required String username,
    required List<Map<String, dynamic>> cookies,
  }) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  const memo = DormEnergyMemo(
    campus: DormEnergyCampus.nanjing,
    roomLabel: '27舍1307-C',
    balance: 447.12,
  );

  Future<DormEnergyBackgroundRefresher> build(
    _MemoryStorage storage,
    DateTime now, {
    required Future<DormEnergyMemo?> Function() refresh,
  }) async {
    await storage.setString(
      SettingsRepository.dormEnergyMemoStorageKey,
      '{"campus":"nanjing","room":"27舍1307-C","balance":447.12}',
    );
    return DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => now,
      refreshNanjing: refresh,
    );
  }

  test('没有记住宿舍时不发请求', () async {
    final storage = _MemoryStorage();
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      refreshNanjing: () async => memo,
    );
    final outcome = await refresher.refreshIfDue();
    expect(outcome.status, DormEnergyBackgroundStatus.disabled);
  });

  test('不在上午 / 晚上时段时跳过', () async {
    final storage = _MemoryStorage();
    var calls = 0;
    final refresher = await build(
      storage,
      DateTime(2026, 12, 14, 13, 30),
      refresh: () async {
        calls++;
        return memo;
      },
    );
    final outcome = await refresher.refreshIfDue();
    expect(outcome.status, DormEnergyBackgroundStatus.skipped);
    expect(calls, 0);
  });

  test('上午与晚上各最多一次，失败也占用本时段', () async {
    final storage = _MemoryStorage();
    var calls = 0;
    Future<DormEnergyMemo?> refresh() async {
      calls++;
      return memo;
    }

    final morning = await build(
      storage,
      DateTime(2026, 12, 14, 7),
      refresh: refresh,
    );
    expect(
      (await morning.refreshIfDue()).status,
      DormEnergyBackgroundStatus.updated,
    );
    expect(
      (await morning.refreshIfDue()).status,
      DormEnergyBackgroundStatus.skipped,
    );
    expect(calls, 1);

    final evening = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 19),
      refreshNanjing: refresh,
    );
    expect(
      (await evening.refreshIfDue()).status,
      DormEnergyBackgroundStatus.updated,
    );
    expect(calls, 2);

    final nextDay = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 15, 7),
      refreshNanjing: refresh,
    );
    expect(
      (await nextDay.refreshIfDue()).status,
      DormEnergyBackgroundStatus.updated,
    );
    expect(calls, 3);
    expect(
      DormEnergyMemo.fromJsonString(
        storage.getString(SettingsRepository.dormEnergyMemoStorageKey),
      )?.summary,
      '27舍1307-C 余额 447.12 度',
    );
  });

  test('刷新失败时保留原摘要，且本时段不再重试', () async {
    final storage = _MemoryStorage();
    var calls = 0;
    final refresher = await build(
      storage,
      DateTime(2026, 12, 14, 19),
      refresh: () async {
        calls++;
        throw Exception('network down');
      },
    );
    final first = await refresher.refreshIfDue();
    expect(first.status, DormEnergyBackgroundStatus.failed);
    expect(first.message, contains('network down'));
    expect(calls, 1);
    expect(
      (await refresher.refreshIfDue()).status,
      DormEnergyBackgroundStatus.skipped,
    );
    expect(calls, 1);
    expect(
      DormEnergyMemo.fromJsonString(
        storage.getString(SettingsRepository.dormEnergyMemoStorageKey),
      )?.summary,
      '27舍1307-C 余额 447.12 度',
    );
  });
}
