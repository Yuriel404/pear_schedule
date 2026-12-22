import 'package:flutter/material.dart';

enum CourseDataSource { remote, custom, exam }

class CourseBlockData {
  const CourseBlockData({
    this.id = '',
    this.source = CourseDataSource.remote,
    required this.title,
    this.baseName = '',
    this.note = '',
    this.weekNotes = const {},
    required this.location,
    required this.teacher,
    this.courseCode = '',
    this.credit = '',
    this.className = '',
    this.groupName = '',
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.color,
    required this.activeWeeks,
    this.weeksUnconfirmed = false,
    this.sectionRangeUnconfirmed = false,
    this.examTimeText = '',
    this.clockStartMinute,
    this.clockEndMinute,
  });

  final String id;
  final CourseDataSource source;
  final String title;

  /// 不带分班 / 分组后缀的课程名主体，来自教务课表原始课名。
  ///
  /// [title] 可能拼成 `高等数学（Ⅰ）-B`，甚至分组名本身包住课名时只剩
  /// `高等数学A`；只靠 [groupName] 反推会丢失主体。成绩表只给基础课名，
  /// 所以这里在解析时原样留一份，供本学期占位成绩与模拟成绩身份对齐。
  final String baseName;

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

  /// 教务的**分班 / 分组名**（如 `B`、`橄榄球`、`游泳1`），没有则为空串。
  ///
  /// 只出现在课表页网格「放大」后的完整格子里，打印导出与明细列表都没有。
  /// 它被拼进 [title] 一起展示，但也要单独留一份：备注与课程覆盖的稳定键
  /// 需要「去掉分班后缀的课名主体」，否则分班一加上，老备注就全对不上了。
  final String groupName;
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

  /// 节次范围无法从教务数据确认。
  ///
  /// 打印导出（`xskb_print.do`）的模板只按五大节画格子，格子里不写真实小节；
  /// 精确范围要从课程明细列表（`星期一(2-3节)`）对齐过来。明细列表缺失或
  /// 对不上时只能退回「大节起点」（第一大节 = 第 1-3 节），此时课的起止
  /// 时间可能整体偏早。界面据此标明「节次待确认」，不要让它静默错下去。
  final bool sectionRangeUnconfirmed;

  /// 考试的**教务原文**时间，形如 `2026-11-18 13:30~15:30`；非考试条目为空串。
  ///
  /// 这个时段不对应任何上课节次，所以课表里的位置不能按节次摆（13:30 折到
  /// 第 6 节就变成 14:00 起，既盖住 14:00 真正在上的课，位置也是假的）。
  /// 真实起止时刻存在 [clockStartMinute] / [clockEndMinute] 里，课表按它们
  /// 精确定位；[startSection] 只在拿不到时间轴时兜底。
  final String examTimeText;

  /// 真实起止时刻（距零点分钟数），例：13:30 → 810。
  ///
  /// 非空时课表**不再按节次**摆放这一块，而是按钟点浮在对应的纵向位置。
  /// 目前只有考试条目会带，普通课程恒为 null（它们的节次就是权威时间）。
  final int? clockStartMinute;
  final int? clockEndMinute;

