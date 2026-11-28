import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_adjustment.dart';
import 'package:njust_schedule/models/course_adjustment_resolver.dart';
import 'package:njust_schedule/models/course_block_data.dart';

CourseBlockData _course({
  int startSection = 2,
  int sectionCount = 3,
  int? clockStart = 10 * 60 + 5,
  int? clockEnd = 11 * 60 + 40,
}) {
  return CourseBlockData(
    id: 'c1',
    title: '高等数学',
    location: '教三-201',
    teacher: '刘老师',
    dayIndex: 0,
    startSection: startSection,
    sectionCount: sectionCount,
    color: const Color(0xFF8FD3C7),
    activeWeeks: const [1, 2, 3],
    clockStartMinute: clockStart,
    clockEndMinute: clockEnd,
  );
}

CourseAdjustment _adjustment({
  int? startSection,
  int? sectionCount,
  String? location,
}) {
  return CourseAdjustment(
    id: 'a1',
    courseKey: '',
    dayIndex: 0,
    weeks: const <int>{},
    startSection: startSection,
    sectionCount: sectionCount,
    location: location,
    updatedAt: DateTime(2026, 11, 27),
  );
}

void main() {
  group('调课与钟点锚点', () {
    test('改节次时丢掉钟点锚点，否则卡片会停在原时刻', () {
      final resolver = CourseAdjustmentResolver(
        (course) => [_adjustment(startSection: 5, sectionCount: 2)],
      );
      final result = resolver.effective(_course(), 1);
      expect(result.startSection, 5);
      expect(result.sectionCount, 2);
      expect(result.hasClockAnchor, isFalse);
    });

    test('只改地点时保留钟点锚点', () {
      final resolver = CourseAdjustmentResolver(
        (course) => [_adjustment(location: '教一-101')],
      );
      final result = resolver.effective(_course(), 1);
      expect(result.location, '教一-101');
      expect(result.hasClockAnchor, isTrue);
    });

    test('自定义课程不参与调课', () {
      final custom = _course().copyWith(source: CourseDataSource.custom);
      final resolver = CourseAdjustmentResolver(
        (course) => [_adjustment(startSection: 5)],
      );
      final result = resolver.effective(custom, 1);
      expect(result.startSection, 2);
      expect(result.hasClockAnchor, isTrue);
    });
  });
}
