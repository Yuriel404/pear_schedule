import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_schedule_link.dart';
import 'package:njust_schedule/models/course_block_data.dart';

/// 2026-11-27 是周五，第 5 周；开学日期设为 2026-10-26（周一）。
final _semesterStart = DateTime(2026, 10, 26);

CourseBlockData _course({
  String title = '数据结构',
  String teacher = '周老师',
  String courseCode = '21420102',
  int dayIndex = 4,
  List<int> weeks = const [1, 2, 3, 4, 5, 6],
}) {
  return CourseBlockData(
    title: title,
    location: '教二-315',
    teacher: teacher,
    courseCode: courseCode,
    dayIndex: dayIndex,
    startSection: 0,
    sectionCount: 2,
    color: const Color(0xFF8DB6F7),
    activeWeeks: weeks,
  );
}

void main() {
  group('课程身份键', () {
    test('有课程号时用课程号', () {
      expect(agendaCourseKeyOf(_course()), 'code:21420102');
    });

    test('没有课程号时用课名与教师', () {
      final course = _course(courseCode: '');
      expect(agendaCourseKeyOf(course), 'name:数据结构|周老师');
    });
  });

  group('按日期取课', () {
    test('周五第 5 周能取到当天的课', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 11, 27),
        semesterStartDate: _semesterStart,
        courses: [_course()],
      );
      expect(courses.single.title, '数据结构');
    });

    test('周次不匹配时不显示', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 11, 27),
        semesterStartDate: _semesterStart,
        courses: [
          _course(weeks: const [1, 2, 3]),
        ],
      );
      expect(courses, isEmpty);
    });

    test('星期不匹配时不显示', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 11, 27),
        semesterStartDate: _semesterStart,
        courses: [_course(dayIndex: 0)],
      );
      expect(courses, isEmpty);
    });

    test('没有开学日期时不显示课程', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 11, 27),
        semesterStartDate: null,
        courses: [_course()],
      );
      expect(courses, isEmpty);
    });

    test('开学日期之前的日期不显示课程', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 10, 20),
        semesterStartDate: _semesterStart,
        courses: [_course()],
      );
      expect(courses, isEmpty);
    });

    test('跨周计算：开学后第 15 天属于第 3 周', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 11, 9),
        semesterStartDate: _semesterStart,
        courses: [
          _course(dayIndex: 0, weeks: const [3]),
        ],
      );
      expect(courses, hasLength(1));
    });

    test('套用调整后的课程', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 11, 27),
        semesterStartDate: _semesterStart,
        courses: [_course()],
        effective: (course, week) => course.copyWith(title: '调整后 $week'),
      );
      expect(courses.single.title, '调整后 5');
    });

    test('结果按节次排序', () {
      final courses = agendaCoursesOn(
        date: DateTime(2026, 11, 27),
        semesterStartDate: _semesterStart,
        courses: [
          _course(title: '第二门').copyWith(startSection: 4),
          _course(title: '第一门', courseCode: 'B').copyWith(startSection: 0),
        ],
      );
      expect(courses.map((course) => course.title), ['第一门', '第二门']);
    });
  });

  group('课程详情新增日程的默认日期', () {
    test('按当前周与课程星期落在课程当天', () {
      expect(
        agendaCourseDateInWeek(
          semesterStartDate: _semesterStart,
          selectedWeek: 5,
          dayIndex: 4,
          wholeSemester: false,
          today: DateTime(2026, 12, 18),
        ),
        DateTime(2026, 11, 27),
      );
    });

    test('整学期或没有开学日期时退回今天', () {
      final today = DateTime(2026, 12, 18, 15, 30);
      expect(
        agendaCourseDateInWeek(
          semesterStartDate: _semesterStart,
          selectedWeek: 5,
          dayIndex: 4,
          wholeSemester: true,
          today: today,
        ),
        DateTime(2026, 12, 18),
      );
      expect(
        agendaCourseDateInWeek(
          semesterStartDate: null,
          selectedWeek: 5,
          dayIndex: 4,
          wholeSemester: false,
          today: today,
        ),
        DateTime(2026, 12, 18),
      );
    });
  });

  group('课程时间文本', () {
    test('普通课程按节次时钟换算', () {
      expect(agendaCourseTimeText(_course()), '08:00-09:35');
    });

    test('带真实钟点的课程直接用钟点', () {
      final exam = _course().copyWith(
        clockStartMinute: 13 * 60 + 30,
        clockEndMinute: 15 * 60 + 30,
      );
      expect(agendaCourseTimeText(exam), '13:30-15:30');
    });

    test('网课没有钟点', () {
      final online = _course().copyWith(startSection: 13, sectionCount: 1);
      expect(agendaCourseTimeText(online), '网课');
    });
  });
}
