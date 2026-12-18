import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/share_payload.dart';
import 'package:njust_schedule/services/share_ics_renderer.dart';

void main() {
  test('渲染分享日历与后端规则一致', () {
    final result = renderShareIcs(
      const ShareSchedulePayload(
        title: '2026 秋',
        semesterStart: '2026-08-31',
        sectionTimes: [
          ShareSectionTime(section: 1, start: '08:00', end: '08:50'),
          ShareSectionTime(section: 2, start: '09:00', end: '09:50'),
          ShareSectionTime(section: 3, start: '10:10', end: '11:00'),
        ],
        courses: [
          ShareCourse(
            title: '电机学',
            teacher: '耿伟伟',
            location: 'II-405',
            dayIndex: 0,
            startSection: 1,
            sectionCount: 2,
            weeks: [2, 1, 1],
          ),
          ShareCourse(
            title: '控制工程基础, 双语;测试',
            location: 'II-218',
            dayIndex: 2,
            startSection: 3,
            sectionCount: 1,
            weeks: [1],
            note: '带教材',
          ),
        ],
      ),
      code: 'abc',
      uidDomain: 'share.example.com',
      now: DateTime.utc(2026, 11, 27),
    );

    expect(result.eventCount, 3);
    expect(result.warnings, isEmpty);
    expect(result.content, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(result.content, contains('X-WR-CALNAME:2026 秋'));
    expect(result.content, contains('UID:abc-1@share.example.com'));
    expect(result.content, contains('DTSTART:20260831T000000Z'));
    expect(result.content, contains('DTEND:20260831T015000Z'));
    expect(result.content, contains('DTSTART:20260907T000000Z'));
    expect(result.content, contains(r'SUMMARY:控制工程基础\, 双语\;测试'));
    expect(result.content, contains(r'DESCRIPTION:教师：耿伟伟\n第 1 周'));
    expect(result.content, contains(r'DESCRIPTION:第 1 周\n备注：带教材'));
    expect(result.content, endsWith('END:VCALENDAR\r\n'));
  });

  test('长行按 75 字节折行且不劈开 UTF-8 字符', () {
    final result = renderShareIcs(
      ShareSchedulePayload(
        semesterStart: '2026-08-31',
        sectionTimes: const [
          ShareSectionTime(section: 1, start: '08:00', end: '08:50'),
        ],
        courses: [
          ShareCourse(
            title: '课' * 80,
            dayIndex: 0,
            startSection: 1,
            sectionCount: 1,
            weeks: const [1],
          ),
        ],
      ),
      code: 'abc',
    );
    for (final line in const LineSplitter().convert(result.content)) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
  });

  test('缺少开学日期时拒绝本地渲染', () {
    expect(
      () => renderShareIcs(
        const ShareSchedulePayload(
          sectionTimes: [
            ShareSectionTime(section: 1, start: '08:00', end: '08:50'),
          ],
          courses: [
            ShareCourse(
              title: '电机学',
              dayIndex: 0,
              startSection: 1,
              sectionCount: 1,
              weeks: [1],
            ),
          ],
        ),
        code: 'abc',
      ),
      throwsFormatException,
    );
  });
}
