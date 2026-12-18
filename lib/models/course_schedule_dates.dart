import '../data/schedule_data.dart';

/// 一次具体上课日期：第几教学周 + 当天的日期。
class CourseOccurrenceDate {
  const CourseOccurrenceDate({required this.week, required this.date});

  final int week;
  final DateTime date;
}

/// 教学周次与日历日期之间的换算。
///
/// 约定与课表表头一致：开学日期是第 1 周周一，`dayIndex` 0 表示周一。
/// 所有计算都先归一化到 UTC 日序号，避免本地时区夏令时把 `inDays` 算成 0/2。
class CourseScheduleDates {
  CourseScheduleDates._();

  static const int maxWeek = 25;

  /// 第 [week] 周、偏移 [dayIndex] 天对应的日期；缺少开学日期或越界返回 null。
  static DateTime? dateFor({
    required DateTime? semesterStartDate,
    required int week,
    required int dayIndex,
  }) {
    if (semesterStartDate == null ||
        week < 1 ||
        week > maxWeek ||
        dayIndex < 0 ||
        dayIndex > 6) {
      return null;
    }
    final start = _utcDate(semesterStartDate);
    final value = start.add(Duration(days: (week - 1) * 7 + dayIndex));
    return DateTime(value.year, value.month, value.day);
  }

  /// 把具体日期折回教学周与星期；不在第 1-[maxWeek] 周内返回 null。
  static ({int week, int dayIndex})? locate({
    required DateTime? semesterStartDate,
    required DateTime date,
    int maxWeek = CourseScheduleDates.maxWeek,
  }) {
    if (semesterStartDate == null) return null;
    final diff = _utcDate(date).difference(_utcDate(semesterStartDate)).inDays;
    if (diff < 0) return null;
    final week = diff ~/ 7 + 1;
    final dayIndex = diff % 7;
    if (week < 1 || week > maxWeek || dayIndex < 0 || dayIndex > 6) {
      return null;
    }
    return (week: week, dayIndex: dayIndex);
  }

  /// 把一组教学周展开成升序的具体日期，去重并丢弃无法换算的项。
  static List<CourseOccurrenceDate> datesFor({
    required DateTime? semesterStartDate,
    required Iterable<int> weeks,
    required int dayIndex,
  }) {
    if (semesterStartDate == null) return const [];
    final sorted = weeks.toSet().toList()..sort();
    final result = <CourseOccurrenceDate>[];
    for (final week in sorted) {
      final date = dateFor(
        semesterStartDate: semesterStartDate,
        week: week,
        dayIndex: dayIndex,
      );
      if (date != null) {
        result.add(CourseOccurrenceDate(week: week, date: date));
      }
    }
    return result;
  }

  /// `0 → 星期一`，与课表页的 `周一` 共用同一份星期顺序。
  static String weekdayLabel(int dayIndex) {
    final index = dayIndex.clamp(0, scheduleDays.length - 1);
    return scheduleDays[index].replaceFirst('周', '星期');
  }

  /// `9月7日`，不带年份：同一学期内看月日最直接。
  static String dateLabel(DateTime date) => '${date.month}月${date.day}日';

  /// 统一的一行具体时间：`9月7日  星期一 08:00-09:35`。
  static String fullLine(
    DateTime date, {
    required int dayIndex,
    String timeText = '',
  }) {
    final clock = timeText.trim();
    return '${dateLabel(date)}  ${weekdayLabel(dayIndex)}'
        '${clock.isEmpty ? '' : ' $clock'}';
  }

  static DateTime _utcDate(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
}
