import 'package:flutter/foundation.dart';

import 'course_block_data.dart';
import 'week_spec.dart';

/// 一条「教务课程修改记录」，只覆盖用户能编辑的字段。
///
/// 身份分两层：
/// - [courseId]：课程标识（见 `ScheduleRepository.noteKeyOf`），用于在重新同步后
///   把记录重新挂回同一门课；它不含周次，因此同一门课的多段周次共用同一个值。
/// - [segmentWeeks]：这条记录当初作用于哪一段（该段在**教务数据里**的周次）。
///   教务会把同一门课在同一大节拆成多段（前后半学期、单周调课），只用 [courseId]
///   无法区分，会把一段的修改套到其他段上。
///
/// 记录只保存「用户可编辑字段」，课程号、学分、上课班级、分班名等教务字段永远
/// 取自原始课程，记录再旧也不会把它们抹掉。
@immutable
class CourseOverride {
  const CourseOverride({
    required this.courseId,
    required this.segmentWeeks,
    required this.title,
    required this.location,
    required this.teacher,
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.activeWeeks,
    required this.updatedAt,
    this.note = '',
    this.weekNotes = const {},
  });

  /// 课程标识；与 [CourseBlockData.id] 同一套规则。
  final String courseId;

  /// 记录作用的周次段在教务数据里的周次（升序、去重）。
  final List<int> segmentWeeks;

  final String title;
  final String location;
  final String teacher;
  final String note;
  final Map<int, String> weekNotes;
  final int dayIndex;
  final int startSection;
  final int sectionCount;

  /// 用户设置的上课周次（可能被用户改过，与 [segmentWeeks] 不同）。
  final List<int> activeWeeks;

  final DateTime updatedAt;

  /// 存档键：同一课程标识下，按周次段区分。
  String get key => '$courseId#${segmentWeeks.join(',')}';

  /// 判断这条记录是否作用于 [weeks] 这一段。
  bool matchesSegment(List<int> weeks) =>
      segmentWeeks.length == weeks.length &&
      segmentWeeks.toSet().containsAll(weeks);

  /// 与某一段周次的交集元素个数，用于在多个候选段里挑最接近的一个。
  int overlapWith(List<int> weeks) {
    final target = weeks.toSet();
    var count = 0;
    for (final week in segmentWeeks) {
      if (target.contains(week)) count++;
    }
    return count;
  }

  /// 把记录套用到原始课程块上。
  ///
  /// 只替换用户可编辑字段；课程号、学分、班级、分班名、考试时刻等原样保留。
  /// 周次或节次被用户改过时，对应的「待确认」标记随之取消。
  CourseBlockData applyTo(CourseBlockData block) {
    final weeksChanged = !listEquals(activeWeeks, block.activeWeeks);
    final sectionsChanged =
        startSection != block.startSection ||
        sectionCount != block.sectionCount;
    return block.copyWith(
      title: title,
      location: location,
      teacher: teacher,
      note: note,
      weekNotes: weekNotes,
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      activeWeeks: activeWeeks,
      weeksUnconfirmed: weeksChanged ? false : block.weeksUnconfirmed,
      sectionRangeUnconfirmed: sectionsChanged
          ? false
          : block.sectionRangeUnconfirmed,
    );
  }

  CourseOverride copyWith({
    String? courseId,
    List<int>? segmentWeeks,
    DateTime? updatedAt,
  }) {
    return CourseOverride(
      courseId: courseId ?? this.courseId,
      segmentWeeks: segmentWeeks ?? this.segmentWeeks,
      title: title,
      location: location,
      teacher: teacher,
      note: note,
      weekNotes: weekNotes,
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      activeWeeks: activeWeeks,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'courseId': courseId,
      'segmentWeeks': segmentWeeks.toList()..sort(),
      'title': title,
      'location': location,
      'teacher': teacher,
      'note': note,
      if (weekNotes.isNotEmpty)
        'weekNotes': {
          for (final entry in weekNotes.entries)
            entry.key.toString(): entry.value,
        },
      'dayIndex': dayIndex,
      'startSection': startSection,
      'sectionCount': sectionCount,
      'activeWeeks': activeWeeks.toList()..sort(),
      'updatedAt': updatedAt.millisecondsSinceEpoch,
    };
  }

