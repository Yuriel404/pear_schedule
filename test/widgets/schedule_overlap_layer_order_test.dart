import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/course_overlap_order.dart';

CourseBlockData _course({
  required String id,
  required String title,
  required int startSection,
  required int sectionCount,
}) {
  return CourseBlockData(
    id: id,
    source: CourseDataSource.custom,
    title: title,
    location: '教一',
    teacher: '',
    dayIndex: 0,
    startSection: startSection,
    sectionCount: sectionCount,
    color: const Color(0xFF9A8AE6),
    activeWeeks: [1, 2, 3],
  );
}

List<CourseBlockData> _detailOrder(List<CourseBlockData> courses) {
  return [...courses]..sort((left, right) {
    final duration = left.sectionCount.compareTo(right.sectionCount);
    if (duration != 0) return duration;
    final start = left.startSection.compareTo(right.startSection);
    if (start != 0) return start;
    return left.title.compareTo(right.title);
  });
}

List<String> _gridOrder(
  List<CourseBlockData> courses,
  List<String>? savedOrder,
) {
  final order = applyCourseOverlapOrder(
    _detailOrder(courses),
    savedOrder,
  );
  final orderedIds = [for (final course in order) course.id];
  return [
    for (final id in orderedIds)
      order[order.indexWhere((course) => course.id == id)].title,
  ];
}

void main() {
  test('格子重叠顺序与详情默认顺序一致', () {
    final courses = [
      _course(id: 'a', title: '课程甲', startSection: 0, sectionCount: 2),
      _course(id: 'b', title: '课程丙', startSection: 0, sectionCount: 1),
      _course(id: 'c', title: '课程乙', startSection: 1, sectionCount: 1),
    ];
    final detail = _detailOrder(courses);
    expect(
      _gridOrder(courses, null),
      [for (final course in detail) course.title],
    );
  });

  test('用户拖动后的详情顺序同步为格子重叠顺序', () {
    final courses = [
      _course(id: 'a', title: '课程甲', startSection: 0, sectionCount: 2),
      _course(id: 'b', title: '课程丙', startSection: 0, sectionCount: 1),
      _course(id: 'c', title: '课程乙', startSection: 1, sectionCount: 1),
    ];
    final detail = _detailOrder(courses);
    final dragged = [detail[1], detail[2], detail[0]];
    expect(
      _gridOrder(courses, courseOverlapOrderOf(dragged)),
      [for (final course in dragged) course.title],
    );
  });
}
