import '../repositories/schedule_repository.dart';
import 'package:flutter/material.dart' show Color;
import '../data/course_color_palette.dart';
import '../models/course_block_data.dart';
import 'view_model.dart';

class CustomCoursesViewModel extends ViewModel {
  final ScheduleRepository _schedule;
  CustomCoursesViewModel(this._schedule) : super([_schedule]);
  Future<void> Function(CourseBlockData) get addCustomCourse =>
      _schedule.addCustomCourse;
  List<CourseBlockData> get customCourses => _schedule.customCourses;
  Future<void> Function(String) get deleteCustomCourse =>
      _schedule.deleteCustomCourse;
  Future<void> Function(CourseBlockData) get updateCustomCourse =>
      _schedule.updateCustomCourse;

  /// 教务课程的本地编辑：与自定义课程同一编辑器，按周次段分开保存。
  Future<void> upsertCourseOverride(
    CourseBlockData course, {
    CourseBlockData? base,
  }) => _schedule.upsertCourseOverride(course, base: base);
  List<int> parseWeeks(String input) {
    final text = input
        .replaceAll('，', ',')
        .replaceAll('、', ',')
        .replaceAll('周', '')
        .replaceAll('第', '')
        .trim();
    if (text.isEmpty) {
      return const [];
    }
    final values = <int>{};
    for (final part in text.split(',')) {
      final item = part.trim();
      if (item.isEmpty) {
        continue;
      }
      final match = RegExp(r'^(\d+)(?:-(\d+))?$').firstMatch(item);
      if (match == null) {
        return const [];
      }
      final start = int.parse(match.group(1)!);
      final end = int.parse(match.group(2) ?? match.group(1)!);
      if (start < 1 || end > 25 || start > end) {
        return const [];
      }
      for (var week = start; week <= end; week++) {
        values.add(week);
      }
    }
    final result = values.toList()..sort();
    return result;
  }

  String weeksToInput(List<int> weeks) {
    if (weeks.isEmpty) {
      return '1';
    }
    final sorted = [...weeks]..sort();
    final ranges = <String>[];
    var start = sorted.first;
    var previous = sorted.first;
    for (var index = 1; index < sorted.length; index++) {
      final current = sorted[index];
      if (current == previous + 1) {
        previous = current;
        continue;
      }
      ranges.add(start == previous ? '$start' : '$start-$previous');
      start = current;
      previous = current;
    }
    ranges.add(start == previous ? '$start' : '$start-$previous');
    return ranges.join(',');
  }

  Color colorForCustomCourse(String title) {
    final assignedColors = <String, Color>{};
    final usedColorValues = <int>{};
    for (final course in customCourses) {
      assignedColors.putIfAbsent(course.title.trim(), () => course.color);
      usedColorValues.add(course.color.toARGB32());
    }
    return allocateCourseColor(
      title,
      assignedColors: assignedColors,
      usedColorValues: usedColorValues,
    );
  }

  CourseBlockData buildCourse({
    String id = '',
    required String title,
    required String weeks,
    required String note,
    Map<int, String> weekNotes = const {},
    required String location,
    required String teacher,
    required int dayIndex,
    required int startSection,
    required int sectionCount,
    int? clockStartMinute,
    int? clockEndMinute,
    Color? color,
  }) {
    final name = title.trim();
    if (name.isEmpty) throw const FormatException('请输入课程名称');
    final activeWeeks = parseWeeks(weeks);
    if (activeWeeks.isEmpty) throw const FormatException('请输入有效的上课周次');
    if (dayIndex < 0 ||
        dayIndex > 6 ||
        startSection < 0 ||
        sectionCount < 1 ||
        startSection + sectionCount > 14) {
      throw const FormatException('请选择有效的上课节次');
    }
    return CourseBlockData(
      id: id,
      source: CourseDataSource.custom,
      title: name,
      note: note.trim(),
      weekNotes: weekNotes,
      location: location.trim(),
      teacher: teacher.trim(),
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      clockStartMinute: clockStartMinute,
      clockEndMinute: clockEndMinute,
      // 编辑已有课程时沿用原颜色：编辑界面不负责改色（改色在详情面板里），
      // 每次保存都重新分配会把课程颜色悄悄换掉。
      color: color ?? colorForCustomCourse(name),
      activeWeeks: activeWeeks,
    );
  }

  List<CourseBlockData> get sortedCourses =>
      [...customCourses]..sort((left, right) {
        final day = left.dayIndex.compareTo(right.dayIndex);
        return day != 0 ? day : left.startSection.compareTo(right.startSection);
      });
}
