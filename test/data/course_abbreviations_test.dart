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
  });
}
