import 'dart:typed_data';

import 'package:excel2003/excel2003.dart';

import '../models/schedule_xls_models.dart';

/// 解析「课表打印导出」（`xskb_print.do` 返回的 BIFF8 .xls）。
///
/// 该接口是教务系统唯一同时给出「课程 + 时间 + 周次 + 教室」且包含单周调课
/// 的数据源；页面网格（`#kbtable`）会漏掉调课格子，明细列表（`#dataList`）
/// 没有周次。因此同步课表时以这里为主数据源，网格解析只做兜底。
///
/// 导出为固定布局（行列下标均为 excel2003 的 0-based 索引，实测确认）：
///
/// | 位置            | 内容                                             |
/// |-----------------|--------------------------------------------------|
/// | (0,0)           | 标题「南京理工大学 xxx 学生个人课表」             |
/// | (1,0)           | 学年学期 / 班级 / 学院 / 打印日期                  |
/// | (2,1..7)        | 表头：星期一..星期日                              |
/// | (3..7, 0)       | 第一..第五大节                                    |
/// | (3..7, 1..7)    | 各天各节的课程；一格可能含多段课（空行分隔）       |
/// | (8,1)           | 备注（与实践课内容重复，忽略）                     |
/// | (9.., 1..7)     | 集中实践课：名称/全周/周次(学时)/教师/[学号]/…     |
///
/// 课程格内的段落按 `\n` 分行：`课程名` / `教师(职称)` / `周次[周]` / `教室`，
/// 教师或教室段可能缺省；段落之间以空行分隔。
///
/// 周次标注的语义（实测）：
/// - `11[单周]` 是「仅第 11 周」，不是「所有单周都上」；
/// - `5-6,8-12[周]` 展开为 {5,6,8,9,10,11,12}；
/// - 正确算法是**先展开数字区间、再按单/双过滤**，不能把「单周」硬当成
///   「奇数周区间」。
///
/// 任何结构不符合预期（魔数不对、表头缺失、单元格读不出来）都抛
/// [FormatException]，由调用方回退到旧的网格解析。
XlsScheduleData parseScheduleXls(Uint8List bytes) {
  if (!_isOle2CompoundFile(bytes)) {
    throw FormatException('响应不是 xls 二进制（可能是 HTML 错误页或登录页）');
  }

  final XlsSheet sheet;
  try {
    final reader = XlsReader.fromBytes(bytes);
    reader.open();
    sheet = reader.sheet(0);
  } on FormatException {
    rethrow;
  } catch (error) {
    throw FormatException('xls 解析失败：$error');
  }

  _verifyWeekdayHeader(sheet);

  final lessons = <XlsScheduleLesson>[];
  for (var row = _firstSectionRow; row <= _lastSectionRow; row++) {
    final section = row - _firstSectionRow;
    for (var col = 1; col <= _daysPerWeek; col++) {
      final text = _cellText(sheet, row, col);
      if (text.isEmpty) continue;
      for (final paragraph in _splitParagraphs(text)) {
        final lesson = _parseLessonParagraph(paragraph);
        if (lesson == null) continue;
        lessons.add(
          XlsScheduleLesson(
            courseName: lesson.$1,
            teacher: lesson.$2,
            weekRaw: lesson.$3,
            classroom: lesson.$4,
            weeks: expandWeekExpression(lesson.$3),
            dayIndex: col - 1,
            bigSectionIndex: section,
          ),
        );
      }
    }
  }

  final practices = <XlsPracticeCourse>[];
  final semesterLine = _cellText(sheet, 1, 0);
  for (var row = _firstPracticeRow; row < sheet.lastRow; row++) {
    final name = _cellText(sheet, row, 1);
    // (8,1) 是「备注：…」行，内容与实践课行重复，跳过。
    if (name.isEmpty || name.startsWith('备注')) continue;
    final weekAndHours = _cellText(sheet, row, 3);
    final teacher = _cellText(sheet, row, 4);
    final studentId = _cellText(sheet, row, 6);
    practices.add(
      XlsPracticeCourse(
        name: name,
        weeks: expandWeekExpression(weekAndHours),
        hours: _parseHours(weekAndHours),
        teacher: _cleanTeacher(teacher),
        studentId: studentId,
      ),
    );
  }

  return XlsScheduleData(
    lessons: lessons,
    practices: practices,
    rawSemesterLine: semesterLine,
  );
}

