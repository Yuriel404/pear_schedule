import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../data/schedule_data.dart';
import '../data/schedule_time_format.dart';
import '../models/course_block_data.dart';
import 'calendar_file_open.dart' as file_open;

/// 还原某门课在某一周的实际形态。
///
/// 课表允许对教务课程做「仅某几周改时间/改地点」的局部调整，导出日历时
/// 每个日程都要用当周的真实形态；默认实现不做任何调整。
typedef CourseWeekResolver =
    CourseBlockData Function(CourseBlockData course, int week);

/// 导出范围：三类来源各自独立开关。
///
/// 教务课程、自定义课程与考试在界面上是分开维护的，导出时也允许分别取舍
/// （例如只想把考试导入日历）。
class CalendarExportScope {
  const CalendarExportScope({
    this.includeRemote = true,
    this.includeCustom = true,
    this.includeExams = true,
  });

  final bool includeRemote;
  final bool includeCustom;
  final bool includeExams;

  bool get isEmpty => !includeRemote && !includeCustom && !includeExams;
}

/// 日程描述里多条信息（周次、节次、教师、地点、备注）的排布方式。
///
/// 换行按 RFC 5545 写成 `\n`：主流日历应用（华为、Google、Apple）会还原成
/// 真实换行；少数应用不做反转义，会把字面量 `\n` 原样显示出来，
/// 这种情况下改用 [CalendarDescriptionStyle.inline]。
enum CalendarDescriptionStyle {
  /// 每条信息一行（默认）。
  newline,

  /// 全部并成一行，用空格分隔：不依赖日历应用还原换行。
  inline,
}

/// 把课表导出为 iCalendar（.ics）文件。
///
/// 为什么不直接写系统日历：写日历要申请读写权限、Web 完全用不了，且各家
/// 系统日历的行为差异很大。改成导出标准 .ics 再交给系统分享（日历应用、
/// 微信文件传输、邮件都收得下），一份纯 Dart 代码就能覆盖 Android / iOS /
/// 桌面 / Web，也无需申请任何权限。
///
/// 时间一律写成 `TZID=Asia/Shanghai` 的本地时间并附带 VTIMEZONE：
/// 课表时间是「学校所在时区」的时间，用固定时区表达，设备跨时区也不会错点。
class CalendarExportService {
  const CalendarExportService();

  static const String timeZoneId = 'Asia/Shanghai';
  static const String _productId = '-//NJUST-OpenLib//PearSchedule//CN';
  static const int maxWeek = 25;

  /// 把分享结果转成给用户看的一句话提示。
  static String describeResult(ShareResult result, String fileName) {
    switch (result.status) {
      case ShareResultStatus.success:
        return '已发送：$fileName';
      case ShareResultStatus.dismissed:
        return '已取消发送：$fileName（可再次点击重试）';
      case ShareResultStatus.unavailable:
        return '已生成 $fileName，当前平台没有可接收的分享目标';
    }
  }

  /// 生成便于区分的文件名，例如 `njust_schedule_20260930_143012.ics`。
  ///
  /// 文件名只用 ASCII：中文名在部分分享目标（邮件附件、旧版 Android）上
  /// 会被改写或丢失扩展名，导致系统认不出这是日历文件。
  static String fileNameFor({DateTime? now}) {
    final time = now ?? DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${time.year}${two(time.month)}${two(time.day)}'
        '_${two(time.hour)}${two(time.minute)}${two(time.second)}';
    return 'njust_schedule_$stamp.ics';
  }

  /// 按导出范围挑选课程：教务课程与自定义课程同在 [courses] 里，靠
  /// [CourseDataSource] 区分；考试是另一条数据源，单独由 [exams] 传入。
  List<CourseBlockData> selectCourses({
    required List<CourseBlockData> courses,
    required List<CourseBlockData> exams,
    required CalendarExportScope scope,
  }) {
    return <CourseBlockData>[
      for (final course in courses)
        if (course.source == CourseDataSource.custom
            ? scope.includeCustom
            : scope.includeRemote)
          course,
      if (scope.includeExams) ...exams,
    ];
  }

