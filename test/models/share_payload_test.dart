import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/share_payload.dart';

void main() {
  group('ShareSchedulePayload', () {
    test('本地课表导出后字段完整', () {
      const courses = [
        CourseBlockData(
          source: CourseDataSource.remote,
          title: '电机学',
          teacher: '耿伟伟',
          location: 'II-405',
          dayIndex: 1,
          startSection: 0,
          sectionCount: 2,
          color: Color(0xFF2979FF),
          activeWeeks: [5, 3, 1, 1],
        ),
        CourseBlockData(
          source: CourseDataSource.exam,
          title: '电机学考试',
          location: '',
          teacher: '',
          dayIndex: 2,
          startSection: 5,
          sectionCount: 2,
          color: Color(0xFFF6B38A),
          activeWeeks: [12],
        ),
      ];

      final payload = ShareSchedulePayload.fromCourses(
        courses: courses,
        owner: '同学',
      );

      expect(payload.courses.length, 1, reason: '考试不进分享内容');
      final course = payload.courses.single;
      expect(course.title, '电机学');
      expect(course.dayIndex, 1);
      expect(course.startSection, 1, reason: '本地 0 起的节次索引要转成协议 1 起');
      expect(course.sectionCount, 2);
      expect(course.weeks, [1, 3, 5], reason: '周次需要去重并排序');
      expect(course.color, 0xFF2979FF);
      expect(payload.maxWeek, 5);
      expect(payload.owner, '同学');
    });

    test('JSON 往返不丢字段', () {
      final payload = ShareSchedulePayload(
        owner: '同学',
        title: '2026 秋',
        school: '南京理工大学',
        semesterStart: '2026-08-31',
        maxWeek: 20,
        sectionTimes: const [
          ShareSectionTime(section: 1, start: '08:00', end: '08:50'),
        ],
        courses: const [
          ShareCourse(
            title: '控制工程基础【英】',
            teacher: '向峥嵘',
            location: 'II-218',
            dayIndex: 0,
            startSection: 1,
            sectionCount: 2,
            weeks: [7, 8, 9],
            color: 0xFFFF1744,
            note: '带教材',
            weekNotes: {'8': '调课到周四'},
            courseCode: '21420102',
            credit: '3',
          ),
        ],
      );

      final restored = ShareSchedulePayload.fromJson(payload.toJson());

      expect(restored.owner, payload.owner);
      expect(restored.title, payload.title);
      expect(restored.school, payload.school);
      expect(restored.semesterStart, payload.semesterStart);
      expect(restored.maxWeek, payload.maxWeek);
      expect(restored.sectionTimes.single.start, '08:00');
      final course = restored.courses.single;
      expect(course.teacher, '向峥嵘');
      expect(course.location, 'II-218');
      expect(course.weeks, [7, 8, 9]);
      expect(course.note, '带教材');
      expect(course.weekNotes['8'], '调课到周四');
      expect(course.courseCode, '21420102');
      expect(course.credit, '3');
    });

    test('转本地课程块时周次备注还原成整型键', () {
      final payload = ShareSchedulePayload.fromJson({
        'v': 1,
        'courses': [
          {
            'title': '人工智能基础',
            'teacher': '蔡骅',
            'location': 'II-103',
            'dayIndex': 1,
            'startSection': 1,
            'sectionCount': 2,
            'weeks': [11, 12],
            'weekNotes': {'12': '机房上课'},
          },
        ],
      });

      final blocks = payload.toCourseBlocks(
        colorResolver: (title) => const Color(0xFF9A8AE6),
      );

      expect(blocks.length, 1);
      final block = blocks.single;
      expect(block.source, CourseDataSource.custom);
      expect(block.startSection, 0, reason: '协议 1 起的节次要转回本地 0 起索引');
      expect(block.weekNotes, {12: '机房上课'});
      expect(block.color, const Color(0xFF9A8AE6), reason: '载荷无颜色时用本地配色');
      expect(block.activeWeeks, [11, 12]);
    });

    test('载荷自带颜色时优先使用', () {
      final payload = ShareSchedulePayload.fromJson({
        'courses': [
          {
            'title': '电机学',
            'dayIndex': 1,
            'startSection': 1,
            'sectionCount': 2,
            'weeks': [1],
            'color': 0xFF2979FF,
          },
        ],
      });

      final blocks = payload.toCourseBlocks(
        colorResolver: (title) => const Color(0xFF9A8AE6),
      );

      expect(blocks.single.color, const Color(0xFF2979FF));
    });

    test('本地课表导出再导入后节次索引保持不变', () {
      const courses = [
        CourseBlockData(
          title: '电机学',
          location: 'II-405',
          teacher: '耿伟伟',
          dayIndex: 1,
          startSection: 4,
          sectionCount: 2,
          color: Color(0xFF2979FF),
          activeWeeks: [1, 2],
        ),
      ];
      final payload = ShareSchedulePayload.fromCourses(courses: courses);

      expect(payload.courses.single.startSection, 5);
      final restored = payload.toCourseBlocks(
        colorResolver: (title) => const Color(0xFF9A8AE6),
      );
      expect(restored.single.startSection, 4);
      expect(restored.single.sectionCount, 2);
    });
  });
}
