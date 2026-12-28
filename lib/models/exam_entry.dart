import '../data/schedule_data.dart';

/// 读取可空的字符串字段：缺失或空串都当作「没有这个值」。
String? _nullableText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

class ExamEntry {
  const ExamEntry({
    required this.semester,
    required this.courseCode,
    required this.courseName,
    required this.examTime,
    required this.examRoom,
    required this.seatNumber,
    this.noticeUrl = '',
    this.sourceUrl = '',
    this.overrideExamTime,
    this.overrideExamRoom,
    this.overrideSeatNumber,
    this.note = '',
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

  /// 研究生院官网原文地址。只有从考试信息服务匹配到座位记录时才有值。
  ///
  /// 用系统浏览器打开，不需要签名：这是公告页的公网地址。
  final String noticeUrl;

  /// 签到单（逐人座位表）的上游 xlsx 地址。
  ///
  /// 同样用系统浏览器打开。走服务端的 `/api/v1/files/{key}` 要带 HMAC 签名，
  /// 浏览器带不了，所以用上游直链。
  final String sourceUrl;

  /// 用户手动改过的开考时间。为空表示沿用自动获取的值。
  ///
  /// 覆盖值单独存，不改 [examTime]：同步时要拿原值算身份键，也要拿原值和
  /// 用户值比较，才能判断「本地和教务是否已经不一致」。
  final String? overrideExamTime;

  /// 用户手动改过的教室。语义同 [overrideExamTime]。
  final String? overrideExamRoom;

  /// 用户手动改过的座位号。语义同 [overrideExamTime]。
  final String? overrideSeatNumber;

  /// 用户备注，例如「带计算器」「考场改到二楼」。只在本地，教务没有对应值，
  /// 因此永远不算与教务冲突。
  final String note;

  /// 实际展示用的开考时间。
  String get displayExamTime => overrideExamTime ?? examTime;

  /// 实际展示用的教室。
  String get displayExamRoom => overrideExamRoom ?? examRoom;

  /// 实际展示用的座位号。
  String get displaySeatNumber => overrideSeatNumber ?? seatNumber;

  /// 是否改过教务给出的字段（时间、教室、座位号）。
  ///
  /// 备注不算：教务没有备注这一项，写了备注不代表与教务不一致。
  bool get isEdited =>
      overrideExamTime != null ||
      overrideExamRoom != null ||
      overrideSeatNumber != null;

  /// 是否写了备注。
  bool get hasNote => note.isNotEmpty;

  /// 是否有任何本地内容需要跨同步保留。
  bool get hasLocalContent => isEdited || hasNote;

  /// 有用户修改、且自动值已经不是用户改的那个值的字段。
  ///
  /// 教务改期或换考场之后，这里会非空，卡片要把差异挑出来提醒用户：他上次
  /// 手动改的内容和学校最新发布的不一致了，需要自己确认以哪份为准。
  List<String> get divergentFields {
    final fields = <String>[];
    if (overrideExamTime != null && overrideExamTime != examTime) {
      fields.add('时间');
    }
    if (overrideExamRoom != null && overrideExamRoom != examRoom) {
      fields.add('地点');
    }
    if (overrideSeatNumber != null && overrideSeatNumber != seatNumber) {
      fields.add('座位号');
    }
    return fields;
  }

  /// 覆盖项的稳定键：学期 + 课程身份 + 自动获取的开考时间。
  ///
  /// 课程身份优先用课程号，没有课程号时才退回课程名：不同课程可能同名，
  /// 只按课名拼键会让同一场考试的同名课程互相套用覆盖值。
  ///
  /// 必须用 [examTime] 而不是 [displayExamTime]：用户改完时间后，键仍要指向
  /// 同一条记录，否则刷新一次就找不到自己那条覆盖记录了。
  String get identityKey {
    final code = courseCode.trim();
    final course = code.isEmpty ? courseName : 'code:$code';
    return '$semester|$course|$examTime';
  }

  String get title => courseName.isEmpty ? '未命名考试' : courseName;

  /// 星期标签，形如「周日」。时间解析不出时为空串。
  ///
  /// 用 [scheduleDays] 而不是另建一份映射：课表页、考试列表、提醒弹窗都从
  /// 这一个常量取，不会出现两套叫法。
  String get weekdayLabel {
    final start = timeRange?.start;
    if (start == null) {
      return '';
    }
    return scheduleDays[start.weekday - 1];
  }

  Map<String, dynamic> toJson() {
    return {
      'semester': semester,
      'courseCode': courseCode,
      'courseName': courseName,
      'examTime': examTime,
      'examRoom': examRoom,
      'seatNumber': seatNumber,
      if (noticeUrl.isNotEmpty) 'noticeUrl': noticeUrl,
      if (sourceUrl.isNotEmpty) 'sourceUrl': sourceUrl,
      if (overrideExamTime != null) 'overrideExamTime': overrideExamTime,
      if (overrideExamRoom != null) 'overrideExamRoom': overrideExamRoom,
      if (overrideSeatNumber != null) 'overrideSeatNumber': overrideSeatNumber,
      if (note.isNotEmpty) 'note': note,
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
      noticeUrl: json['noticeUrl']?.toString() ?? '',
      sourceUrl: json['sourceUrl']?.toString() ?? '',
      overrideExamTime: _nullableText(json['overrideExamTime']),
      overrideExamRoom: _nullableText(json['overrideExamRoom']),
      overrideSeatNumber: _nullableText(json['overrideSeatNumber']),
      note: json['note']?.toString() ?? '',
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
    String? noticeUrl,
    String? sourceUrl,
    String? overrideExamTime,
    String? overrideExamRoom,
    String? overrideSeatNumber,
    String? note,

    /// 置为 true 时清掉三个覆盖值，「恢复教务值」走这条。
    bool clearOverrides = false,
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
      noticeUrl: noticeUrl ?? this.noticeUrl,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      overrideExamTime: clearOverrides
          ? null
          : (overrideExamTime ?? this.overrideExamTime),
      overrideExamRoom: clearOverrides
          ? null
          : (overrideExamRoom ?? this.overrideExamRoom),
      overrideSeatNumber: clearOverrides
          ? null
          : (overrideSeatNumber ?? this.overrideSeatNumber),
      note: note ?? this.note,
      id: id ?? this.id,
      isCustom: isCustom ?? this.isCustom,
      ownerKey: ownerKey ?? this.ownerKey,
    );
  }

  /// 考试时间文本的解析结果；文本对不上格式时为 null。
  ///
  /// 用展示值解析：用户改过时间后，星期和「是否已考完」都要跟着用户的时间走。
  ExamTimeRange? get timeRange => parseExamTimeRange(displayExamTime);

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
  /// 用于「考过的考试继续留在列表里但弱化展示」：时间解析不出来时返回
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
