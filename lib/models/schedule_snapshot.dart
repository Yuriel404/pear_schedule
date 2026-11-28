import 'dart:convert';

/// 课表快照里的一门课：只保留算空闲时间需要的字段。
///
/// 不存教师、教室、颜色——分享给同学时，这些信息没有用处，只会让码变长。
class SnapshotCourse {
  const SnapshotCourse({
    required this.title,
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.weeks,
  });

  final String title;

  /// 0 = 周一 … 6 = 周日。
  final int dayIndex;

  /// 0 = 第 1 节。
  final int startSection;
  final int sectionCount;

  /// 上课周次（1 起）。
  final List<int> weeks;

  Map<String, Object?> toJson() => {
    't': title,
    'd': dayIndex,
    's': startSection,
    'c': sectionCount,
    'w': weeks,
  };

  static SnapshotCourse? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = (json['t']?.toString() ?? '').trim();
    final day = json['d'];
    final start = json['s'];
    final count = json['c'];
    if (title.isEmpty || day is! int || start is! int || count is! int) {
      return null;
    }
    if (day < 0 || day > 6 || start < 0 || count <= 0) return null;
    final rawWeeks = json['w'];
    final weeks = <int>[
      if (rawWeeks is List)
        for (final week in rawWeeks)
          if (week is int && week > 0) week,
    ];
    return SnapshotCourse(
      title: title,
      dayIndex: day,
      startSection: start,
      sectionCount: count,
      weeks: weeks,
    );
  }
}

/// 可以分享给同学的课表快照。
///
/// 做成自包含的文本码（`NJSC1:<base64url>`），不依赖服务端、不依赖蓝牙：
/// 同学把它粘进 App 就能还原出你的空闲时间。字段名故意用单字母，码更短。
class ScheduleSnapshot {
  const ScheduleSnapshot({
    required this.owner,
    required this.createdAt,
    required this.courses,
  });

  /// 分享者昵称；留空时显示「同学」。
  final String owner;

  /// 生成时间（毫秒），用于列表排序与标识。
  final int createdAt;

  final List<SnapshotCourse> courses;

  /// 快照前缀，用来区分别的文本。
  static const String codePrefix = 'NJSC1:';

  String get displayOwner => owner.trim().isEmpty ? '同学' : owner.trim();

  String get id => '$owner-$createdAt';

  Map<String, Object?> toJson() => {
    'n': owner,
    'a': createdAt,
    'c': [for (final course in courses) course.toJson()],
  };

  /// 编码成可粘贴的文本码。
  String encode() {
    final json = jsonEncode(toJson());
    return '$codePrefix${base64Url.encode(utf8.encode(json))}';
  }

  /// 解析文本码；不是本格式或内容损坏时返回 null。
  static ScheduleSnapshot? decode(String raw) {
    var text = raw.trim();
    if (!text.startsWith(codePrefix)) return null;
    text = text.substring(codePrefix.length);
    // 允许用户从聊天记录里复制时带上换行、空格。
    text = text.replaceAll(RegExp(r'\s+'), '');
    try {
      final padded = text.padRight((text.length + 3) ~/ 4 * 4, '=');
      final json = utf8.decode(base64Url.decode(padded));
      final payload = jsonDecode(json);
      if (payload is! Map) return null;
      return fromJsonObject(payload);
    } catch (_) {
      return null;
    }
  }

  /// 从 [toJson] 产出的结构还原。
  ///
  /// 房间接口返回的快照用的是同一份结构，两条链路共用这一份解析，
  /// 避免两处规则不一致导致同一个人的课表在文本码和房间里条数不同。
  static ScheduleSnapshot? fromJsonObject(Map<dynamic, dynamic> payload) {
    final owner = (payload['n']?.toString() ?? '').trim();
    final createdAt = payload['a'];
    final rawCourses = payload['c'];
    if (rawCourses is! List) return null;
    final courses = <SnapshotCourse>[
      for (final item in rawCourses) ?SnapshotCourse.fromJson(item),
    ];
    if (courses.isEmpty) return null;
    return ScheduleSnapshot(
      owner: owner,
      createdAt: createdAt is int ? createdAt : 0,
      courses: courses,
    );
  }
}

/// 一段连续的空闲节次。
class FreeSlot {
  const FreeSlot({
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
  });

  final int dayIndex;
  final int startSection;
  final int sectionCount;

  int get endSection => startSection + sectionCount - 1;
}

/// 计算若干份课表在指定周的**共同空闲**时段。
///
/// 以 [totalSections] 节为一整体时间轴：有人在这节课有课，这个槽就算被占。
/// 连续空闲的槽合并成一段，方便直接说「周三 5-6 节」。
List<FreeSlot> computeCommonFreeSlots({
  required List<ScheduleSnapshot> snapshots,
  required int week,
  int totalSections = 13,
}) {
  if (snapshots.isEmpty) return const [];
  // 周次是 1 起的：调用方偶尔会传 0（例如「第 0 周」这种缺省值），
  // 不能因此把整周都当成没有课——那会让界面显示成「全天空闲」。
  final target = week < 1 ? 1 : week;
  final busy = List.generate(7, (_) => List<bool>.filled(totalSections, false));
  for (final snapshot in snapshots) {
    for (final course in snapshot.courses) {
      // 周次为空的课按「每周都上」处理，宁可少算空闲，也不给出错误的空档。
      final active = course.weeks.isEmpty || course.weeks.contains(target);
      if (!active) continue;
      // 网课没有固定节次，不参与「共同空闲」的占用计算。
      if (course.startSection < 0 || course.startSection >= totalSections) {
        continue;
      }
      final end = (course.startSection + course.sectionCount).clamp(
        0,
        totalSections,
      );
      for (
        var section = course.startSection.clamp(0, totalSections - 1);
        section < end;
        section += 1
      ) {
        busy[course.dayIndex][section] = true;
      }
    }
  }
  final slots = <FreeSlot>[];
  for (var day = 0; day < 7; day += 1) {
    var section = 0;
    while (section < totalSections) {
      if (busy[day][section]) {
        section += 1;
        continue;
      }
      final start = section;
      while (section < totalSections && !busy[day][section]) {
        section += 1;
      }
      slots.add(
        FreeSlot(
          dayIndex: day,
          startSection: start,
          sectionCount: section - start,
        ),
      );
    }
  }
  return slots;
}