  /// 这些课程最终会生成多少个日程：每门课的每个有效周次一个。
  int eventCountOf(List<CourseBlockData> courses) {
    var total = 0;
    for (final course in courses) {
      total += _weeksOf(course).length;
    }
    return total;
  }

  /// 生成完整的 .ics 文本。
  ///
  /// [courses] 里每门课按 [activeWeeks] 展开成一组具体日期的 VEVENT
  /// （而不是用 RRULE 描述「每周重复」）：课表的周次经常不连续（单双周、
  /// 中途停课、考试周插课），展开写死日期最不容易被日历应用算错。
  String buildIcs({
    required List<CourseBlockData> courses,
    required DateTime semesterStart,
    required int remindBeforeMinutes,
    String calendarName = '梨课程课表',
    CalendarDescriptionStyle descriptionStyle =
        CalendarDescriptionStyle.newline,
    CourseWeekResolver? resolve,
    DateTime? now,
  }) {
    final resolver = resolve ?? _identityCourse;
    final stamp = (now ?? DateTime.now()).toUtc();
    final semesterStartDay = DateTime(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );

    final buffer = StringBuffer();
    void write(String line) => _writeFolded(buffer, line);

    write('BEGIN:VCALENDAR');
    write('VERSION:2.0');
    write('PRODID:$_productId');
    write('CALSCALE:GREGORIAN');
    write('METHOD:PUBLISH');
    write('X-WR-CALNAME:${_escape(calendarName, multiline: false)}');
    write('X-WR-TIMEZONE:$timeZoneId');
    write('BEGIN:VTIMEZONE');
    write('TZID:$timeZoneId');
    write('BEGIN:STANDARD');
    write('DTSTART:19700101T000000');
    write('TZOFFSETFROM:+0800');
    write('TZOFFSETTO:+0800');
    write('TZNAME:CST');
    write('END:STANDARD');
    write('END:VTIMEZONE');

    for (final course in courses) {
      for (final week in _weeksOf(course)) {
        _writeEvent(
          write: write,
          course: resolver(course, week),
          week: week,
          semesterStartDay: semesterStartDay,
          remindBeforeMinutes: remindBeforeMinutes,
          descriptionStyle: descriptionStyle,
          stamp: stamp,
        );
      }
    }

    write('END:VCALENDAR');
    return buffer.toString();
  }

  /// 把 .ics 写入缓存并尝试用系统日历应用打开。
  ///
  /// 返回 false 表示当前平台不支持、写入失败或没有可打开日历文件的应用；
  /// 此时调用方应回退到 [shareIcsFile]。
  Future<bool> tryOpenIcsFile(String content, {required String fileName}) =>
      file_open.tryOpenIcsFile(content, fileName);

  /// 构造只带文件的分享参数。
  ///
  /// 刻意不传 [ShareParams.text]：`text/calendar` 属于 `text/*`，文件管理
  /// 之类只认文本的目标会优先取 `EXTRA_TEXT`，把文件存成 .txt；只带
  /// `EXTRA_STREAM` 时它们才会按 MIME / 文件名保存真正的 .ics。
  ShareParams buildShareParams(
    String content, {
    required String fileName,
    Rect? sharePositionOrigin,
  }) {
    final file = XFile.fromData(
      utf8.encode(content),
      name: fileName,
      mimeType: 'text/calendar',
    );
    return ShareParams(
      files: [file],
      fileNameOverrides: [fileName],
      subject: '梨课程课表',
      sharePositionOrigin: sharePositionOrigin,
      downloadFallbackEnabled: true,
    );
  }

