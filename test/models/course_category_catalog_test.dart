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
      expect(
        catalog.categoryOf(courseCode: '00000496'),
        '自然科技类',
      );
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

    test('课程号优先于课程名', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('A1', '甲课程', '人文素养类'),
        _row('B1', '乙课程', '艺术审美类'),
      ])!;

      expect(
        catalog.categoryOf(courseCode: 'A1', courseName: '乙课程'),
        '人文素养类',
      );
      expect(
        catalog.categoryOf(courseCode: '未收录', courseName: '乙课程'),
        '艺术审美类',
      );
    });

    test('名称归一化：全半角括号、空白、罗马数字与大小写', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('C1', '高等数学（Ⅰ）', '自然科技类'),
        _row('C2', 'Python 程序设计', '自然科技类'),
      ])!;

      expect(
        catalog.categoryOf(courseName: '高等数学(I)'),
        '自然科技类',
      );
      expect(
        catalog.categoryOf(courseName: ' 高等数学 ( i ) '),
        '自然科技类',
      );
      expect(
        catalog.categoryOf(courseName: 'python程序设计'),
        '自然科技类',
      );
    });

    test('同名课程对应多个类别时不替用户挑一个', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('X1', '同名课程', '自然科技类'),
        _row('X2', '同名课程', '人文素养类'),
      ])!;

      expect(catalog.categoryOf(courseName: '同名课程'), isNull);
      // 课程号本身仍然可以精确匹配。
      expect(catalog.categoryOf(courseCode: 'X2'), '人文素养类');
    });

    test('同名且同类别时仍可按名称匹配', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('X1', '同名课程', '自然科技类'),
        _row('X2', '同名课程', '自然科技类'),
      ])!;

      expect(catalog.categoryOf(courseName: '同名课程'), '自然科技类');
    });

    test('同一课程号对应不同类别时不按课程号匹配', () {
      final catalog = CourseCategoryCatalog.tryParse([
        _row('A1', '甲课程', '自然科技类'),
        _row('A1', '甲课程', '人文素养类'),
      ])!;

      expect(catalog.categoryOf(courseCode: 'A1'), isNull);
    });
  });
}
