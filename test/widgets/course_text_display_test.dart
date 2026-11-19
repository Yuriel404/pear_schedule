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

  test('只动括号与罗马序号，其它全角字符与内容不受影响', () {
    expect(
      scheduleCardText('大学物理，实验（二）', halfWidthBrackets: true),
      '大学物理，实验(二)',
    );
    expect(scheduleCardText('', halfWidthBrackets: true), '');
  });

  group('罗马序号统一成 Unicode 罗马数字', () {
    test('括号内的拉丁序号', () {
      expect(unifyRomanNumerals('程序设计基础（I）'), '程序设计基础（Ⅰ）');
      expect(unifyRomanNumerals('英语辩论(II)'), '英语辩论(Ⅱ)');
      expect(unifyRomanNumerals('设计表达（III）'), '设计表达（Ⅲ）');
      expect(unifyRomanNumerals('水污染控制工程(IV)'), '水污染控制工程(Ⅳ)');
    });

    test('小写与括号内空格一并收掉', () {
      expect(unifyRomanNumerals('基础日语（v）'), '基础日语（Ⅴ）');
      expect(unifyRomanNumerals('民乐表演艺术实践( vi )'), '民乐表演艺术实践(Ⅵ)');
      expect(unifyRomanNumerals('军事体育（vii）'), '军事体育（Ⅶ）');
    });

    test('紧跟中文的裸序号', () {
      expect(unifyRomanNumerals('基础日语III'), '基础日语Ⅲ');
      expect(unifyRomanNumerals('大学英语iv'), '大学英语Ⅳ');
      expect(unifyRomanNumerals('广告设计课程设计I'), '广告设计课程设计Ⅰ');
    });

    test('英文课名里的拉丁字母一个都不动', () {
      // 教务真实课名，全局替换会把它们毁掉。
      expect(unifyRomanNumerals('MIX 信号处理'), 'MIX 信号处理');
      expect(unifyRomanNumerals('VISUAL C++程序设计'), 'VISUAL C++程序设计');
      expect(unifyRomanNumerals('VISUAL BASIC 程序设计'), 'VISUAL BASIC 程序设计');
      expect(unifyRomanNumerals('Midas NFX 有限元分析软件'), 'Midas NFX 有限元分析软件');
      expect(unifyRomanNumerals('ANSYS Workbench设计、仿真与优化'), 'ANSYS Workbench设计、仿真与优化');
      // 中文开头但结尾是英文缩写：`数据` + `AI` 不该变成 `数据AⅠ`。
      expect(unifyRomanNumerals('数据结构AI'), '数据结构AI');
    });

    test('已经是罗马数字的原样保留', () {
      expect(unifyRomanNumerals('高等数学（Ⅰ）'), '高等数学（Ⅰ）');
      expect(unifyRomanNumerals('基础日语Ⅳ'), '基础日语Ⅳ');
      expect(unifyRomanNumerals('Ⅳ-A109（南京 第四教学楼）'), 'Ⅳ-A109（南京 第四教学楼）');
    });

    test('与「全角括号转半角」组合：半角括号 + 罗马数字', () {
      expect(
        scheduleCardText('程序设计基础（I）', halfWidthBrackets: true),
        '程序设计基础(Ⅰ)',
      );
      expect(
        scheduleCardText('程序设计基础（I）', halfWidthBrackets: false),
        '程序设计基础（Ⅰ）',
      );
    });

    test('【英】不动', () {
      expect(
        scheduleCardText('机器人导论（I）【英】', halfWidthBrackets: true),
        '机器人导论(Ⅰ)【英】',
      );
      expect(unifyRomanNumerals('大学物理实验（Ⅱ）【英】'), '大学物理实验（Ⅱ）【英】');
    });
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

    test('分组名没跟着转半角也能拆开（内部归一化兜底）', () {
      final title = scheduleCardText(
        '体育（Ⅲ）-篮球（提高）',
        halfWidthBrackets: true,
      );
      // 标题已是半角、分组名还是全角：过去尾部对不上就退回硬截断，
      // 现在按归一化比较，照样拆得开。
      final split = splitCardTitleGroup(title, '篮球（提高）');
      expect(split?.subject, '体育(Ⅲ)');
      // 返回标题里的实际写法，保证渲染出来的分组名与标题同源。
      expect(split?.group, '篮球(提高)');
    });

    test('分组名里的罗马数字写法不同也能匹配', () {
      final split = splitCardTitleGroup('体育-足球III', '足球Ⅲ');
      expect(split?.subject, '体育');
      expect(split?.group, '足球III');
    });

    test('课程名自身带「-」时，按最后一个「-」切', () {
      final split = splitCardTitleGroup('MIX-信号处理-B', 'B');
      expect(split?.subject, 'MIX-信号处理');
      expect(split?.group, 'B');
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
