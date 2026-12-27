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

const _nanjingRoomKey =
    '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3173&1307-C房间';
const _nanjingLivingKey =
    '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3175&1307客厅';

void main() {
  const cRoom = DormEnergyMemo(
    campus: DormEnergyCampus.nanjing,
    roomLabel: '27舍1307-C',
    balance: 447.12,
    key: _nanjingRoomKey,
  );
  const livingRoom = DormEnergyMemo(
    campus: DormEnergyCampus.nanjing,
    roomLabel: '27舍1307客厅',
    balance: 40.54,
    key: _nanjingLivingKey,
  );
  const jiangyinRoom = DormEnergyMemo(
    campus: DormEnergyCampus.jiangyin,
    roomLabel: '10舍103',
    balance: 80.91,
    key: '10103',
  );

  Future<void> seed(
    _MemoryStorage storage, {
    required List<DormEnergyMemo> memos,
  }) async {
    await storage.setString(
      SettingsRepository.dormEnergyMemosStorageKey,
      DormEnergyMemo.encodeList(memos),
    );
  }

  test('没有添加宿舍时不发请求', () async {
    final storage = _MemoryStorage();
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      refreshNanjing: (_) async => cRoom,
    );
    final outcome = await refresher.refreshIfDue();
    expect(outcome.status, DormEnergyBackgroundStatus.disabled);
  });

  test('不在上午 / 晚上时段时跳过', () async {
    final storage = _MemoryStorage();
    await seed(storage, memos: const [cRoom]);
    var calls = 0;
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 13, 30),
      refreshNanjing: (_) async {
        calls++;
        return cRoom;
      },
    );
    final outcome = await refresher.refreshIfDue();
    expect(outcome.status, DormEnergyBackgroundStatus.skipped);
    expect(calls, 0);
  });

  test('一个时段逐条刷新全部宿舍：南京同套间各房间与江阴都更新且保留身份', () async {
    final storage = _MemoryStorage();
    await seed(storage, memos: const [cRoom, livingRoom, jiangyinRoom]);
    final refreshedNanjing = <String>[];
    final refreshedJiangyin = <String>[];
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 7),
      refreshNanjing: (memo) async {
        refreshedNanjing.add(memo.key);
        return DormEnergyMemo(
          campus: DormEnergyCampus.nanjing,
          roomLabel: memo.roomLabel,
          balance: memo.roomLabel == '27舍1307客厅' ? 41.0 : 450.0,
        );
      },
      refreshJiangyin: (roomNo) async {
        refreshedJiangyin.add(roomNo);
        return const DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '10舍103',
          balance: 90.0,
        );
      },
    );

    final first = await refresher.refreshIfDue();
    expect(first.status, DormEnergyBackgroundStatus.updated);
    expect(refreshedNanjing, [_nanjingRoomKey, _nanjingLivingKey]);
    expect(refreshedJiangyin, ['10103']);

    final stored = DormEnergyMemo.listFromJsonString(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
    )!;
    expect(stored.length, 3);
    expect(stored[0].balance, 450.0);
    expect(stored[0].key, _nanjingRoomKey);
    expect(stored[1].balance, 41.0);
    expect(stored[1].key, _nanjingLivingKey);
    expect(stored[2].balance, 90.0);
    expect(stored[2].key, '10103');

    expect(
      (await refresher.refreshIfDue()).status,
      DormEnergyBackgroundStatus.skipped,
    );
  });

  test('某条失败只保留该条旧值，其余照常更新，且本时段不再重试', () async {
    final storage = _MemoryStorage();
    await seed(storage, memos: const [cRoom, livingRoom]);
    var calls = 0;
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 19),
      refreshNanjing: (memo) async {
        calls++;
        if (memo.key == _nanjingLivingKey) throw Exception('network down');
        return const DormEnergyMemo(
          campus: DormEnergyCampus.nanjing,
          roomLabel: '27舍1307-C',
          balance: 460.0,
          key: _nanjingRoomKey,
        );
      },
    );

    final first = await refresher.refreshIfDue();
    expect(first.status, DormEnergyBackgroundStatus.updated);
    expect(first.message, contains('network down'));
    expect(calls, 2);

    final stored = DormEnergyMemo.listFromJsonString(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
    )!;
    expect(stored[0].balance, 460.0);
    expect(stored[1].balance, 40.54);

    final second = await refresher.refreshIfDue();
    expect(second.status, DormEnergyBackgroundStatus.skipped);
    expect(calls, 2);
  });

  test('全部失败时状态为失败并保留原摘要', () async {
    final storage = _MemoryStorage();
    await seed(storage, memos: const [cRoom]);
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 19),
      refreshNanjing: (_) async {
        throw Exception('network down');
      },
    );
    final first = await refresher.refreshIfDue();
    expect(first.status, DormEnergyBackgroundStatus.failed);
    expect(first.message, contains('network down'));
    expect(
      (await refresher.refreshIfDue()).status,
      DormEnergyBackgroundStatus.skipped,
    );
    final stored = DormEnergyMemo.listFromJsonString(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
    )!;
    expect(stored.single.balance, 447.12);
  });

  test('旧版单条存档仍可刷新，并保留到列表', () async {
    final storage = _MemoryStorage();
    await storage.setString(
      SettingsRepository.dormEnergyMemoStorageKey,
      '{"campus":"nanjing","room":"27舍1307-C","balance":447.12}',
    );
    var calls = 0;
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 7),
      refreshNanjing: (memo) async {
        calls++;
        return DormEnergyMemo(
          campus: DormEnergyCampus.nanjing,
          roomLabel: memo.roomLabel,
          balance: 455.0,
        );
      },
    );
    final outcome = await refresher.refreshIfDue();
    expect(outcome.status, DormEnergyBackgroundStatus.updated);
    expect(calls, 1);
    final stored = DormEnergyMemo.listFromJsonString(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
    )!;
    expect(stored.single.balance, 455.0);
  });

  test('按归属学号分档读写：只刷新当前学号的宿舍并写回该学号', () async {
    const sidA = '2026000001';
    const sidB = '2026000002';
    final storage = _MemoryStorage();
    await storage.setString(
      SettingsRepository.dormEnergyAccountIdStorageKey,
      sidA,
    );
    String memosKey(String sid) => SettingsRepository.dormEnergyAccountKey(
      SettingsRepository.dormEnergyMemosStorageKey,
      sid,
    );
    await storage.setString(
      memosKey(sidA),
      DormEnergyMemo.encodeList(const [jiangyinRoom]),
    );
    await storage.setString(
      memosKey(sidB),
      DormEnergyMemo.encodeList(const [cRoom]),
    );
    await storage.setString(
      SettingsRepository.dormEnergyMemosStorageKey,
      DormEnergyMemo.encodeList(const [livingRoom]),
    );

    var nanjingCalls = 0;
    final refreshedJiangyin = <String>[];
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 7),
      refreshNanjing: (memo) async {
        nanjingCalls++;
        return null;
      },
      refreshJiangyin: (roomNo) async {
        refreshedJiangyin.add(roomNo);
        return const DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '10舍103',
          balance: 90.0,
        );
      },
    );

    final outcome = await refresher.refreshIfDue();
    expect(outcome.status, DormEnergyBackgroundStatus.updated);
    expect(refreshedJiangyin, ['10103']);
    expect(nanjingCalls, 0);

    final storedA = DormEnergyMemo.listFromJsonString(
      storage.getString(memosKey(sidA)),
    )!;
    expect(storedA.single.balance, 90.0);
    final storedB = DormEnergyMemo.listFromJsonString(
      storage.getString(memosKey(sidB)),
    )!;
    expect(storedB.single.balance, 447.12);
    final global = DormEnergyMemo.listFromJsonString(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
    )!;
    expect(global.single.balance, 40.54);
  });

  test('刷新时段标记按学号分档：一个学号刷新过不阻塞另一个学号', () async {
    const sidA = '2026000001';
    const sidB = '2026000002';
    final storage = _MemoryStorage();
    String memosKey(String sid) => SettingsRepository.dormEnergyAccountKey(
      SettingsRepository.dormEnergyMemosStorageKey,
      sid,
    );
    Future<void> bind(String sid) async {
      await storage.setString(
        SettingsRepository.dormEnergyAccountIdStorageKey,
        sid,
      );
      await storage.setString(
        memosKey(sid),
        DormEnergyMemo.encodeList(const [jiangyinRoom]),
      );
    }

    var calls = 0;
    final refresher = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 7),
      refreshJiangyin: (_) async {
        calls++;
        return const DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '10舍103',
          balance: 90.0,
        );
      },
    );

    await bind(sidA);
    expect(
      (await refresher.refreshIfDue()).status,
      DormEnergyBackgroundStatus.updated,
    );
    await bind(sidB);
    expect(
      (await refresher.refreshIfDue()).status,
      DormEnergyBackgroundStatus.updated,
    );
    expect(calls, 2);

    await storage.setString(
      SettingsRepository.dormEnergyAccountIdStorageKey,
      sidA,
    );
    expect(
      (await refresher.refreshIfDue()).status,
      DormEnergyBackgroundStatus.skipped,
    );
    expect(calls, 2);
    expect(
      storage.getString(
        SettingsRepository.dormEnergyAccountKey(
          DormEnergyBackgroundRefresher.lastSlotStorageKey,
          sidA,
        ),
      ),
      isNotNull,
    );
    expect(
      storage.getString(
        SettingsRepository.dormEnergyAccountKey(
          DormEnergyBackgroundRefresher.lastSlotStorageKey,
          sidB,
        ),
      ),
      isNotNull,
    );
  });
}