  /// 是否带真实钟点锚定（两个时刻都有且结束晚于开始）。
  bool get hasClockAnchor {
    final start = clockStartMinute;
    final end = clockEndMinute;
    return start != null && end != null && end > start;
  }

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
    // 两边都有真实钟点时按时间求交：考试块的位置已经不由节次决定，拿节次
    // 比较会得出错误的结论（考试 13:30-15:30 与第 6 节 14:00-14:45 其实重叠，
    // 但它与第 5 节 11:30-12:15 并不重叠，而节次区间却可能说它们挨着）。
    if (hasClockAnchor && other.hasClockAnchor) {
      return clockStartMinute! < other.clockEndMinute! &&
          other.clockStartMinute! < clockEndMinute!;
    }
    return startSection < other.endSection && other.startSection < endSection;
  }

  CourseBlockData copyWith({
    String? id,
    CourseDataSource? source,
    String? title,
    String? baseName,
    String? note,
    Map<int, String>? weekNotes,
    String? location,
    String? teacher,
    String? courseCode,
    String? credit,
    String? className,
    String? groupName,
    int? dayIndex,
    int? startSection,
    int? sectionCount,
    Color? color,
    List<int>? activeWeeks,
    bool? weeksUnconfirmed,
    bool? sectionRangeUnconfirmed,
    String? examTimeText,
    int? clockStartMinute,
    int? clockEndMinute,
    bool clearClockAnchor = false,
  }) {
    return CourseBlockData(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      baseName: baseName ?? this.baseName,
      note: note ?? this.note,
      weekNotes: weekNotes ?? this.weekNotes,
      location: location ?? this.location,
      teacher: teacher ?? this.teacher,
      courseCode: courseCode ?? this.courseCode,
      credit: credit ?? this.credit,
      className: className ?? this.className,
      groupName: groupName ?? this.groupName,
      dayIndex: dayIndex ?? this.dayIndex,
      startSection: startSection ?? this.startSection,
      sectionCount: sectionCount ?? this.sectionCount,
      color: color ?? this.color,
      activeWeeks: activeWeeks ?? this.activeWeeks,
      // 这两个标记以前在 copyWith 里被吞掉：改个备注就把「待确认」洗成确定，
      // 界面提示跟着消失。必须原样带上。
      weeksUnconfirmed: weeksUnconfirmed ?? this.weeksUnconfirmed,
      sectionRangeUnconfirmed:
          sectionRangeUnconfirmed ?? this.sectionRangeUnconfirmed,
      examTimeText: examTimeText ?? this.examTimeText,
      clockStartMinute: clearClockAnchor
          ? null
          : clockStartMinute ?? this.clockStartMinute,
      clockEndMinute: clearClockAnchor
          ? null
          : clockEndMinute ?? this.clockEndMinute,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'source': source.name,
      'title': title,
      if (baseName.isNotEmpty) 'baseName': baseName,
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
      if (groupName.isNotEmpty) 'groupName': groupName,
      'dayIndex': dayIndex,
      'startSection': startSection,
      'sectionCount': sectionCount,
      'color': color.toARGB32(),
      'activeWeeks': activeWeeks,
      if (weeksUnconfirmed) 'weeksUnconfirmed': true,
      if (sectionRangeUnconfirmed) 'sectionRangeUnconfirmed': true,
      if (examTimeText.isNotEmpty) 'examTimeText': examTimeText,
      if (clockStartMinute != null) 'clockStartMinute': clockStartMinute,
      if (clockEndMinute != null) 'clockEndMinute': clockEndMinute,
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
      baseName: json['baseName']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      weekNotes: _decodeWeekNotes(json['weekNotes']),
      location: json['location']?.toString() ?? '',
      teacher: json['teacher']?.toString() ?? '',
      courseCode: json['courseCode']?.toString() ?? '',
      credit: json['credit']?.toString() ?? '',
      className: json['className']?.toString() ?? '',
      groupName: json['groupName']?.toString() ?? '',
      dayIndex: (json['dayIndex'] as num?)?.toInt() ?? 0,
      startSection: (json['startSection'] as num?)?.toInt() ?? 0,
      sectionCount: (json['sectionCount'] as num?)?.toInt() ?? 1,
      color: Color((json['color'] as num?)?.toInt() ?? 0xFF9A8AE6),
      activeWeeks: (json['activeWeeks'] as List<dynamic>? ?? const [])
          .map((value) => (value as num).toInt())
          .toList(),
      weeksUnconfirmed: json['weeksUnconfirmed'] == true,
      sectionRangeUnconfirmed: json['sectionRangeUnconfirmed'] == true,
      examTimeText: json['examTimeText']?.toString() ?? '',
      clockStartMinute: (json['clockStartMinute'] as num?)?.toInt(),
      clockEndMinute: (json['clockEndMinute'] as num?)?.toInt(),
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
