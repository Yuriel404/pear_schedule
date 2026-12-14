import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/pomodoro.dart';
import 'package:njust_schedule/repositories/pomodoro_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, Object> values = <String, Object>{};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key] as String?;

  @override
  bool? getBool(String key) => values[key] as bool?;

  @override
  double? getDouble(String key) => values[key] as double?;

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
  late _MemoryStorage storage;
  late LocalPomodoroRepository repository;

  setUp(() {
    storage = _MemoryStorage();
    repository = LocalPomodoroRepository(storage);
  });

  test('没有存档时使用默认值', () {
    expect(repository.settings.focusMinutes, 25);
    expect(repository.settings.breakMinutes, 5);
    expect(repository.settings.autoStartNext, isFalse);
    expect(repository.completedFocusCount, 0);
    expect(repository.completedFocusDate, isNull);
  });

  test('设置写盘后重新读取仍一致', () async {
    await repository.saveSettings(
      const PomodoroSettings(
        focusMinutes: 30,
        breakMinutes: 10,
        autoStartNext: true,
      ),
    );

    final reopened = LocalPomodoroRepository(storage);
    expect(reopened.settings.focusMinutes, 30);
    expect(reopened.settings.breakMinutes, 10);
    expect(reopened.settings.autoStartNext, isTrue);
  });

  test('存档里的时长超出范围时夹到边界', () {
    storage.values[LocalPomodoroRepository.focusMinutesKey] = 999.0;
    storage.values[LocalPomodoroRepository.breakMinutesKey] = 0.0;

    expect(repository.settings.focusMinutes, PomodoroLimits.maxFocusMinutes);
    expect(repository.settings.breakMinutes, PomodoroLimits.minBreakMinutes);
  });

  test('完成数按日期保存，时间部分被截掉', () async {
    await repository.saveCompletedFocus(
      count: 4,
      date: DateTime(2026, 12, 12, 21, 30),
    );

    final reopened = LocalPomodoroRepository(storage);
    expect(reopened.completedFocusCount, 4);
    expect(reopened.completedFocusDate, DateTime(2026, 12, 12));
  });

  test('日期损坏时按没有记录处理', () {
    storage.values[LocalPomodoroRepository.focusDateKey] = 'not-a-date';
    expect(repository.completedFocusDate, isNull);
  });
}
