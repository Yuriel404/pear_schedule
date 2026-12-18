import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_schedule_dates.dart';

void main() {
  final semesterStart = DateTime(2026, 9, 7); // 周一

  group('CourseScheduleDates', () {
    test('教学周 + 星期换算成具体日期', () {
      expect(
        CourseScheduleDates.dateFor(
          semesterStartDate: semesterStart,
          week: 1,
          dayIndex: 0,
        ),
        DateTime(2026, 9, 7),
      );
      expect(
        CourseScheduleDates.dateFor(
          semesterStartDate: semesterStart,
          week: 2,
          dayIndex: 0,
        ),
        DateTime(2026, 9, 14),
      );
      expect(
        CourseScheduleDates.dateFor(
          semesterStartDate: semesterStart,
          week: 1,
          dayIndex: 6,
        ),
        DateTime(2026, 9, 13),
      );
    });

    test('具体日期折回教学周与星期，越界或缺少开学日期返回 null', () {
      expect(
        CourseScheduleDates.locate(
          semesterStartDate: semesterStart,
          date: DateTime(2026, 9, 23),
        ),
        (week: 3, dayIndex: 2),
      );
      expect(
        CourseScheduleDates.locate(
          semesterStartDate: semesterStart,
          date: DateTime(2026, 9, 6),
        ),
        isNull,
      );
      expect(
        CourseScheduleDates.locate(
          semesterStartDate: null,
          date: DateTime(2026, 9, 23),
        ),
        isNull,
      );
      expect(
        CourseScheduleDates.locate(
          semesterStartDate: semesterStart,
          date: semesterStart.add(const Duration(days: 25 * 7)),
        ),
        isNull,
      );
    });

    test('一组周次展开为升序具体日期', () {
      final dates = CourseScheduleDates.datesFor(
        semesterStartDate: semesterStart,
        weeks: const [3, 1, 2, 1],
        dayIndex: 0,
      );
      expect(dates.map((item) => item.week), [1, 2, 3]);
      expect(dates.map((item) => item.date), [
        DateTime(2026, 9, 7),
        DateTime(2026, 9, 14),
        DateTime(2026, 9, 21),
      ]);
    });

    test('统一日期行使用中文月日与星期', () {
      expect(CourseScheduleDates.weekdayLabel(0), '星期一');
      expect(CourseScheduleDates.weekdayLabel(6), '星期日');
      expect(
        CourseScheduleDates.fullLine(
          DateTime(2026, 9, 7),
          dayIndex: 0,
          timeText: '08:00-09:35',
        ),
        '9月7日  星期一 08:00-09:35',
      );
    });
  });
}
