import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/widgets/course_text_display.dart';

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
  test('关闭时原样返回，不做任何替换', () {
    expect(
      scheduleCardText(
        '高等数学（甲）',
        halfWidthBrackets: false,
      ),
      '高等数学（甲）',
    );
  });

  test('开启时全角括号换成半角', () {
    expect(
      scheduleCardText('高等数学（甲）', halfWidthBrackets: true),
      '高等数学(甲)',
    );
    expect(
      scheduleCardText('Ⅳ-A109（南京 第四教学楼）', halfWidthBrackets: true),
      'Ⅳ-A109(南京 第四教学楼)',
    );
  });

  test('只动括号，其它全角字符与内容不受影响', () {
    expect(
      scheduleCardText('大学物理，实验（二）', halfWidthBrackets: true),
      '大学物理，实验(二)',
    );
    expect(scheduleCardText('', halfWidthBrackets: true), '');
  });

  test('设置项默认关闭，且能持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.halfWidthBracketsInSchedule, isFalse);

    await settings.setHalfWidthBracketsInSchedule(true);
    expect(settings.halfWidthBracketsInSchedule, isTrue);

    // 换一个实例、同一份存储：值要从存档里恢复回来。
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.halfWidthBracketsInSchedule, isTrue);
  });
}
