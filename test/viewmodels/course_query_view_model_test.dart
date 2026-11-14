import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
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
        expect(conflictFilterAccepts(filter, null), isTrue, reason: '$filter');
      }
    });
  });

  group('按课程名补齐课程信息', () {
    CourseBlockData course({
      required String title,
      required String code,
      required String credit,
    }) {
      return CourseBlockData(
        title: title,
        location: 'I-201',
        teacher: '教师',
        courseCode: code,
        credit: credit,
        dayIndex: 0,
        startSection: 0,
        sectionCount: 2,
        color: Colors.blue,
        activeWeeks: const [1],
      );
    }

    test('名称排版差异可命中；同名多编号时不猜课程号', () {
      final courses = [
        course(title: '数据结构（A）', code: 'A001', credit: '3'),
        course(title: '数据结构（A）', code: 'A002', credit: '3'),
        course(title: '大学英语', code: 'B001', credit: '2'),
      ];

      final ambiguous = courseInfoByName(courses, '数据结构(A)');
      expect(ambiguous.courseCode, isEmpty);
      expect(ambiguous.credit, '3');

      final unique = courseInfoByName(courses, ' 大学英语 ');
      expect(unique.courseCode, 'B001');
      expect(unique.credit, '2');
    });
  });
}
