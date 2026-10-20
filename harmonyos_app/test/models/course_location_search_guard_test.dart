import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_location_filter.dart';
import 'package:njust_schedule/models/course_location_search_guard.dart';

void main() {
  /// 一个"用了高级筛选"的条件：只看某个上课院系。
  const withFilter = CourseLocationFilters(teachingDepartment: '003');

  group('课程名查询准入', () {
    test('关键词与筛选可以同时给', () {
      expect(
        CourseLocationSearchGuard.blockerFor('高等数学', withFilter),
        isNull,
      );
    });

    test('用了筛选时关键词长度不限：留空或只写一个字都放行', () {
      expect(CourseLocationSearchGuard.blockerFor('', withFilter), isNull);
      expect(CourseLocationSearchGuard.blockerFor('   ', withFilter), isNull);
      expect(CourseLocationSearchGuard.blockerFor('大', withFilter), isNull);
    });

    test('没用筛选时关键词至少两个字', () {
      expect(
        CourseLocationSearchGuard.blockerFor(
          '大',
          CourseLocationFilters.empty,
        ),
        isNotNull,
      );
      expect(
        CourseLocationSearchGuard.blockerFor(
          '大学',
          CourseLocationFilters.empty,
        ),
        isNull,
      );
    });

    test('关键词与筛选同时为空才被挡下，并给出统一说明', () {
      expect(
        CourseLocationSearchGuard.blockerFor('', CourseLocationFilters.empty),
        CourseLocationSearchGuard.conditionHint,
      );
      expect(
        CourseLocationSearchGuard.blockerFor('  ', CourseLocationFilters.empty),
        CourseLocationSearchGuard.conditionHint,
      );
    });
  });
}
