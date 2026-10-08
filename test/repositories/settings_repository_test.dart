import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 内存版存档，与 `test/widgets/course_text_display_test.dart` 里的同款。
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
  test('数据收集默认关闭，且默认视为尚未询问过', () async {
    final settings = LocalSettingsRepository(
      _MemoryStorage(),
      ImagePickerService(),
    );
    await settings.restore();

    // 默认必须是关闭：不是「默认开启、可关闭」，而是必须用户明确同意。
    expect(settings.dataCollectionEnabled, isFalse);
    // 没问过：首次启动要弹一次询问。
    expect(settings.dataCollectionAsked, isFalse);
  });

  test('授权后写入存档，重启（换实例）仍然有效', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    await settings.setDataCollectionEnabled(true);
    expect(settings.dataCollectionEnabled, isTrue);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.dataCollectionEnabled, isTrue);
  });

  test('撤回授权后写入存档，重启不会偷偷恢复收集', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    await settings.setDataCollectionEnabled(true);

    await settings.setDataCollectionEnabled(false);
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    // 关键：存档里是显式的 false，而不是「没有这个键」——两者都按关闭处理，
    // 但显式 false 才能证明「用户拒绝过」这件事被记住了。
    expect(reopened.dataCollectionEnabled, isFalse);
    expect(storage.values[LocalSettingsRepository.dataCollectionEnabledKey], false);
  });

  test('拒绝授权也记为已询问，避免每次冷启动反复弹窗', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    // 用户点了「暂不开启」：授权保持关闭，但标记为问过。
    await settings.markDataCollectionAsked();
    expect(settings.dataCollectionEnabled, isFalse);
    expect(settings.dataCollectionAsked, isTrue);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.dataCollectionAsked, isTrue);
  });
}
