import 'package:flutter/material.dart';

enum CourseDataSource { remote, custom, exam }

class CourseBlockData {
  const CourseBlockData({
    this.id = '',
    this.source = CourseDataSource.remote,
    required this.title,
    this.note = '',
    this.weekNotes = const {},
    required this.location,
    required this.teacher,
    this.courseCode = '',
    this.credit = '',
    this.className = '',
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.color,
    required this.activeWeeks,
    this.weeksUnconfirmed = false,
  });

  final String id;
  final CourseDataSource source;
  final String title;

  /// 全部周次共用的备注（老数据保留在此；自定义课程编辑的也是它）。
  final String note;

  /// 按周次独立的备注：key 为周次，value 为该周的备注。
  /// 有对应周次时用这里的备注，没有时退回 [note]。
  final Map<int, String> weekNotes;
  final String location;
  final String teacher;

  /// 教务课程号，例如 21420102；自定义课程/考试为空。
  final String courseCode;

  /// 学分，例如 0.5；自定义课程/考试为空。
  final String credit;

  /// 上课班级；合班课时是「、」连接的多个班。
  ///
  /// 只有蹭课查询（按教师 / 按课程名）拿得到——学生本人课表里没有这一项，
  /// 因此默认是空串，界面按"没有"处理。
  final String className;
  final int dayIndex;
  final int startSection;
  final int sectionCount;
  final Color color;
  final List<int> activeWeeks;

  /// 周次无法从教务数据确认。
  ///
  /// 课表网格有时会漏掉某个时段（教务自己的两份数据不一致），我们改用明细
  /// 列表补上，但那份数据没有周次。此时按「每周都有」显示，并在界面上标明
  /// 「周次待确认」，让用户知道该以教务为准。
  final bool weeksUnconfirmed;

  int get endSection => startSection + sectionCount;

  /// 指定周次下应显示的备注；[week] 为 null（如整学期视图）时用共用备注。
  ///
  /// 该周次没有单独填写时退回 [note]，因此老数据表现不变。
  String noteForWeek(int? week) {
    if (week == null) return note;
    return weekNotes[week] ?? note;
  }

  bool hasNoteForWeek(int? week) => noteForWeek(week).trim().isNotEmpty;

  /// 已单独设置、且内容与 [note] 相同的周次。
  ///
  /// 用于回显备注的适用范围：把「哪些周用了这条备注」还原成周次表达式。
  Set<int> weeksWithNote(String note) {
    if (note.isEmpty) return const {};
    return {
      for (final entry in weekNotes.entries)
        if (entry.value == note) entry.key,
    };
  }

  /// 周次备注的指纹，用于比较两门课的备注是否一致。
  String get weekNotesSignature {
    final keys = weekNotes.keys.toList()..sort();
    return keys.map((key) => '$key=${weekNotes[key]}').join('|');
  }

  String get sourceLabel {
    switch (source) {
      case CourseDataSource.custom:
        return '自定义课程';
      case CourseDataSource.exam:
        return '考试';
      case CourseDataSource.remote:
        return '';
    }
  }

  bool overlapsWith(CourseBlockData other) {
    if (dayIndex != other.dayIndex) {
      return false;
    }
    return startSection < other.endSection && other.startSection < endSection;
  }

  CourseBlockData copyWith({
    String? id,
    CourseDataSource? source,
    String? title,
    String? note,
    Map<int, String>? weekNotes,
    String? location,
    String? teacher,
    String? courseCode,
    String? credit,
    String? className,
    int? dayIndex,
    int? startSection,
    int? sectionCount,
    Color? color,
    List<int>? activeWeeks,
  }) {
    return CourseBlockData(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      note: note ?? this.note,
      weekNotes: weekNotes ?? this.weekNotes,
      location: location ?? this.location,
      teacher: teacher ?? this.teacher,
      courseCode: courseCode ?? this.courseCode,
      credit: credit ?? this.credit,
      className: className ?? this.className,
      dayIndex: dayIndex ?? this.dayIndex,
      startSection: startSection ?? this.startSection,
      sectionCount: sectionCount ?? this.sectionCount,
      color: color ?? this.color,
      activeWeeks: activeWeeks ?? this.activeWeeks,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'source': source.name,
      'title': title,
      'note': note,
      if (weekNotes.isNotEmpty)
        'weekNotes': {
          for (final entry in weekNotes.entries)
            entry.key.toString(): entry.value,
        },
      'location': location,
      'teacher': teacher,
      'courseCode': courseCode,
      'credit': credit,
      'className': className,
      'dayIndex': dayIndex,
      'startSection': startSection,
      'sectionCount': sectionCount,
      'color': color.toARGB32(),
      'activeWeeks': activeWeeks,
      if (weeksUnconfirmed) 'weeksUnconfirmed': true,
    };
  }

  factory CourseBlockData.fromJson(Map<String, dynamic> json) {
    return CourseBlockData(
      id: json['id']?.toString() ?? '',
      source: CourseDataSource.values.firstWhere(
        (value) => value.name == json['source']?.toString(),
        orElse: () => CourseDataSource.remote,
      ),
      title: json['title']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      weekNotes: _decodeWeekNotes(json['weekNotes']),
      location: json['location']?.toString() ?? '',
      teacher: json['teacher']?.toString() ?? '',
      courseCode: json['courseCode']?.toString() ?? '',
      credit: json['credit']?.toString() ?? '',
      className: json['className']?.toString() ?? '',
      dayIndex: (json['dayIndex'] as num?)?.toInt() ?? 0,
      startSection: (json['startSection'] as num?)?.toInt() ?? 0,
      sectionCount: (json['sectionCount'] as num?)?.toInt() ?? 1,
      color: Color((json['color'] as num?)?.toInt() ?? 0xFF9A8AE6),
      activeWeeks: (json['activeWeeks'] as List<dynamic>? ?? const [])
          .map((value) => (value as num).toInt())
          .toList(),
      weeksUnconfirmed: json['weeksUnconfirmed'] == true,
    );
  }

  /// JSON 的 key 只能是字符串，读回时还原成 int 周次。
  static Map<int, String> _decodeWeekNotes(Object? raw) {
    if (raw is! Map) return const {};
    final result = <int, String>{};
    for (final entry in raw.entries) {
      final week = int.tryParse(entry.key.toString());
      final value = entry.value?.toString() ?? '';
      if (week == null) continue;
      result[week] = value;
    }
    return result;
  }
}