  /// 读回存档；字段缺失或类型不符时返回 null（跳过这条，不影响其他记录）。
  static CourseOverride? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final courseId = raw['courseId']?.toString().trim() ?? '';
    if (courseId.isEmpty) return null;
    final segmentWeeks = _decodeWeeks(raw['segmentWeeks']);
    if (segmentWeeks.isEmpty) return null;
    final activeWeeks = _decodeWeeks(raw['activeWeeks']);
    final weekNotes = <int, String>{};
    final rawWeekNotes = raw['weekNotes'];
    if (rawWeekNotes is Map) {
      for (final entry in rawWeekNotes.entries) {
        final week = int.tryParse(entry.key.toString());
        if (week == null) continue;
        weekNotes[week] = entry.value?.toString() ?? '';
      }
    }
    return CourseOverride(
      courseId: courseId,
      segmentWeeks: segmentWeeks,
      title: raw['title']?.toString() ?? '',
      location: raw['location']?.toString() ?? '',
      teacher: raw['teacher']?.toString() ?? '',
      note: raw['note']?.toString() ?? '',
      weekNotes: weekNotes,
      dayIndex: (raw['dayIndex'] as num?)?.toInt() ?? 0,
      startSection: (raw['startSection'] as num?)?.toInt() ?? 0,
      sectionCount: (raw['sectionCount'] as num?)?.toInt() ?? 1,
      activeWeeks: activeWeeks.isEmpty ? segmentWeeks : activeWeeks,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (raw['updatedAt'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  static List<int> _decodeWeeks(Object? raw) {
    if (raw is! List) return const [];
    final values = <int>{};
    for (final item in raw) {
      if (item is num) values.add(item.toInt());
    }
    final sorted = values.toList()..sort();
    return sorted;
  }
}

/// 一条字段差异：字段名、教务原值、本地改动后的值。
@immutable
class CourseOverrideChange {
  const CourseOverrideChange({
    required this.label,
    required this.original,
    required this.edited,
  });

  final String label;

  /// 教务系统原值。
  final String original;

  /// 本地改动后的值。
  final String edited;

  @override
  bool operator ==(Object other) =>
      other is CourseOverrideChange &&
      other.label == label &&
      other.original == original &&
      other.edited == edited;

  @override
  int get hashCode => Object.hash(label, original, edited);

  @override
  String toString() => '$label：$original → $edited';
}

/// 管理页用的一条记录：修改记录 + 它对应的教务原始课程块。
@immutable
class CourseOverrideEntry {
  const CourseOverrideEntry({required this.override, this.original});

  final CourseOverride override;

  /// 对应的教务原始课程块；课表里已经找不到这一段时为 null。
  final CourseBlockData? original;

  /// 是否仍作用于课表里的某一段。
  bool get applied => original != null;

  String get title {
    final value = override.title.trim();
    return value.isEmpty ? (original?.title ?? override.courseId) : value;
  }

  String get weeksLabel => WeekSpec.format(override.activeWeeks.toSet());

  /// 与教务原值的差异；没有差异（例如只改回原值）时返回空列表。
  List<CourseOverrideChange> get changes {
    final source = original;
    if (source == null) return const [];
    final items = <CourseOverrideChange>[];
    void addText(String label, String before, String after) {
      if (before.trim() == after.trim()) return;
      items.add(
        CourseOverrideChange(
          label: label,
          original: _textValue(before),
          edited: _textValue(after),
        ),
      );
    }

    addText('课程名', source.title, override.title);
    addText('上课地点', source.location, override.location);
    addText('上课教师', source.teacher, override.teacher);
    addText(
      '备注',
      _noteLabel(source.note, source.weekNotes),
      _noteLabel(override.note, override.weekNotes),
    );
    if (source.dayIndex != override.dayIndex) {
      items.add(
        CourseOverrideChange(
          label: '星期',
          original: _dayLabel(source.dayIndex),
          edited: _dayLabel(override.dayIndex),
        ),
      );
    }
    if (source.startSection != override.startSection ||
        source.sectionCount != override.sectionCount) {
      items.add(
        CourseOverrideChange(
          label: '节次',
          original: _sectionLabel(source.startSection, source.sectionCount),
          edited: _sectionLabel(override.startSection, override.sectionCount),
        ),
      );
    }
    addText(
      '上课周次',
      WeekSpec.format(source.activeWeeks.toSet()),
      WeekSpec.format(override.activeWeeks.toSet()),
    );
    return items;
  }

  static String _textValue(String raw) {
    final value = raw.trim();
    return value.isEmpty ? '无' : value;
  }

  static String _dayLabel(int dayIndex) {
    const labels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    if (dayIndex < 0 || dayIndex >= labels.length) return '未知';
    return labels[dayIndex];
  }

  static String _noteLabel(String note, Map<int, String> weekNotes) {
    if (weekNotes.isEmpty) return note;
    return '$note（含 ${weekNotes.length} 条按周备注）';
  }

  static String _sectionLabel(int startSection, int sectionCount) =>
      '第 ${startSection + 1}-${startSection + sectionCount} 节';
}
