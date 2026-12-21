import 'package:flutter/material.dart';

import 'course_block_data.dart';

/// 一次分享的课表内容。
///
/// 字段名与后端 `server/internal/schedule/model.go` 一一对应，双方改动必须同步。
/// 该结构既用于「生成本站分享码」，也用于承接 WakeUp 口令解析的结果。
///
/// 注意节次基准：本地 [CourseBlockData.startSection] 是 0 起的索引，而本载荷
/// 的 [ShareCourse.startSection] 与后端协议一致、从 1 起。两者只在
/// [ShareSchedulePayload.fromCourses] / [toCourseBlocks] 边界处转换。
class ShareSchedulePayload {
  const ShareSchedulePayload({
    this.version = 1,
    this.app = 'pear_schedule',
    this.owner = '',
    this.title = '',
    this.school = '',
    this.semesterStart = '',
    this.maxWeek = 0,
    this.source = 'pear',
    this.sectionTimes = const [],
    this.courses = const [],
    this.warnings = const [],
  });

  final int version;
  final String app;
  final String owner;
  final String title;
  final String school;
  final String semesterStart;
  final int maxWeek;
  final String source;
  final List<ShareSectionTime> sectionTimes;
  final List<ShareCourse> courses;
  final List<String> warnings;

  /// 由本地课表构造。
  ///
  /// 只导出课程本体：考试、备注的颜色覆盖、按周次的临时调整都不进载荷，
  /// 这些是本地视图状态，导入方没有对应概念。
  factory ShareSchedulePayload.fromCourses({
    required List<CourseBlockData> courses,
    String owner = '',
    String title = '',
    String school = '',
    String semesterStart = '',
    List<ShareSectionTime> sectionTimes = const [],
  }) {
    final items = <ShareCourse>[];
    for (final course in courses) {
      if (course.source == CourseDataSource.exam) continue;
      final weeks = <int>{...course.activeWeeks}.toList()..sort();
      if (weeks.isEmpty || course.title.trim().isEmpty) continue;
      items.add(
        ShareCourse(
          title: course.title.trim(),
          teacher: course.teacher.trim(),
          location: course.location.trim(),
          dayIndex: course.dayIndex,
          // 本地索引 0 起，协议节次 1 起。
          startSection: course.startSection + 1,
          sectionCount: course.sectionCount <= 0 ? 1 : course.sectionCount,
          weeks: weeks,
          color: course.color.toARGB32(),
          note: course.note.trim(),
          weekNotes: {
            for (final entry in course.weekNotes.entries)
              entry.key.toString(): entry.value,
          },
          courseCode: course.courseCode,
          credit: course.credit,
        ),
      );
    }
    items.sort((left, right) {
      if (left.dayIndex != right.dayIndex) {
        return left.dayIndex.compareTo(right.dayIndex);
      }
      if (left.startSection != right.startSection) {
        return left.startSection.compareTo(right.startSection);
      }
      return left.title.compareTo(right.title);
    });
    var maxWeek = 0;
    for (final course in items) {
      for (final week in course.weeks) {
        if (week > maxWeek) maxWeek = week;
      }
    }
    return ShareSchedulePayload(
      owner: owner,
      title: title,
      school: school,
      semesterStart: semesterStart,
      maxWeek: maxWeek,
      source: 'pear',
      sectionTimes: sectionTimes,
      courses: items,
    );
  }

  factory ShareSchedulePayload.fromJson(Map<String, dynamic> json) {
    return ShareSchedulePayload(
      version: (json['v'] as num?)?.toInt() ?? 1,
      app: json['app']?.toString() ?? 'pear_schedule',
      owner: json['owner']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      school: json['school']?.toString() ?? '',
      semesterStart: json['semesterStart']?.toString() ?? '',
      maxWeek: (json['maxWeek'] as num?)?.toInt() ?? 0,
      source: json['source']?.toString() ?? '',
      sectionTimes: [
        for (final item in (json['sectionTimes'] as List<dynamic>? ?? const []))
          if (item is Map<String, dynamic>) ShareSectionTime.fromJson(item),
      ],
      courses: [
        for (final item in (json['courses'] as List<dynamic>? ?? const []))
          if (item is Map<String, dynamic>) ShareCourse.fromJson(item),
      ],
      warnings: [
        for (final item in (json['warnings'] as List<dynamic>? ?? const []))
          item.toString(),
      ],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'v': version,
      'app': app,
      if (owner.isNotEmpty) 'owner': owner,
      if (title.isNotEmpty) 'title': title,
      if (school.isNotEmpty) 'school': school,
      if (semesterStart.isNotEmpty) 'semesterStart': semesterStart,
      if (maxWeek > 0) 'maxWeek': maxWeek,
      if (source.isNotEmpty) 'source': source,
      if (sectionTimes.isNotEmpty)
        'sectionTimes': [for (final item in sectionTimes) item.toJson()],
      'courses': [for (final item in courses) item.toJson()],
      if (warnings.isNotEmpty) 'warnings': warnings,
    };
  }

