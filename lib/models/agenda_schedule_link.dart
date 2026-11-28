import 'course_block_data.dart';
import 'section_clock.dart';

/// 课程的钟点区间文本，例：`08:00-09:35`；网课返回「网课」。
String agendaCourseTimeText(CourseBlockData course) {
  if (course.hasClockAnchor) {
    return SectionClock.clockText(
      course.clockStartMinute!,
      course.clockEndMinute!,
    );
  }
  final start = SectionClock.startMinuteOf(course.startSection);
  if (start == null) return SectionClock.onlineLabel;
  final lastIndex = course.startSection + course.sectionCount - 1;
  final end = SectionClock.endMinuteOf(lastIndex) ?? (start + 45);
  return SectionClock.clockText(start, end);
}

/// 课程身份键，口径与 `courseKeyOf` 完全一致：课程号优先，否则「课名|教师」。
///
/// 日程条目只存这个键，不存课程对象。教务重同步、课程改名之前，键都保持稳定；
/// 课程被删除后条目保留，界面凭 [CourseBlockData.title] 的快照仍然能显示。
String agendaCourseKeyOf(CourseBlockData course) {
  final code = course.courseCode.trim();
  if (code.isNotEmpty) return 'code:$code';
  return 'name:${course.title.trim()}|${course.teacher.trim()}';
}

/// 某一日期实际要上的课。
///
/// 与周课表的判定完全一致：先由开学日期算出周次与星期，再按 `activeWeeks`
/// 过滤。没有开学日期时返回空列表——此时无法确定这一周上不上这门课，
/// 宁可不显示，也不把不属于该周的课画进当天。
///
/// [effective] 用来套用本地课程调整（改时间、改教室）；不传时按教务原值返回。
List<CourseBlockData> agendaCoursesOn({
  required DateTime date,
  required DateTime? semesterStartDate,
  required List<CourseBlockData> courses,
  CourseBlockData Function(CourseBlockData course, int week)? effective,
}) {
  final start = semesterStartDate;
  if (start == null) return const [];
  final normalizedStart = DateTime(start.year, start.month, start.day);
  final normalizedDate = DateTime(date.year, date.month, date.day);
  final offset = normalizedDate.difference(normalizedStart).inDays;
  if (offset < 0) return const [];
  final week = offset ~/ 7 + 1;
  final dayIndex = normalizedDate.weekday - 1;
  final result = <CourseBlockData>[];
  for (final course in courses) {
    if (course.dayIndex != dayIndex) continue;
    if (!course.activeWeeks.contains(week)) continue;
    result.add(effective == null ? course : effective(course, week));
  }
  result.sort((left, right) {
    final bySection = left.startSection.compareTo(right.startSection);
    return bySection != 0 ? bySection : left.title.compareTo(right.title);
  });
  return result;
}
