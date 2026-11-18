import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/viewmodels/schedule_view_model.dart';

/// 考试条目折进课表时，「画格子的位置」和「显示的时间」是两回事。
///
/// 真实数据（2026-2027-1，账号实网抓取）：
/// `高等数学（Ⅰ） | 2026-11-18 13:30~15:30 | 江阴格物C103 | 座位 22`
///
/// 13:30 不对应任何上课节次，只能折到「包含起始时刻的那一节」= 第 6 节
/// （14:00-14:45），结束 15:30 落在第 7 节 → 格子画成 14:00-15:35。
/// 那个范围只用于布局，详情页必须显示教务原文，否则和用户看到的备注对不上。
void main() {
  ExamEntry exam({
    String courseName = '高等数学（Ⅰ）',
    String examTime = '2026-11-18 13:30~15:30',
    String examRoom = '江阴格物C103',
    String seatNumber = '22',
  }) => ExamEntry(
    semester: '2026-2027-1',
    courseCode: '11123301',
    courseName: courseName,
    examTime: examTime,
    examRoom: examRoom,
    seatNumber: seatNumber,
  );

  List<CourseBlockData> build(List<ExamEntry> exams) =>
      ScheduleViewModel.buildExamCourses(
        exams: exams,
        // 2026-2027-1 的开学日期
        semesterStartDate: DateTime(2026, 8, 24),
        minWeek: ScheduleViewModel.minWeek,
        maxWeek: 30,
      );

  group('考试条目折进课表', () {
    test('考试时间用教务原文，不是按节次反算出来的时间', () {
      final course = build([exam()]).single;
      expect(course.examTimeText, '2026-11-18 13:30~15:30');
    });

    test('备注里不再重复考试时间，只留座位', () {
      final course = build([exam()]).single;
      expect(course.note, '座位 22');
      expect(course.note.contains('13:30'), isFalse);
    });

    test('没有座位号时备注为空，详情页不会多出一行空备注', () {
      final course = build([exam(seatNumber: '')]).single;
      expect(course.note, isEmpty);
    });

    test('13:30 折到第 6 节：起止节次只用于画格子', () {
      final course = build([exam()]).single;
      expect(course.startSection, 5); // 第 6 节，14:00
      expect(course.sectionCount, 2); // 覆盖到第 7 节，15:35
    });

    test('带真实起止钟点：13:30 → 810，15:30 → 930', () {
      final course = build([exam()]).single;
      expect(course.clockStartMinute, 13 * 60 + 30);
      expect(course.clockEndMinute, 15 * 60 + 30);
      expect(course.hasClockAnchor, isTrue);
    });

    test('日期换算成周次与星期：2026-11-18 是第 13 周星期三', () {
      final course = build([exam()]).single;
      expect(course.activeWeeks, [13]);
      expect(course.dayIndex, 2);
    });

    test('地点与标题照教务取值', () {
      final course = build([exam()]).single;
      expect(course.location, '江阴格物C103');
      expect(course.title, '高等数学（Ⅰ）（考试）');
      expect(course.source, CourseDataSource.exam);
    });

    test('时间格式对不上的考试跳过，不硬塞到某个格子里', () {
      expect(build([exam(examTime: '考试时间待定')]), isEmpty);
    });

    test('开学前的考试跳过', () {
      expect(build([exam(examTime: '2026-08-01 09:00~11:00')]), isEmpty);
    });

    test('没设开学日期时一条都不生成（日期算不出来）', () {
      final courses = ScheduleViewModel.buildExamCourses(
        exams: [exam()],
        semesterStartDate: null,
        minWeek: 1,
        maxWeek: 30,
      );
      expect(courses, isEmpty);
    });
  });

  group('CourseBlockData.examTimeText', () {
    test('JSON 往返保留原文', () {
      final course = build([exam()]).single;
      final restored = CourseBlockData.fromJson(course.toJson());
      expect(restored.examTimeText, '2026-11-18 13:30~15:30');
    });

    test('空值不写进 JSON，老存档体积不变', () {
      final course = build([exam()]).single;
      final json = course.copyWith(examTimeText: '').toJson();
      expect(json.containsKey('examTimeText'), isFalse);
    });

    test('copyWith 改备注不会把原文洗掉', () {
      final course = build([exam()]).single;
      expect(course.copyWith(note: '带计算器').examTimeText,
          '2026-11-18 13:30~15:30');
    });

    test('非考试课程默认空串，详情页走原来的节次显示', () {
      final course = CourseBlockData(
        title: '电路',
        location: 'IV-106',
        teacher: '张老师',
        dayIndex: 0,
        startSection: 1,
        sectionCount: 2,
        color: const Color(0xFF8FD3C7),
        activeWeeks: const [1],
      );
      expect(course.examTimeText, isEmpty);
    });
  });

  group('真实钟点锚定', () {
    CourseBlockData course({
      required int dayIndex,
      required int startSection,
      required int sectionCount,
      int? clockStart,
      int? clockEnd,
      String title = '课',
    }) => CourseBlockData(
      title: title,
      location: '',
      teacher: '',
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      color: const Color(0xFF8FD3C7),
      activeWeeks: const [13],
      clockStartMinute: clockStart,
      clockEndMinute: clockEnd,
    );

    test('普通课程没有钟点锚定，位置仍由节次决定', () {
      final plain = course(dayIndex: 2, startSection: 5, sectionCount: 2);
      expect(plain.hasClockAnchor, isFalse);
      final json = plain.toJson();
      expect(json.containsKey('clockStartMinute'), isFalse);
      expect(json.containsKey('clockEndMinute'), isFalse);
    });

    test('钟点随 JSON 往返保留', () {
      final examCourse = build([exam()]).single;
      final restored = CourseBlockData.fromJson(examCourse.toJson());
      expect(restored.clockStartMinute, 810);
      expect(restored.clockEndMinute, 930);
    });

    test('copyWith 改备注不会把钟点洗掉', () {
      final examCourse = build([exam()]).single;
      final edited = examCourse.copyWith(note: '带计算器');
      expect(edited.clockStartMinute, 810);
      expect(edited.clockEndMinute, 930);
    });

    test('两个带钟点的块按时间求交，不看节次', () {
      // 10:00-11:00 与 10:30-12:00 重叠
      final early = course(
        dayIndex: 0,
        startSection: 0,
        sectionCount: 1,
        clockStart: 600,
        clockEnd: 660,
      );
      final late = course(
        dayIndex: 0,
        startSection: 0,
        sectionCount: 1,
        clockStart: 630,
        clockEnd: 720,
      );
      expect(early.overlapsWith(late), isTrue);
      // 首尾相接不算重叠
      final adjacent = course(
        dayIndex: 0,
        startSection: 0,
        sectionCount: 1,
        clockStart: 660,
        clockEnd: 700,
      );
      expect(early.overlapsWith(adjacent), isFalse);
    });
  });
}
