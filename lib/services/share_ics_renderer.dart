import 'dart:convert';

import '../models/share_payload.dart';

/// 客户端本地渲染分享用 `.ics` 的结果。
class ShareIcsRenderResult {
  const ShareIcsRenderResult({
    required this.content,
    required this.eventCount,
    required this.warnings,
  });

  final String content;
  final int eventCount;
  final List<String> warnings;
}

/// 把分享载荷渲染成 .ics。
///
/// 规则与 `server/internal/ics/ics.go` 保持一致：每个「课程 × 周次」一条
/// VEVENT，时间统一转 UTC，文本按 RFC 5545 转义并按 75 字节折行。
/// 这里只用于客户端直传；服务端原有渲染接口继续作为回退。
ShareIcsRenderResult renderShareIcs(
  ShareSchedulePayload payload, {
  required String code,
  String uidDomain = 'pear-schedule',
  DateTime? now,
}) {
  final semester = _parseDate(payload.semesterStart);
  if (semester == null) {
    throw const FormatException('课表缺少有效的开学日期');
  }
  final times = <int, _ClockSpan>{};
  for (final item in payload.sectionTimes) {
    final start = _parseClock(item.start);
    final end = _parseClock(item.end);
    if (start != null && end != null) {
      times[item.section] = _ClockSpan(start, end);
    }
  }
  if (times.isEmpty) {
    throw const FormatException('课表缺少节次时间');
  }

  final buffer = StringBuffer();
  void write(String line) => _writeFoldedLine(buffer, line);
  write('BEGIN:VCALENDAR');
  write('VERSION:2.0');
  write('PRODID:-//Pear Schedule//Share//CN');
  write('CALSCALE:GREGORIAN');
  write('METHOD:PUBLISH');
  write(
    'X-WR-CALNAME:${_escapeText(payload.title.trim().isEmpty ? '课程表' : payload.title)}',
  );
  write('X-WR-TIMEZONE:Asia/Shanghai');

  final stamp = (now ?? DateTime.now()).toUtc();
  final warnings = <String>[];
  var index = 0;
  for (final course in payload.courses) {
    final startSpan = times[course.startSection];
    final endSection = course.startSection + course.sectionCount - 1;
    final endSpan = times[endSection];
    if (startSpan == null || endSpan == null) {
      warnings.add('「${course.title}」缺少节次时间，已跳过');
      continue;
    }
    if (course.dayIndex < 0 || course.dayIndex > 6) {
      warnings.add('「${course.title}」星期超出范围，已跳过');
      continue;
    }
    final weeks = course.weeks.where((w) => w >= 1 && w <= 60).toSet().toList()
      ..sort();
    if (weeks.isEmpty) {
      warnings.add('「${course.title}」没有周次，已跳过');
      continue;
    }
    for (final week in weeks) {
      final date = DateTime.utc(semester.year, semester.month, semester.day)
          .add(Duration(days: (week - 1) * 7 + course.dayIndex));
      final startAt = DateTime.utc(
        date.year,
        date.month,
        date.day,
        startSpan.startHour,
        startSpan.startMinute,
      ).subtract(const Duration(hours: 8));
      final endAt = DateTime.utc(
        date.year,
        date.month,
        date.day,
        endSpan.endHour,
        endSpan.endMinute,
      ).subtract(const Duration(hours: 8));
      if (!endAt.isAfter(startAt)) continue;
      index += 1;
      write('BEGIN:VEVENT');
      write('UID:${_escapeText('$code-$index@$uidDomain')}');
      write('DTSTAMP:${_formatUtc(stamp)}');
      write('DTSTART:${_formatUtc(startAt)}');
      write('DTEND:${_formatUtc(endAt)}');
      write('SUMMARY:${_escapeText(course.title)}');
      if (course.location.isNotEmpty) {
        write('LOCATION:${_escapeText(course.location)}');
      }
      final description = _descriptionOf(course, week);
      if (description.isNotEmpty) {
        write('DESCRIPTION:${_escapeText(description)}');
      }
      write('STATUS:CONFIRMED');
      write('TRANSP:OPAQUE');
      write('END:VEVENT');
    }
  }
  write('END:VCALENDAR');
  return ShareIcsRenderResult(
    content: buffer.toString(),
    eventCount: index,
    warnings: warnings,
  );
}

class _ClockSpan {
  const _ClockSpan(this.start, this.end);

  final ({int hour, int minute}) start;
  final ({int hour, int minute}) end;

  int get startHour => start.hour;
  int get startMinute => start.minute;
  int get endHour => end.hour;
  int get endMinute => end.minute;
}

DateTime? _parseDate(String text) {
  final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text.trim());
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  return date;
}

({int hour, int minute})? _parseClock(String text) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text.trim());
  if (match == null) return null;
  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  if (hour == null || minute == null || hour > 23 || minute > 59) return null;
  return (hour: hour, minute: minute);
}

String _descriptionOf(ShareCourse course, int week) {
  final lines = <String>[];
  if (course.teacher.isNotEmpty) lines.add('教师：${course.teacher}');
  lines.add('第 $week 周');
  if (course.courseCode.isNotEmpty) lines.add('课程号：${course.courseCode}');
  var note = course.weekNotes['$week'] ?? '';
  if (note.isEmpty) note = course.note;
  if (note.isNotEmpty) lines.add('备注：$note');
  return lines.join('\n');
}

String _escapeText(String text) {
  return text
      .replaceAll('\\', '\\\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\r\n', r'\n')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\n');
}

String _formatUtc(DateTime value) {
  final utc = value.toUtc();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}${two(utc.month)}${two(utc.day)}'
      'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
}

void _writeFoldedLine(StringBuffer buffer, String line) {
  const budget = 73;
  var current = 0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    final limit = current > 0 ? budget - 1 : budget;
    if (current > 0 && current + size > limit) {
      buffer.write('\r\n ');
      current = 1;
    }
    buffer.write(char);
    current += size;
  }
  buffer.write('\r\n');
}
