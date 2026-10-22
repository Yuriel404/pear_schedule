import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/schedule_data.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/day_schedule_plan.dart';

CourseBlockData _course({
  String title = '电机学',
  String location = 'IV-A102',
  String note = '',
  CourseDataSource source = CourseDataSource.remote,
  int dayIndex = 0,
  int startSection = 0,
  int sectionCount = 1,
  Color color = const Color(0xFF9A8AE6),
}) {
  return CourseBlockData(
    source: source,
    title: title,
    note: note,
    location: location,
    teacher: '任课教师',
    dayIndex: dayIndex,
    startSection: startSection,
    sectionCount: sectionCount,
    color: color,
    activeWeeks: const [1],
  );
}

DateTime _at(int hour, int minute, [int second = 0]) {
  return DateTime(2026, 10, 22, hour, minute, second);
}

void main() {
  const planner = DaySchedulePlanner();
  final course = _course();

  group('DaySchedulePlanner 实时提醒', () {
    test('课前 10 分钟显示即将上课并倒计时', () {
      final plan = planner.build(
        courses: [course],
        now: _at(7, 50),
        liveStatus: true,
      );

      expect(plan.reminder?.notice, DayScheduleNotice.upcoming);
      expect(plan.reminder?.minutesRemaining, 10);
    });

    test('早于课前 10 分钟不显示提醒', () {
      final plan = planner.build(
        courses: [course],
        now: _at(7, 49),
        liveStatus: true,
      );

      expect(plan.reminder, isNull);
    });

    test('上课期间显示距下课分钟数', () {
      final plan = planner.build(
        courses: [course],
        now: _at(8, 20),
        liveStatus: true,
      );

      expect(plan.reminder?.notice, DayScheduleNotice.ongoing);
      expect(plan.reminder?.minutesRemaining, 25);
    });

    test('下课前 5 分钟切换为即将下课，到点后消失', () {
      final endingSoon = planner.build(
        courses: [course],
        now: _at(8, 40),
        liveStatus: true,
      );
      final ended = planner.build(
        courses: [course],
        now: _at(8, 45),
        liveStatus: true,
      );

      expect(endingSoon.reminder?.notice, DayScheduleNotice.endingSoon);
      expect(endingSoon.reminder?.minutesRemaining, 5);
      expect(ended.reminder, isNull);
    });

    test('关闭状态在即将上课、正在上课、即将下课之间保持一致', () {
      final key = DayScheduleSlot.fromCourse(
        course,
        times: scheduleTimes,
        endTimes: scheduleEndTimes,
      ).periodKey;
      final dismissed = {key};

      for (final now in [_at(7, 55), _at(8, 20), _at(8, 41)]) {
        final plan = planner.build(
          courses: [course],
          now: now,
          liveStatus: true,
          dismissedPeriodKeys: dismissed,
        );
        expect(plan.reminder, isNull, reason: 'now=$now');
      }
    });

    test('历史或未来日期不生成提醒和下一项', () {
      final plan = planner.build(
        courses: [
          _course(),
          _course(startSection: 3, title: '自动控制原理'),
        ],
        now: _at(8, 20),
        liveStatus: false,
      );

      expect(plan.slots, hasLength(2));
      expect(plan.reminder, isNull);
      expect(plan.next, isNull);
      expect(plan.minutesUntilNext, isNull);
    });
  });

  group('DaySchedulePlanner 日程类型', () {
    test('无固定时间的网课保留展示，但不参与提醒和下一项', () {
      final online = _course(
        title: '在线专题',
        startSection: scheduleTimes.length - 1,
      );
      final plan = planner.build(
        courses: [online],
        now: _at(8, 20),
        liveStatus: true,
      );

      expect(plan.slots, hasLength(1));
      expect(plan.slots.single.hasFixedTime, isFalse);
      expect(plan.slots.single.sectionLabel, '网课');
      expect(plan.slots.single.clockLabel, '时间待定');
      expect(plan.reminder, isNull);
      expect(plan.next, isNull);
    });

    test('考试使用原始起止时间，并能成为下一项', () {
      final exam = _course(
        title: '电路原理',
        note: '考试时间 10:00-10:30 · 座位 A-12',
        source: CourseDataSource.exam,
        startSection: 3,
        sectionCount: 2,
        color: const Color(0xFFF6B38A),
      );
      final plan = planner.build(
        courses: [course, exam],
        now: _at(8, 20),
        liveStatus: true,
      );

      final examSlot = plan.slots.singleWhere(
        (slot) => slot.kind == DayScheduleKind.exam,
      );
      expect(examSlot.clockLabel, '10:00-10:30');
      expect(plan.next?.kind, DayScheduleKind.exam);
      expect(plan.next?.clockLabel, '10:00-10:30');
      expect(plan.minutesUntilNext, 100);
    });

    test('自定义日程能成为当前提醒和下一项', () {
      final custom = _course(
        title: '社团活动',
        source: CourseDataSource.custom,
        startSection: 5,
      );
      final current = planner.build(
        courses: [custom],
        now: _at(13, 55),
        liveStatus: true,
      );
      final next = planner.build(
        courses: [course, custom],
        now: _at(9, 0),
        liveStatus: true,
      );

      expect(current.reminder?.slot.kind, DayScheduleKind.custom);
      expect(current.reminder?.notice, DayScheduleNotice.upcoming);
      expect(next.next?.kind, DayScheduleKind.custom);
      expect(next.next?.course.title, '社团活动');
    });

    test('重叠安排全部计入，关闭后下一项跳过被关闭的时段', () {
      final overlapping = _course(title: '同期课程');
      final later = _course(title: '自动控制原理', startSection: 3);
      final active = planner.build(
        courses: [course, overlapping, later],
        now: _at(8, 20),
        liveStatus: true,
      );
      final dismissed = planner.build(
        courses: [course, overlapping, later],
        now: _at(8, 20),
        liveStatus: true,
        dismissedPeriodKeys: {active.reminder!.slot.periodKey},
      );

      expect(active.overlappingReminderSlots, hasLength(2));
      expect(dismissed.reminder, isNull);
      expect(dismissed.next?.course.title, '自动控制原理');
    });
  });
}