  /// 把 .ics 文本作为附件交给系统分享。
  ///
  /// [XFile.fromData] 由 share_plus 在分享前落盘为临时文件，因此无需自行
  /// 申请存储权限；Web 上不支持分享文件时会降级为下载。
  Future<ShareResult> shareIcsFile(
    String content, {
    required String fileName,
    Rect? sharePositionOrigin,
  }) {
    return SharePlus.instance.share(
      buildShareParams(
        content,
        fileName: fileName,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  static CourseBlockData _identityCourse(CourseBlockData course, int week) =>
      course;

  /// 该课程实际会落地的周次：去重、排序，并剔除非法值。
  ///
  /// 教务解析不出来周次时会给 `[1]`；本地编辑也可能写出越界周次，
  /// 这里统一收敛到 1..[maxWeek]，避免算出学期开始前（负偏移）的日期。
  List<int> _weeksOf(CourseBlockData course) {
    final weeks =
        course.activeWeeks
            .where((week) => week >= 1 && week <= maxWeek)
            .toSet()
            .toList()
          ..sort();
    return weeks;
  }

  void _writeEvent({
    required void Function(String) write,
    required CourseBlockData course,
    required int week,
    required DateTime semesterStartDay,
    required int remindBeforeMinutes,
    required CalendarDescriptionStyle descriptionStyle,
    required DateTime stamp,
  }) {
    final dayIndex = course.dayIndex.clamp(0, scheduleDays.length - 1).toInt();
    final date = semesterStartDay.add(
      Duration(days: (week - 1) * 7 + dayIndex),
    );

    // 带真实钟点的条目（考试）直接用教务给的时刻。按节次反算会得到「第 6 节
    // 14:00」，比教务说的 13:30 晚半小时，导出到日历就成了一个错的日程——
    // 提醒也会晚半小时响。
    int? startMinutes;
    int? endMinutes;
    String scheduleLabel;
    if (course.hasClockAnchor) {
      final clockStart = course.clockStartMinute!;
      final clockEnd = course.clockEndMinute!;
      startMinutes = clockStart;
      endMinutes = clockEnd;
      scheduleLabel = formatClockRange(clockStart, clockEnd);
    } else {
      final startSection = course.startSection
          .clamp(0, scheduleTimes.length - 1)
          .toInt();
      final lastSection = (course.startSection + course.sectionCount - 1)
          .clamp(0, scheduleEndTimes.length - 1)
          .toInt();
      startMinutes = _timeToMinutes(scheduleTimes[startSection]);
      endMinutes = _timeToMinutes(scheduleEndTimes[lastSection]);
      final sectionStart = startSection + 1;
      final sectionEnd = startSection + course.sectionCount;
      final lastSectionLabel = sectionEnd > sectionStart
          ? sectionEnd
          : sectionStart;
      scheduleLabel = '第 $sectionStart-$lastSectionLabel 节';
    }
    // 第 14 小节是「网课」，没有起止钟点：退化成全天日程，
    // 至少能在日历上看到当天有课，也好过写成一个不存在的 00:00。
    final allDay = startMinutes == null || endMinutes == null;

    final note = course.noteForWeek(week).trim();
    final details = <String>[
      '第 $week 周 ${scheduleDays[dayIndex]}',
      scheduleLabel,
      if (course.teacher.isNotEmpty) '教师：${course.teacher}',
      if (course.location.isNotEmpty) '地点：${course.location}',
      if (note.isNotEmpty) '备注：$note',
    ];

    write('BEGIN:VEVENT');
    write('UID:${_uidOf(course, week)}');
    write('DTSTAMP:${_formatUtc(stamp)}');
    if (allDay) {
      write('DTSTART;VALUE=DATE:${_formatDate(date)}');
      write(
        'DTEND;VALUE=DATE:${_formatDate(date.add(const Duration(days: 1)))}',
      );
    } else {
      write('DTSTART;TZID=$timeZoneId:${_formatLocal(date, startMinutes)}');
      write('DTEND;TZID=$timeZoneId:${_formatLocal(date, endMinutes)}');
    }
    final multiline = descriptionStyle == CalendarDescriptionStyle.newline;
    final separator = multiline ? '\n' : '  ';
    write('SUMMARY:${_escape(_summaryOf(course), multiline: multiline)}');
    if (course.location.isNotEmpty) {
      write('LOCATION:${_escape(course.location, multiline: multiline)}');
    }
    write(
      'DESCRIPTION:${_escape(details.join(separator), multiline: multiline)}',
    );
    write('TRANSP:OPAQUE');
    if (remindBeforeMinutes > 0 && !allDay) {
      write('BEGIN:VALARM');
      write('ACTION:DISPLAY');
      write(
        'DESCRIPTION:${_escape('${_summaryOf(course)} 即将开始', multiline: multiline)}',
      );
      write('TRIGGER:-PT${remindBeforeMinutes}M');
      write('END:VALARM');
    }
    write('END:VEVENT');
  }

  String _summaryOf(CourseBlockData course) {
    final title = course.title.trim();
    return title.isEmpty ? '课程' : title;
  }

  /// 稳定的 UID：同一门课同一周永远得到同一个值。
  ///
  /// 用户可能重复导入同一份课表，UID 稳定时日历应用会覆盖旧日程，
  /// 否则每次导入都会叠出一份重复课表。
  String _uidOf(CourseBlockData course, int week) {
    final raw = course.id.trim().isNotEmpty ? course.id.trim() : course.title;
    final sanitized = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
    final body = sanitized.isEmpty || sanitized == '-' ? 'course' : sanitized;
    return '$body-w$week@njust-schedule';
  }

  /// 文本转义：`\` `;` `,` 与换行在 ICS 里都有语义。
  ///
  /// [multiline] 为真时把换行写成 `\n`（RFC 5545，大多数日历应用会还原成
  /// 换行）；为假时直接压成空格——不还原 `\n` 的日历应用会把字面量 `\n`
  /// 显示给用户，那种情况由调用方选择单行模式。
  String _escape(String value, {required bool multiline}) {
    return value
        .replaceAll(RegExp(r'\r\n?|\n'), multiline ? '\n' : ' ')
        .replaceAll('\\', '\\\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll('\n', r'\n');
  }

  /// 按 RFC 5545 折行：单行不超过 75 字节，续行以一个空格开头。
  ///
  /// 按 UTF-8 字节而不是字符数计算，且只在字符边界断开，否则中文会被
  /// 截成半个字，日历应用读到的是乱码。
  void _writeFolded(StringBuffer buffer, String content) {
    const firstLimit = 75;
    const restLimit = 74;
    final bytes = utf8.encode(content);
    if (bytes.length <= firstLimit) {
      buffer.write(content);
      buffer.write('\r\n');
      return;
    }

    var offset = 0;
    var isFirst = true;
    while (offset < bytes.length) {
      final limit = isFirst ? firstLimit : restLimit;
      var used = 0;
      var end = offset;
      while (end < bytes.length) {
        final length = _utf8SequenceLength(bytes[end]);
        if (used + length > limit) break;
        used += length;
        end += length;
      }
      // 单个字符就超过限制（理论上只对畸形输入成立）：强行推进避免死循环。
      if (end == offset) end = offset + 1;

      buffer.write(isFirst ? '' : ' ');
      buffer.write(
        utf8.decode(bytes.sublist(offset, end), allowMalformed: true),
      );
      buffer.write('\r\n');
      offset = end;
      isFirst = false;
    }
  }

  int _utf8SequenceLength(int byte) {
    if (byte < 0x80) return 1;
    if (byte >= 0xC2 && byte <= 0xDF) return 2;
    if (byte >= 0xE0 && byte <= 0xEF) return 3;
    if (byte >= 0xF0 && byte <= 0xF4) return 4;
    return 1;
  }

  String _formatLocal(DateTime date, int minutesOfDay) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}${two(date.month)}${two(date.day)}'
        'T${two(minutesOfDay ~/ 60)}${two(minutesOfDay % 60)}00';
  }

  String _formatDate(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}${two(date.month)}${two(date.day)}';
  }

  String _formatUtc(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}${two(date.month)}${two(date.day)}'
        'T${two(date.hour)}${two(date.minute)}${two(date.second)}Z';
  }

  int? _timeToMinutes(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) return null;
    final total = hour * 60 + minute;
    return total >= 0 && total < 24 * 60 ? total : null;
  }
}
