import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/course_abbreviations.dart';

void main() {
  group('课程简写', () {
    test('关闭时保留教务原始课程名', () {
      expect(
        courseDisplayName('毛泽东思想和中国特色社会主义理论体系概论', useAbbreviations: false),
        '毛泽东思想和中国特色社会主义理论体系概论',
      );
    });

    test('开启时使用高频映射', () {
      expect(
        courseDisplayName('毛泽东思想和中国特色社会主义理论体系概论', useAbbreviations: true),
        '毛概',
      );
      expect(courseDisplayName('概率论与数理统计', useAbbreviations: true), '概统');
    });

    test('没有映射的课程保持原名', () {
      expect(courseDisplayName('软件工程导论', useAbbreviations: true), '软件工程导论');
    });

    // 教务的课名带罗马数字序号与分班后缀，缩写表是裸名。整名匹配一条都中不了，
    // 所以按最长前缀替换、尾巴原样留下。
    test('带序号与分班后缀也能命中：高数（Ⅰ）-B', () {
      expect(courseDisplayName('高等数学（Ⅰ）', useAbbreviations: true), '高数（Ⅰ）');
      expect(
        courseDisplayName('高等数学（Ⅰ）-B', useAbbreviations: true),
        '高数（Ⅰ）-B',
      );
      expect(courseDisplayName('大学英语（Ⅱ）', useAbbreviations: true), '大英（Ⅱ）');
    });

    test('序号刻意保留：高数（Ⅰ）与高数（Ⅱ）不能压成同一个名字', () {
      expect(
        courseDisplayName('高等数学（Ⅰ）', useAbbreviations: true),
        isNot(courseDisplayName('高等数学（Ⅱ）', useAbbreviations: true)),
      );
    });

    test('前缀替换只动匹配到的那一段，后面的字原样留着', () {
      expect(
        courseDisplayName('大学英语视听说', useAbbreviations: true),
        '大英视听说',
      );
    });

    test('前后空格不影响命中', () {
      expect(courseDisplayName('  高等数学  ', useAbbreviations: true), '高数');
    });

    test('空课名不炸', () {
      expect(courseDisplayName('', useAbbreviations: true), '');
      expect(courseDisplayName('   ', useAbbreviations: true), '   ');
    });
  });
}