/// 展开周次表达式，如 `5-6,8-12[周]` → {5,6,8,9,10,11,12}、`11[单周]` → {11}。
///
/// 算法：先把数字与连字符区间全部展开成周次集合，再按末尾的单/双标注过滤。
/// `11[单周]` 因此是「仅第 11 周」（展开后只有一个奇数），`1-15[单周]` 则是
/// 全部奇数周。解析不出任何周次时返回空列表，由调用方决定兜底策略。
List<int> expandWeekExpression(String raw) {
  final text = raw
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll('，', ',')
      .replaceAll('、', ',');
  // 标注可能在括号里（`[单周]`）也可能裸写（`1-15单周`），统一看字符。
  final isOdd = text.contains('单');
  final isEven = text.contains('双');
  final values = <int>{};
  for (final match in RegExp(r'(\d+)(?:\s*-\s*(\d+))?').allMatches(text)) {
    final start = int.parse(match.group(1)!);
    final end = int.tryParse(match.group(2) ?? '') ?? start;
    for (var week = start; week <= end; week++) {
      if (week < 1 || week > 25) continue;
      if (isOdd && week.isEven) continue;
      if (isEven && week.isOdd) continue;
      values.add(week);
    }
  }
  final result = values.toList()..sort();
  return result;
}

/// 网格区起始行（第一大节）。
const int _firstSectionRow = 3;

/// 网格区结束行（第五大节）。
const int _lastSectionRow = 7;

/// 一周 7 天（数据列 1..7）。
const int _daysPerWeek = 7;

/// 集中实践课起始行（(8,1) 是备注行，实践课从 (9,1) 开始）。
const int _firstPracticeRow = 9;

/// OLE2 复合文档（BIFF8 .xls 的容器）文件头。
const List<int> _ole2Magic = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];

bool _isOle2CompoundFile(Uint8List bytes) {
  if (bytes.length < _ole2Magic.length) return false;
  for (var i = 0; i < _ole2Magic.length; i++) {
    if (bytes[i] != _ole2Magic[i]) return false;
  }
  return true;
}

/// 校验表头行的星期顺序，防止教务改版后错位解析。
void _verifyWeekdayHeader(XlsSheet sheet) {
  const weekdays = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
  for (var col = 1; col <= _daysPerWeek; col++) {
    final text = _cellText(sheet, 2, col);
    if (text != weekdays[col - 1]) {
      throw FormatException('xls 表头第 $col 列应为「${weekdays[col - 1]}」，实际「$text」');
    }
  }
}

String _cellText(XlsSheet sheet, int row, int col) {
  final value = sheet.cell(row, col);
  if (value == null) return '';
  return value.toString().trim();
}

/// 按空行把单元格拆成多段（一格多门课/多次排课时教务用空行分隔）。
List<List<String>> _splitParagraphs(String text) {
  final paragraphs = <List<String>>[];
  final lines = text.split('\n').map((line) => line.trim()).toList();
  var current = <String>[];
  for (final line in lines) {
    if (line.isEmpty) {
      if (current.isNotEmpty) {
        paragraphs.add(current);
        current = <String>[];
      }
      continue;
    }
    current.add(line);
  }
  if (current.isNotEmpty) paragraphs.add(current);
  return paragraphs;
}

/// 解析单个课程段落，返回 `(课程名, 教师, 周次原文, 教室)`。
///
/// 段落必须能定位到一行「周次」（如 `5-6,8-12[周]`），定位不到说明这段不是
/// 正常排课（或格式变化），返回 null 丢弃，宁可少一块也不要造出假课块。
(String, String, String, String)? _parseLessonParagraph(List<String> lines) {
  if (lines.isEmpty) return null;
  final name = lines.first;
  if (name.isEmpty) return null;

  var weekIndex = -1;
  for (var i = 1; i < lines.length; i++) {
    if (_looksLikeWeekLine(lines[i])) {
      weekIndex = i;
      break;
    }
  }
  if (weekIndex < 0) return null;

  final teacher = lines
      .sublist(1, weekIndex)
      .map(_cleanTeacher)
      .where((line) => line.isNotEmpty)
      .join('、');
  final classroom = lines
      .sublist(weekIndex + 1)
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .join('、');
  return (name, teacher, lines[weekIndex], classroom);
}

/// 判断一行是否是周次（如 `11[单周]`、`5-6,8-12[周]`、`3-4周`）。
///
/// 去掉括号标注与「单/双/周」字样后，剩余部分必须只由数字、连字符、逗号和
/// 空白组成，且至少含一个数字——课程名、教师、教室都过不了这道检验。
bool _looksLikeWeekLine(String line) {
  final stripped = line
      .replaceAll(RegExp(r'\[[^\]]*\]'), '')
      .replaceAll('单', '')
      .replaceAll('双', '')
      .replaceAll('周', '');
  if (!RegExp(r'\d').hasMatch(stripped)) return false;
  return RegExp(r'^[\d\-,\s]+$').hasMatch(stripped);
}

/// 去掉教师名后空的职称括号（`赵梓含()` → `赵梓含`），其余原样保留。
String _cleanTeacher(String raw) {
  final trimmed = raw.trim();
  return trimmed
      .replaceAll(RegExp(r'[（(]\s*[)）]$'), '')
      .trim();
}

/// 从「3-4周(50学时)」这类单元格提取学时数。
int? _parseHours(String raw) {
  final match = RegExp(r'(\d+)\s*学时').firstMatch(raw);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}
