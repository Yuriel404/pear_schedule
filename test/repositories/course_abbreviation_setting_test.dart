import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

void main() {
  test('使用缩写默认关闭并可持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(settings.useCourseAbbreviations, isFalse);

    await settings.setUseCourseAbbreviations(true);
    expect(settings.useCourseAbbreviations, isTrue);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.useCourseAbbreviations, isTrue);
  });
}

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
