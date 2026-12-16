class ExamEntry {
  const ExamEntry({
    required this.semester,
    required this.courseCode,
    required this.courseName,
    required this.examTime,
    required this.examRoom,
    required this.seatNumber,
    this.id = '',
    this.isCustom = false,
    this.ownerKey = '',
  });

  /// 用户自己新增的考试才有 id（教务来的没有，也不该有：它下次同步就变了）。
  final String id;

  /// 用户自建。同步不会覆盖它，界面上允许编辑与删除。
  final bool isCustom;

  /// 归属账号（学号）。自建数据按账号隔离，避免同一台设备上换账号后看到别人的考试。
  final String ownerKey;

  final String semester;
  final String courseCode;
  final String courseName;
  final String examTime;
  final String examRoom;
  final String seatNumber;

  String get title => courseName.isEmpty ? '未命名考试' : courseName;

  Map<String, dynamic> toJson() {
    return {
      'semester': semester,
      'courseCode': courseCode,
      'courseName': courseName,
      'examTime': examTime,
      'examRoom': examRoom,
      'seatNumber': seatNumber,
      if (id.isNotEmpty) 'id': id,
      if (isCustom) 'isCustom': true,
      if (ownerKey.isNotEmpty) 'ownerKey': ownerKey,
    };
  }

  factory ExamEntry.fromJson(Map<String, dynamic> json) {
    return ExamEntry(
      semester: json['semester']?.toString() ?? '',
      courseCode: json['courseCode']?.toString() ?? '',
      courseName: json['courseName']?.toString() ?? '',
      examTime: json['examTime']?.toString() ?? '',
      examRoom: json['examRoom']?.toString() ?? '',
      seatNumber: json['seatNumber']?.toString() ?? '',
      id: json['id']?.toString() ?? '',
      isCustom: json['isCustom'] == true,
      ownerKey: json['ownerKey']?.toString() ?? '',
    );
  }

  ExamEntry copyWith({
    String? semester,
    String? courseCode,
    String? courseName,
    String? examTime,
    String? examRoom,
    String? seatNumber,
    String? id,
    bool? isCustom,
    String? ownerKey,
  }) {
    return ExamEntry(
      semester: semester ?? this.semester,
      courseCode: courseCode ?? this.courseCode,
      courseName: courseName ?? this.courseName,
      examTime: examTime ?? this.examTime,
      examRoom: examRoom ?? this.examRoom,
      seatNumber: seatNumber ?? this.seatNumber,
      id: id ?? this.id,
      isCustom: isCustom ?? this.isCustom,
      ownerKey: ownerKey ?? this.ownerKey,
    );
  }

  /// 考试时间文本的解析结果；文本对不上格式时为 null。
  ExamTimeRange? get timeRange => parseExamTimeRange(examTime);

  /// 是否还没考完（「未来的考试」判定）。
  ///
  /// 时间解析不出来时按「未来」处理：宁可多提醒一场其实已经考完的，也不要
  /// 因为教务换了时间格式就漏掉真正的考试提醒。
  bool isUpcoming(DateTime now) {
    final range = timeRange;
    if (range == null) {
      return true;
    }
    return range.end.isAfter(now);
  }

  /// 是否已经考完（结束时刻不晚于 [now]）。
  ///
  /// 用于「考过的考试继续留在列表里但置灰展示」：时间解析不出来时返回
  /// false，不把无法判断的条目当成历史记录；这类条目在下一次同步里若被
  /// 教务去掉，也会按正常规则移除。
  bool isPast(DateTime now) {
    final range = timeRange;
    if (range == null) {
      return false;
    }
    return !range.end.isAfter(now);
  }
}

/// 一场考试的起止时刻。
class ExamTimeRange {
  const ExamTimeRange({required this.start, required this.end});

  final DateTime start;
  final DateTime end;
}

/// 解析教务给出的考试时间文本，形如 `2026-01-12 09:00~11:00`。
///
/// 教务偶尔会夹带全角符号（：～—－），先归一化再匹配；只有日期没有时段时
/// （例如只写了考试日期），结束时刻取当天 23:59:59，这样「当天开考」一整天
/// 都还算未来。完全对不上时返回 null。
ExamTimeRange? parseExamTimeRange(String value) {
  final normalized = value
      .replaceAll('：', ':')
      .replaceAll('～', '~')
      .replaceAll('—', '-')
      .replaceAll('－', '-')
      .replaceAll('–', '-')
      .trim();
  if (normalized.isEmpty) {
    return null;
  }

  int? number(String? raw) => int.tryParse(raw ?? '');

  final withRange = RegExp(
    r'^(\d{4})-(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})\s*[~]\s*(\d{1,2}):(\d{2})$',
  ).firstMatch(normalized);
  if (withRange != null) {
    final year = number(withRange.group(1));
    final month = number(withRange.group(2));
    final day = number(withRange.group(3));
    final startHour = number(withRange.group(4));
    final startMinute = number(withRange.group(5));
    final endHour = number(withRange.group(6));
    final endMinute = number(withRange.group(7));
    if (year == null ||
        month == null ||
        day == null ||
        startHour == null ||
        startMinute == null ||
        endHour == null ||
        endMinute == null) {
      return null;
    }
    final start = DateTime(year, month, day, startHour, startMinute);
    var end = DateTime(year, month, day, endHour, endMinute);
    // 跨零点的极端情况（如 23:00~01:00）：结束时刻按第二天算。
    if (!end.isAfter(start)) {
      end = end.add(const Duration(days: 1));
    }
    return ExamTimeRange(start: start, end: end);
  }

  final dateOnly = RegExp(
    r'^(\d{4})-(\d{1,2})-(\d{1,2})',
  ).firstMatch(normalized);
  if (dateOnly != null) {
    final year = number(dateOnly.group(1));
    final month = number(dateOnly.group(2));
    final day = number(dateOnly.group(3));
    if (year == null || month == null || day == null) {
      return null;
    }
    return ExamTimeRange(
      start: DateTime(year, month, day),
      end: DateTime(year, month, day, 23, 59, 59),
    );
  }
  return null;
}