  /// 导入为自定义课程时判断“是否已经导入过”的指纹。
  ///
  /// 必须带周次：同一门课在同一时段可能拆成前后半学期、单双周等多段
  /// （WakeUp 的课程块本来就是「星期 + 节次 + 周次范围」一条），
  /// 只比时段与课名会把后一段当重复丢掉，导进来的课表缺半学期。
  static String importDedupKey(CourseBlockData course) {
    final weeks = course.activeWeeks.toSet().toList()..sort();
    return '${course.dayIndex}|${course.startSection}|${course.sectionCount}|'
        '${course.title.trim()}|${course.location.trim()}|${weeks.join(',')}';
  }

  /// 转成本地课程块。
  ///
  /// [colorResolver] 只在载荷没有颜色（或颜色非法）时调用，用于按课程名
  /// 申请一个本应用的配色，保证导入后卡片有底色。
  List<CourseBlockData> toCourseBlocks({
    required Color Function(String title) colorResolver,
  }) {
    return [
      for (final course in courses)
        CourseBlockData(
          source: CourseDataSource.custom,
          title: course.title,
          note: course.note,
          weekNotes: {
            for (final entry in course.weekNotes.entries)
              if (int.tryParse(entry.key) != null)
                int.parse(entry.key): entry.value,
          },
          location: course.location,
          teacher: course.teacher,
          courseCode: course.courseCode,
          credit: course.credit,
          dayIndex: course.dayIndex,
          // 协议节次 1 起，本地索引 0 起；非法节次退回第 1 节。
          startSection: course.startSection > 0 ? course.startSection - 1 : 0,
          sectionCount: course.sectionCount,
          color: course.color == 0
              ? colorResolver(course.title)
              : Color(course.color),
          activeWeeks: course.weeks,
        ),
    ];
  }
}

/// 一门课的一个上课时段。
class ShareCourse {
  const ShareCourse({
    required this.title,
    this.teacher = '',
    this.location = '',
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.weeks,
    this.color = 0,
    this.note = '',
    this.weekNotes = const {},
    this.courseCode = '',
    this.credit = '',
  });

  final String title;
  final String teacher;
  final String location;
  final int dayIndex;
  final int startSection;
  final int sectionCount;
  final List<int> weeks;
  final int color;
  final String note;
  final Map<String, String> weekNotes;
  final String courseCode;
  final String credit;

  factory ShareCourse.fromJson(Map<String, dynamic> json) {
    return ShareCourse(
      title: json['title']?.toString() ?? '',
      teacher: json['teacher']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      dayIndex: (json['dayIndex'] as num?)?.toInt() ?? 0,
      startSection: (json['startSection'] as num?)?.toInt() ?? 1,
      sectionCount: (json['sectionCount'] as num?)?.toInt() ?? 1,
      weeks: [
        for (final item in (json['weeks'] as List<dynamic>? ?? const []))
          if (item is num) item.toInt(),
      ],
      color: (json['color'] as num?)?.toInt() ?? 0,
      note: json['note']?.toString() ?? '',
      weekNotes: _decodeWeekNotes(json['weekNotes']),
      courseCode: json['courseCode']?.toString() ?? '',
      credit: json['credit']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'teacher': teacher,
      'location': location,
      'dayIndex': dayIndex,
      'startSection': startSection,
      'sectionCount': sectionCount,
      'weeks': weeks,
      if (color != 0) 'color': color,
      if (note.isNotEmpty) 'note': note,
      if (weekNotes.isNotEmpty) 'weekNotes': weekNotes,
      if (courseCode.isNotEmpty) 'courseCode': courseCode,
      if (credit.isNotEmpty) 'credit': credit,
    };
  }

  /// 判断两门课是否重复，用于导入去重。
  String get identity =>
      '$dayIndex|$startSection|$sectionCount|${title.trim()}|${location.trim()}';

  /// 两门课除周次外的安排是否一致。
  bool sameSlot(ShareCourse other) =>
      dayIndex == other.dayIndex &&
      startSection == other.startSection &&
      sectionCount == other.sectionCount &&
      title.trim() == other.title.trim() &&
      location.trim() == other.location.trim();

  static Map<String, String> _decodeWeekNotes(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, String>{};
    for (final entry in raw.entries) {
      final value = entry.value?.toString() ?? '';
      if (value.trim().isEmpty) continue;
      result[entry.key.toString()] = value;
    }
    return result;
  }
}

/// 一节次的上课时间。
class ShareSectionTime {
  const ShareSectionTime({
    required this.section,
    required this.start,
    required this.end,
  });

  final int section;
  final String start;
  final String end;

  factory ShareSectionTime.fromJson(Map<String, dynamic> json) {
    return ShareSectionTime(
      section: (json['section'] as num?)?.toInt() ?? 0,
      start: json['start']?.toString() ?? '',
      end: json['end']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'section': section,
    'start': start,
    'end': end,
  };
}
