import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/viewmodels/course_query_view_model.dart';

void main() {
  group('结果按冲突情况筛选', () {
    test('「全部」：可蹭、冲突、判断不了的都留下', () {
      for (final conflicting in [true, false, null]) {
        expect(
          conflictFilterAccepts(CourseConflictFilter.all, conflicting),
          isTrue,
          reason: 'conflicting=$conflicting',
        );
      }
    });

    test('「可蹭」：只剔掉明确冲突的', () {
      expect(
        conflictFilterAccepts(CourseConflictFilter.auditable, false),
        isTrue,
      );
      expect(
        conflictFilterAccepts(CourseConflictFilter.auditable, true),
        isFalse,
      );
    });

    test('「冲突」：只剔掉明确可蹭的', () {
      expect(
        conflictFilterAccepts(CourseConflictFilter.conflicting, true),
        isTrue,
      );
      expect(
        conflictFilterAccepts(CourseConflictFilter.conflicting, false),
        isFalse,
      );
    });

    // 关键边界：教务没给上课时间、或周次对不上时判不出冲突。
    // 两种筛选都必须保留它，否则用户会"凭空少一门课"。
    test('判断不了（null）的条目在「可蹭」「冲突」下都保留', () {
      for (final filter in [
        CourseConflictFilter.auditable,
        CourseConflictFilter.conflicting,
      ]) {
        expect(
          conflictFilterAccepts(filter, null),
          isTrue,
          reason: '$filter',
        );
      }
    });
  });
}
