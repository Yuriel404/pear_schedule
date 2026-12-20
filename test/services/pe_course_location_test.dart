import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/services/course_category_catalog.dart';
import 'package:njust_schedule/services/pe_course_location.dart';

CourseBlockData _course({
  String title = '体育（Ⅲ）-橄榄球',
  String courseCode = '',
  CourseDataSource source = CourseDataSource.remote,
}) {
  return CourseBlockData(
    title: title,
    location: '二运篮球场',
    teacher: '张老师',
    courseCode: courseCode,
    source: source,
    dayIndex: 0,
    startSection: 0,
    sectionCount: 2,
    color: const Color(0xFF9A8AE6),
    activeWeeks: const [1],
  );
}

void main() {
  final catalog = CourseCategoryCatalog.parse(
    '{"categories":["专业课","体育"],'
    '"departments":{},"courses":{"PE001":1,"CS001":0}}',
  );

  test('课程号在映射库里归为体育时，课名不像体育也确信是体育课', () {
    expect(
      isConfirmedPeCourse(
        _course(title: '篮球（初级）', courseCode: 'PE001'),
        catalog: catalog,
      ),
      isTrue,
    );
  });

  test('课程号在映射库里归为非体育时，不因课名带体育二字误判', () {
    expect(
      isConfirmedPeCourse(
        _course(title: '体育经济学', courseCode: 'CS001'),
        catalog: catalog,
      ),
      isFalse,
    );
    expect(
      isConfirmedPeCourse(
        _course(title: '体育（Ⅲ）-橄榄球', courseCode: 'CS001'),
        catalog: catalog,
      ),
      isFalse,
    );
  });

  test('课程号未收录时退回保守的课名规则', () {
    expect(
      isConfirmedPeCourse(
        _course(title: '体育（Ⅲ）-橄榄球', courseCode: 'UNKNOWN'),
        catalog: catalog,
      ),
      isTrue,
    );
    expect(
      isConfirmedPeCourse(
        _course(title: '大学体育', courseCode: 'UNKNOWN'),
        catalog: catalog,
      ),
      isTrue,
    );
    expect(
      isConfirmedPeCourse(
        _course(title: '体育经济学', courseCode: 'UNKNOWN'),
        catalog: catalog,
      ),
      isFalse,
    );
    expect(
      isConfirmedPeCourse(
        _course(title: '体育新闻学', courseCode: 'UNKNOWN'),
        catalog: catalog,
      ),
      isFalse,
    );
  });

  test('考试条目与空课名不会被当成体育课', () {
    expect(
      isConfirmedPeCourse(
        _course(title: '体育（Ⅲ）-橄榄球', source: CourseDataSource.exam),
        catalog: catalog,
      ),
      isFalse,
    );
    expect(
      isConfirmedPeCourse(
        _course(title: '', courseCode: 'PE001'),
        catalog: catalog,
      ),
      isTrue,
    );
    expect(isConfirmedPeCourse(_course(title: '')), isFalse);
  });
}
