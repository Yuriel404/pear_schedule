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

  group('卡片标题的分组名', () {
    test('把「-分组名」从课程名末尾拆出来', () {
      final split = splitCardTitleGroup('高等数学（Ⅰ）-B', 'B');
      expect(split?.subject, '高等数学（Ⅰ）');
      expect(split?.group, 'B');
    });

    test('长分组名整体拆出，不会只剩一个字', () {
      final split = splitCardTitleGroup('体育（Ⅲ）-橄榄球', '橄榄球');
      expect(split?.subject, '体育（Ⅲ）');
      expect(split?.group, '橄榄球');
    });

    test('没有分组名 / 标题不以它结尾时不拆', () {
      expect(splitCardTitleGroup('高等数学（Ⅰ）', ''), isNull);
      // 用户手改过课程名，末尾已不是分组名。
      expect(splitCardTitleGroup('高数-提高班', 'B'), isNull);
      // 只剩分组名，没有主体可拆。
      expect(splitCardTitleGroup('-B', 'B'), isNull);
      expect(splitCardTitleGroup('', 'B'), isNull);
    });

    test('半角括号设置对两侧文本一致生效，仍然拆得开', () {
      final title = scheduleCardText(
        '体育（Ⅲ）-篮球（提高）',
        halfWidthBrackets: true,
      );
      final group = scheduleCardText('篮球（提高）', halfWidthBrackets: true);
      final split = splitCardTitleGroup(title, group);
      expect(split?.subject, '体育(Ⅲ)');
      expect(split?.group, '篮球(提高)');
    });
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
