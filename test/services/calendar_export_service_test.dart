import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/services/calendar_export_service.dart';

void main() {
  const service = CalendarExportService();
  // 2026-09-07 是星期一，作为该学期第 1 周的第 1 天。
  final semesterStart = DateTime(2026, 9, 7);

  CourseBlockData buildCourse({
    required List<int> weeks,
    int dayIndex = 0,
    int startSection = 0,
    int sectionCount = 2,
    String id = 'course-1',
    String title = '高等数学',
    String location = '教三-201',
    String teacher = '刘老师',
    String note = '',
    CourseDataSource source = CourseDataSource.remote,
  }) {
    return CourseBlockData(
      id: id,
      source: source,
      title: title,
      note: note,
      location: location,
      teacher: teacher,
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      color: const Color(0xFF8FD3C7),
      activeWeeks: weeks,
    );
  }

  int eventCountOf(String ics) => 'BEGIN:VEVENT'.allMatches(ics).length;

  List<String> uidsOf(String ics) =>
      RegExp(r'UID:(.+)').allMatches(ics).map((m) => m.group(1)!).toList();

  test('按周次与星期推算日期，按小节换算起止时间', () {
    // 第 2 周星期三 = 开学日 + 7 天（第 2 周）+ 2 天（周三）。
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [2], dayIndex: 2),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );

    expect(ics, contains('DTSTART;TZID=Asia/Shanghai:20260916T080000'));
    expect(ics, contains('DTEND;TZID=Asia/Shanghai:20260916T093500'));
    expect(ics, contains('SUMMARY:高等数学'));
    expect(ics, contains('LOCATION:教三-201'));
  });

  test('不连续周次逐个展开为独立日程（而不是写成每周重复）', () {
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1, 3, 5]),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );

    expect(eventCountOf(ics), 3);
    expect(ics, contains('20260907T080000'));
    expect(ics, contains('20260921T080000'));
    expect(ics, contains('20261005T080000'));
  });

  test('剔除越界周次，避免算出学期开始前的日期', () {
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [0, 1, 26]),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );

    expect(eventCountOf(ics), 1);
  });

  test('「网课」小节没有钟点，退化为全天日程且不设闹钟', () {
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1], startSection: 13, sectionCount: 1),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 15,
    );

    expect(ics, contains('DTSTART;VALUE=DATE:20260907'));
    expect(ics, contains('DTEND;VALUE=DATE:20260908'));
    expect(ics, isNot(contains('VALARM')));
  });

  test('转义 ICS 里的特殊字符', () {
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1], title: r'A,B;C\D', location: 'E\nF'),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );

    expect(ics, contains(r'SUMMARY:A\,B\;C\\D'));
    // 默认模式：换行写成 \n（华为、Google、Apple 日历会还原成换行）。
    expect(ics, contains(r'LOCATION:E\nF'));
  });

  test('默认每条信息一行：换行按 RFC 写成字面 \\n', () {
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1], note: '带\n换行的备注'),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );

    // 描述较长会被折行，先把续行拼回去再取完整值。
    final unfolded = ics.replaceAll('\r\n ', '');
    final description = RegExp(
      r'DESCRIPTION:(.+)',
    ).firstMatch(unfolded)!.group(1)!;
    expect(description, contains(r'第 1 周 周一\n第 1-2 节'));
    expect(description, contains(r'\n备注：带\n换行的备注'));
  });

  test('单行模式：条目用空格分隔，不出现换行转义', () {
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1], note: '带\n换行的备注'),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
      descriptionStyle: CalendarDescriptionStyle.inline,
    );

    final unfolded = ics.replaceAll('\r\n ', '');
    final description = RegExp(
      r'DESCRIPTION:(.+)',
    ).firstMatch(unfolded)!.group(1)!;
    expect(description, isNot(contains(r'\n')));
    expect(description, contains('第 1 周 周一  第 1-2 节'));
    expect(description, contains('备注：带 换行的备注'));
  });

  test('UID 稳定：重复导入会覆盖旧日程，而不是叠出重复课表', () {
    final courses = [
      buildCourse(weeks: const [1, 2]),
    ];
    final first = service.buildIcs(
      courses: courses,
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );
    final second = service.buildIcs(
      courses: courses,
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );

    final uids = uidsOf(first);
    expect(uids.length, 2);
    expect(uids.toSet().length, 2, reason: '同一门课的不同周次必须是不同 UID');
    expect(uidsOf(second), uids);
  });

  test('按 RFC 5545 折行，且中文不会被截成半个字', () {
    final ics = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1], location: '教三' * 120),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );

    final lines = const LineSplitter().convert(ics);
    expect(lines.length, greaterThan(1));
    for (final line in lines) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
    // 折行只是排版，内容本身不能被改写。
    expect(ics.replaceAll('\r\n ', ''), contains('教三' * 120));
  });

  test('提醒分钟数决定有没有 VALARM', () {
    final withAlarm = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1]),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 15,
    );
    expect(withAlarm, contains('BEGIN:VALARM'));
    expect(withAlarm, contains('TRIGGER:-PT15M'));

    final withoutAlarm = service.buildIcs(
      courses: [
        buildCourse(weeks: const [1]),
      ],
      semesterStart: semesterStart,
      remindBeforeMinutes: 0,
    );
    expect(withoutAlarm, isNot(contains('VALARM')));
  });

  test('导出范围按来源过滤：教务、自定义、考试', () {
    final remote = buildCourse(
      weeks: const [1],
      id: 'remote',
      source: CourseDataSource.remote,
    );
    final custom = buildCourse(
      weeks: const [1],
      id: 'custom',
      source: CourseDataSource.custom,
    );
    final exam = buildCourse(
      weeks: const [1],
      id: 'exam',
      source: CourseDataSource.exam,
    );

    final selected = service.selectCourses(
      courses: [remote, custom],
      exams: [exam],
      scope: const CalendarExportScope(
        includeRemote: true,
        includeCustom: false,
        includeExams: true,
      ),
    );

    expect(selected.map((course) => course.id), ['remote', 'exam']);
  });

  test('日程数量等于每门课的有效周次数之和', () {    final courses = [
      buildCourse(weeks: const [1, 2, 3]),
      buildCourse(weeks: const [1], id: 'course-2'),
    ];
    expect(service.eventCountOf(courses), 4);
  });

  test('考试按教务钟点导出，不按节次反算（13:30 不该变成 14:00）', () {
    final exam = buildCourse(
      weeks: const [1],
      dayIndex: 2,
      startSection: 5,
      sectionCount: 2,
      id: 'exam|11123301|2026-09-09 13:30~15:30',
      title: '高等数学（Ⅰ）（考试）',
      location: '江阴格物C103',
      source: CourseDataSource.exam,
    ).copyWith(
      examTimeText: '2026-09-09 13:30~15:30',
      clockStartMinute: 13 * 60 + 30,
      clockEndMinute: 15 * 60 + 30,
    );

    final ics = service.buildIcs(
      courses: [exam],
      semesterStart: semesterStart,
      remindBeforeMinutes: 15,
    );

    // 第 1 周星期三 = 2026-09-09
    expect(ics, contains('DTSTART;TZID=Asia/Shanghai:20260909T133000'));
    expect(ics, contains('DTEND;TZID=Asia/Shanghai:20260909T153000'));
    // 描述里写钟点，不写「第 6-7 节」——那个范围是画格子用的近似值
    expect(ics, contains('13:30-15:30'));
    expect(ics, isNot(contains('第 6-7 节')));
  });

  test('文件名使用 .ics 扩展名', () {
    expect(
      CalendarExportService.fileNameFor(now: DateTime(2026, 9, 30, 14, 30, 12)),
      'njust_schedule_20260930_143012.ics',
    );
  });

  test('分享参数只带文件、不带 text，避免文件管理把 .ics 存成 .txt', () {
    const fileName = 'njust_schedule_20261022_033412.ics';
    final params = service.buildShareParams(
      'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n',
      fileName: fileName,
    );

    expect(params.text, isNull);
    expect(params.subject, '梨课程课表');
    expect(params.fileNameOverrides, [fileName]);
    expect(params.files, hasLength(1));
    expect(params.files!.single.mimeType, 'text/calendar');
    expect(params.downloadFallbackEnabled, isTrue);
  });
}
