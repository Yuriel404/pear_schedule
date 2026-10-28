import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/viewmodels/free_classrooms_view_model.dart';

void main() {
  // 2026-08-24 是周一，作为第 1 周第 1 天。
  final start = DateTime(2026, 8, 24);

  group('周次 + 星期 → 具体日期', () {
    test('第 1 周周一就是学期开始日期', () {
      expect(
        freeClassroomDate(semesterStartDate: start, week: 1, weekday: 1),
        DateTime(2026, 8, 24),
      );
    });

    test('第 2 周周三是开学日 + 9 天', () {
      expect(
        freeClassroomDate(semesterStartDate: start, week: 2, weekday: 3),
        DateTime(2026, 9, 2),
      );
    });

    test('第 1 周周日是开学日 + 6 天', () {
      expect(
        freeClassroomDate(semesterStartDate: start, week: 1, weekday: 7),
        DateTime(2026, 8, 30),
      );
    });

    test('跨年学期能正确进位', () {
      final winterStart = DateTime(2026, 12, 28);
      expect(
        freeClassroomDate(semesterStartDate: winterStart, week: 3, weekday: 1),
        DateTime(2027, 1, 11),
      );
    });

    test('开学日期带时分秒时只按日期计算', () {
      expect(
        freeClassroomDate(
          semesterStartDate: DateTime(2026, 8, 24, 23, 59),
          week: 1,
          weekday: 2,
        ),
        DateTime(2026, 8, 25),
      );
    });
  });

  group('日期是否在可查询范围内', () {
    test('开学当天与第 25 周周日都在范围内', () {
      expect(
        isFreeClassroomDateInRange(
          semesterStartDate: start,
          day: DateTime(2026, 8, 24),
        ),
        isTrue,
      );
      expect(
        isFreeClassroomDateInRange(
          semesterStartDate: start,
          day: start.add(const Duration(days: 25 * 7 - 1)),
        ),
        isTrue,
      );
    });

    test('开学前一天越界（不能静默算成第 1 周）', () {
      expect(
        isFreeClassroomDateInRange(
          semesterStartDate: start,
          day: DateTime(2026, 8, 23),
        ),
        isFalse,
      );
    });

    test('第 26 周第一天越界', () {
      expect(
        isFreeClassroomDateInRange(
          semesterStartDate: start,
          day: start.add(const Duration(days: 25 * 7)),
        ),
        isFalse,
      );
    });
  });

  group('日期 → 周次', () {
    test('开学当天是第 1 周', () {
      expect(
        freeClassroomWeekOf(semesterStartDate: start, day: DateTime(2026, 8, 24)),
        1,
      );
    });

    test('第 7 天仍是第 1 周，第 8 天进入第 2 周', () {
      expect(
        freeClassroomWeekOf(semesterStartDate: start, day: DateTime(2026, 8, 30)),
        1,
      );
      expect(
        freeClassroomWeekOf(semesterStartDate: start, day: DateTime(2026, 8, 31)),
        2,
      );
    });

    test('开学前按第 1 周处理', () {
      expect(
        freeClassroomWeekOf(semesterStartDate: start, day: DateTime(2026, 8, 20)),
        1,
      );
    });

    test('超过上限夹到 maxWeek', () {
      expect(
        freeClassroomWeekOf(
          semesterStartDate: start,
          day: start.add(const Duration(days: 7 * 40)),
        ),
        FreeClassroomsViewModel.maxWeek,
      );
    });

    test('与日期换算互为逆运算', () {
      for (var week = 1; week <= FreeClassroomsViewModel.maxWeek; week++) {
        for (var weekday = 1; weekday <= 7; weekday++) {
          final date = freeClassroomDate(
            semesterStartDate: start,
            week: week,
            weekday: weekday,
          );
          expect(
            freeClassroomWeekOf(semesterStartDate: start, day: date),
            week,
            reason: 'week=$week weekday=$weekday',
          );
        }
      }
    });
  });
}
