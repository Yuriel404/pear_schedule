import 'course_block_data.dart';
import 'week_spec.dart';

/// 一条「本地调整」：对某门课在指定周次内的局部改写（改时间 / 改地点 / 备注）。
///
/// 作用域 = 课程键 + 星期几 + 周次集合；周次为空集合表示「全学期」。
/// 数据形状按「可按课程聚合」设计，便于将来增加管理页而不必迁移数据。
class CourseAdjustment {
  const CourseAdjustment({
    required this.id,
    required this.courseKey,
    required this.dayIndex,
    required this.weeks,
    this.startSection,
    this.sectionCount,
    this.location,
    required this.updatedAt,
  });

  final String id;

  /// 课程键：教务课程号优先，否则「课程名|教师」。跨刷新稳定定位用。
  final String courseKey;

  /// 生效的星期（0 = 周一）。
  final int dayIndex;

  /// 适用周次；空集合表示「全学期」。
  final Set<int> weeks;

  /// 调整后的起始小节（0 基，与 [CourseBlockData.startSection] 同义）；null = 时间不变。
  final int? startSection;

  /// 调整后的节数；null = 时间不变。
  final int? sectionCount;

  /// 调整后的地点；null = 地点不变。
  final String? location;

  final DateTime updatedAt;

  bool get changesTime => startSection != null || sectionCount != null;

  bool get changesLocation => location != null && location!.trim().isNotEmpty;

  /// 是否为长期调整（周次留空 = 全学期）。
  bool get isPermanent => weeks.isEmpty;

  bool appliesToWeek(int week) => isPermanent || weeks.contains(week);

  /// 一句人话描述，用于详情页的「本地调整」行；传入 [original] 时会带出原值对照。
  String describe({CourseBlockData? original}) {
    final parts = <String>[];
    if (changesTime) {
      final start0 = startSection ?? original?.startSection ?? 0;
      final count = sectionCount ?? original?.sectionCount ?? 1;
      final newTime = '${start0 + 1}-${start0 + count} 节';
      final oldTime = original == null
          ? null
          : '${original.startSection + 1}-${original.startSection + original.sectionCount} 节';
      parts.add(
        oldTime == null ? '时间改为 $newTime' : '时间 $oldTime → $newTime',
      );
    }
    if (changesLocation) {
      final newRoom = location!.trim();
      final oldRoom = original?.location.trim() ?? '';
      parts.add(
        oldRoom.isEmpty ? '地点改为 $newRoom' : '地点 $oldRoom → $newRoom',
      );
    }
    final body = parts.isEmpty ? '仅添加备注' : parts.join('；');
    final scope = isPermanent ? '全学期' : '第 ${WeekSpec.format(weeks)} 周';
    return '$scope：$body';
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'courseKey': courseKey,
      'dayIndex': dayIndex,
      'weeks': weeks.toList()..sort(),
      if (startSection != null) 'startSection': startSection,
      if (sectionCount != null) 'sectionCount': sectionCount,
      if (location != null) 'location': location,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  static CourseAdjustment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final courseKey = raw['courseKey']?.toString() ?? '';
    final dayIndex = (raw['dayIndex'] as num?)?.toInt();
    if (id.isEmpty || courseKey.isEmpty || dayIndex == null) return null;
    final weeks = <int>{};
    if (raw['weeks'] is List) {
      for (final item in raw['weeks'] as List) {
        final week = int.tryParse(item.toString());
        if (week != null) weeks.add(week);
      }
    }
    return CourseAdjustment(
      id: id,
      courseKey: courseKey,
      dayIndex: dayIndex,
      weeks: weeks,
      startSection: (raw['startSection'] as num?)?.toInt(),
      sectionCount: (raw['sectionCount'] as num?)?.toInt(),
      location: raw['location']?.toString(),
      updatedAt:
          DateTime.tryParse(raw['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

/// 课程键：教务课程号优先，否则「课程名|教师」。
///
/// 刻意**不含**地点与节次：调整的初衷就是「教务的时间/地点不对」，若把它们算进键里，
/// 教务侧一旦更新，调整就会失联。
String courseKeyOf(CourseBlockData course) {
  final code = course.courseCode.trim();
  if (code.isNotEmpty) return 'code:$code';
  return 'name:${course.title.trim()}|${course.teacher.trim()}';
}
