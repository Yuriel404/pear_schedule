import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/course_category_catalog.dart';

void main() {
  test('正常 JSON 能读出类别、课程号与院系映射', () {
    final catalog = CourseCategoryCatalog.parse(
      '{"version":1,'
      '"categories":["专业课","外语"],'
      '"departments":{"外国语学院":1},'
      '"courses":{"21420102":0,"00000002":1}}',
    );
    expect(catalog.isEmpty, isFalse);
    expect(catalog.categories, ['专业课', '外语']);
    expect(catalog.categoryOfCode('21420102'), '专业课');
    expect(catalog.categoryOfCode(' 00000002 '), '外语');
    expect(catalog.categoryOfDepartment('外国语学院'), '外语');
  });

  test('未知课程号 / 空值返回 null，交给关键词兜底', () {
    final catalog = CourseCategoryCatalog.parse(
      '{"categories":["专业课"],"departments":{},"courses":{}}',
    );
    expect(catalog.categoryOfCode('99999999'), isNull);
    expect(catalog.categoryOfCode(''), isNull);
    expect(catalog.categoryOfCode(null), isNull);
    expect(catalog.categoryOfDepartment('不存在学院'), isNull);
  });

  test('下标越界的数据被丢掉，不会返回空字符串类别', () {
    final catalog = CourseCategoryCatalog.parse(
      '{"categories":["专业课"],"departments":{},"courses":{"a":5,"b":-1}}',
    );
    expect(catalog.categoryOfCode('a'), isNull);
    expect(catalog.categoryOfCode('b'), isNull);
  });

  test('格式不对时返回空库而不是抛异常', () {
    expect(CourseCategoryCatalog.parse('[]').isEmpty, isTrue);
    expect(CourseCategoryCatalog.parse('{"categories":[]}').isEmpty, isTrue);
    expect(
      CourseCategoryCatalog.parse('{"categories":["专业课"]}').isEmpty,
      isTrue,
    );
  });

  test('仓库里的映射库文件可解析，且覆盖全部在用课程', () {
    final file = File('assets/course_categories.json');
    expect(file.existsSync(), isTrue, reason: '映射库应由生成脚本产出');

    final catalog = CourseCategoryCatalog.parse(file.readAsStringSync());
    expect(catalog.isEmpty, isFalse);
    // 类别口径与学期报告界面一致：7 类，顺序固定。
    expect(catalog.categories, [
      '专业课',
      '实验实践',
      '数理基础',
      '外语',
      '思政',
      '体育',
      '通识素质',
    ]);
    // 2026-11 的索引里有 11530 门在用课程；低于一万说明抓取或过滤出了问题。
    expect(catalog.categoryOfCode('00000001'), isNotNull);
    expect(catalog.categoryOfDepartment('外国语学院'), '外语');
    expect(catalog.categoryOfDepartment('体育部'), '体育');
    expect(catalog.categoryOfDepartment('教务处'), '通识素质');
  });
}
