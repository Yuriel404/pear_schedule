import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/score_simulation_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';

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

void main() {
  late _MemoryStorage prefs;
  late LocalScoreSimulationRepository repo;

  setUp(() {
    prefs = _MemoryStorage();
    repo = LocalScoreSimulationRepository(prefs);
  });

  test('初始没有任何模拟', () {
    expect(repo.scoreFor('2026-2027-1|1001'), isNull);
    expect(repo.hasAnySimulation, isFalse);
    expect(repo.hasPending, isFalse);
    expect(repo.simulationVisible, isTrue);
  });

  test('显示开关只改展示态，不动存档、不落盘', () async {
    repo.setScore('k1', '95');
    await repo.save();
    expect(repo.scoreFor('k1'), '95');

    var notifications = 0;
    void countChange() => notifications++;
    repo.addListener(countChange);

    repo.simulationVisible = false;
    expect(repo.simulationVisible, isFalse);
    expect(notifications, 1);
    // 存档语义完全不受开关影响。
    expect(repo.scoreFor('k1'), '95');
    expect(repo.hasAnySimulation, isTrue);
    expect(
      prefs.getString(ScoreSimulationRepository.storageKey),
      contains('95'),
    );

    // 新实例（模拟重启）总是回到「显示模拟」。
    final fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.simulationVisible, isTrue);

    repo.simulationVisible = false;
    expect(notifications, 1, reason: '重复设置同一个值不应重复通知');
    repo.simulationVisible = true;
    expect(notifications, 2);
    repo.removeListener(countChange);
  });

  test('编辑只进内存，冷启动（restore）后丢失', () async {
    repo.setScore('k1', '95');
    expect(repo.scoreFor('k1'), '95');
    expect(repo.hasPending, isTrue);
    expect(prefs.getString(ScoreSimulationRepository.storageKey), isNull);

    final fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.scoreFor('k1'), isNull);
  });

  test('保存后落盘，重启仍在', () async {
    repo.setScore('k1', '88.5');
    await repo.save();
    expect(repo.hasPending, isFalse);

    final fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.scoreFor('k1'), '88.5');
    expect(fresh.hasAnySimulation, isTrue);
    expect(fresh.hasPending, isFalse);
  });

  test('撤销已保存的模拟：本次立即还原，保存后写回磁盘', () async {
    repo.setScore('k1', '77');
    await repo.save();

    repo.removeScore('k1');
    expect(repo.scoreFor('k1'), isNull);
    expect(repo.hasAnySimulation, isFalse);
    expect(repo.hasPending, isTrue);

    var fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.scoreFor('k1'), '77');

    await repo.save();
    fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.scoreFor('k1'), isNull);
  });

  test('清除全部会删掉存档', () async {
    repo.setScore('k1', '90');
    repo.setScore('k2', '良');
    await repo.save();
    expect(prefs.getString(ScoreSimulationRepository.storageKey), isNotNull);

    await repo.clearAll();
    expect(repo.hasAnySimulation, isFalse);
    expect(prefs.getString(ScoreSimulationRepository.storageKey), isNull);

    final fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.scoreFor('k1'), isNull);
    expect(fresh.scoreFor('k2'), isNull);
  });

  test('损坏的存档不会抛错', () async {
    await prefs.setString(ScoreSimulationRepository.storageKey, 'not json');
    final fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.hasAnySimulation, isFalse);
  });

  test('旧版本模拟键迁移到规范键并清理旧键', () async {
    const legacy = '2026-2027-1|name:体育（Ⅲ）-橄榄球';
    const canonical = '2026-2027-1|name:体育（Ⅲ）';
    await prefs.setString(
      ScoreSimulationRepository.storageKey,
      jsonEncode({legacy: '95'}),
    );
    await repo.restore();
    await repo.migrateLegacyKeys({
      canonical: [legacy],
    });
    expect(repo.scoreFor(canonical), '95');
    expect(repo.scoreFor(legacy), isNull);

    final fresh = LocalScoreSimulationRepository(prefs);
    await fresh.restore();
    expect(fresh.scoreFor(canonical), '95');
    expect(fresh.scoreFor(legacy), isNull);
    expect(
      prefs.getString(ScoreSimulationRepository.storageKey),
      isNot(contains('橄榄球')),
    );
  });

  test('迁移时规范键已有值则保留规范键', () async {
    const legacy = '2026-2027-1|name:体育（Ⅲ）-橄榄球';
    const canonical = '2026-2027-1|code:PE01';
    await prefs.setString(
      ScoreSimulationRepository.storageKey,
      jsonEncode({canonical: '80', legacy: '95'}),
    );
    await repo.restore();
    await repo.migrateLegacyKeys({
      canonical: [legacy],
    });
    expect(repo.scoreFor(canonical), '80');
    expect(repo.scoreFor(legacy), isNull);
  });

  test('规范键有未保存编辑时先跳过迁移，保存后再收敛', () async {
    const legacy = '2026-2027-1|name:体育（Ⅲ）-橄榄球';
    const canonical = '2026-2027-1|code:PE01';
    await prefs.setString(
      ScoreSimulationRepository.storageKey,
      jsonEncode({legacy: '95'}),
    );
    await repo.restore();
    repo.setScore(canonical, '99');
    await repo.migrateLegacyKeys({
      canonical: [legacy],
    });
    expect(repo.scoreFor(canonical), '99');
    expect(repo.scoreFor(legacy), '95');

    await repo.save();
    await repo.migrateLegacyKeys({
      canonical: [legacy],
    });
    expect(repo.scoreFor(canonical), '99');
    expect(repo.scoreFor(legacy), isNull);
  });

  test('空串视为撤销', () async {
    repo.setScore('k1', '90');
    repo.setScore('k1', '');
    expect(repo.scoreFor('k1'), isNull);
  });

  test('按学号分档：换号后读不到上一个账号的模拟成绩', () async {
    var owner = '20260001';
    final scoped = LocalScoreSimulationRepository(
      prefs,
      accountKeyProvider: () => owner,
    );
    scoped.setScore('k1', '95');
    await scoped.save();
    expect(scoped.scoreFor('k1'), '95');

    owner = '20260002';
    await scoped.restore();
    expect(scoped.scoreFor('k1'), isNull);
    scoped.setScore('k1', '60');
    await scoped.save();

    owner = '20260001';
    await scoped.restore();
    expect(scoped.scoreFor('k1'), '95');
  });
}
