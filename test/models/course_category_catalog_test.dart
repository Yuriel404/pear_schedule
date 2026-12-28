import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_category_catalog.dart';

Map<String, Object?> _row(String code, String name, String category) => {
  'course_code': code,
  'course_name': name,
  'category': category,
};

void main() {
  group('选修课分类表解析', () {
    test('剔除表头与采集时间备注', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('课程号', '课程名', '2026版分类'),
        _row('备注说明', '采集时间', '2026-09-08'),
        _row('00000496', '火灾科学导论', '自然科技类'),
      ]);

      expect(catalog, isNotNull);
      expect(catalog!.length, 1);
      expect(catalog.categoryOfCode('00000496'), '自然科技类');
    });

    test('结构不符或没有有效记录 → null', () {
      expect(CourseCategoryCatalog.tryParse(null), isNull);
      expect(CourseCategoryCatalog.tryParse('{}'), isNull);
      expect(CourseCategoryCatalog.tryParse(<Object?>[]), isNull);
      expect(
        CourseCategoryCatalog.tryParse([_row('', '课程', '自然科技类')]),
        isNull,
      );
      expect(
        CourseCategoryCatalog.tryParse([_row('A1', '课程', '2026-09-08')]),
        isNull,
      );
    });

    test('只认课程号，同名不同课程号不会被归入', () {
      // 必修课 01095101 与通识选修课 HX000019 同名，不能因为名字相同
      // 就把必修课算成通识选修。
      final catalog = CourseCategoryCatalog.tryParse([
        _row('HX000019', '武器装备概论', '自然科技类'),
      ])!;

      expect(catalog.categoryOfCode('HX000019'), '自然科技类');
      expect(catalog.categoryOfCode('01095101'), isNull);
      // 旧调用方式仍可用，但课名不参与匹配。
      expect(
        catalog.categoryOf(courseCode: '01095101', courseName: '武器装备概论'),
        isNull,
      );
    });

    test('课程号两侧空白忽略，空课程号不匹配', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('A1', '甲课程', '人文素养类'),
      ])!;

      expect(catalog.categoryOfCode('  A1  '), '人文素养类');
      expect(catalog.categoryOfCode(''), isNull);
      expect(catalog.categoryOfCode('   '), isNull);
      expect(catalog.categoryOfCode(null), isNull);
    });

    test('同一课程号对应不同类别时不按课程号匹配', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('A1', '甲课程', '自然科技类'),
        _row('A1', '甲课程', '人文素养类'),
      ])!;

      expect(catalog.categoryOfCode('A1'), isNull);
    });
  });
}
