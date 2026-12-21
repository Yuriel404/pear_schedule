import 'dart:convert';

/// 日程条目的类型。
///
/// 两类条目共用一套时间字段，日视图因此可以把课程、日程、待办放进同一条
/// 时间轴排序，不需要维护两套排序规则。
enum AgendaEntryKind {
  /// 日程：占用一段时间，可以全天。
  event,

  /// 待办：只有一个截止时刻，或完全不定时。
  todo,
}

/// 日程与待办共用的本地条目。
///
/// 字段约定：
/// - [date] 只取年月日；待办允许为 null，表示「未安排日期」。
/// - [startMinute] / [endMinute] 是距零点的分钟数。日程用两个；待办只用
///   [startMinute] 表示截止时刻，可空（表示当天之内完成即可）。
/// - [endMinute] 允许超过 1440，表示结束时刻落在次日（例如 22:30 到次日 01:00
///   存为 start = 1350、end = 1500）。日期仍然只到天，不引入结束日期字段。
/// - [allDay] 只对日程有效；为真时忽略起止分钟。
/// - [courseKey] 是课程身份键（见 `courseKeyOf`），为空表示不关联课程。
///   [courseTitle] 是创建时的课名快照，课程被删除后仍然能把条目显示出来。
class AgendaEntry {
  const AgendaEntry({
    required this.id,
    required this.kind,
    required this.title,
    this.note = '',
    this.location = '',
    this.date,
    this.startMinute,
    this.endMinute,
    this.allDay = false,
    this.done = false,
    this.courseKey = '',
    this.courseTitle = '',
    required this.createdAt,
    this.completedAt,
    this.deadline,
    this.rrule,
    this.exdates = const [],
    this.reminderOffsets = const [],
    this.updatedAt,
    this.deletedAt,
    this.version = 1,
  });

  final String id;
  final AgendaEntryKind kind;
  final String title;
  final String note;
  final String location;

  /// 只取年月日，时刻由 [startMinute] 表达。
  final DateTime? date;

  /// 日程：开始时刻；待办：截止时刻。距零点分钟数。
  final int? startMinute;

  /// 日程：结束时刻。待办恒为 null。
  final int? endMinute;

  final bool allDay;
  final bool done;
  final String courseKey;
  final String courseTitle;
  final DateTime createdAt;
  final DateTime? completedAt;

  /// 硬性截止日。与 [date]（执行日）分离：待办可以「今天做、周五交」。
  ///
  /// P0 阶段恒为 null 且不开放界面，字段先落位，避免 P1 再加一次表结构迁移。
  final DateTime? deadline;

  /// RFC 5545 重复规则。null 表示不重复，P0 阶段只存不用。
  final String? rrule;

  /// 重复规则的例外日期（`yyyy-MM-dd`），P0 阶段只存不用。
  final List<String> exdates;

  /// 提醒：相对开始时刻提前的分钟数，0 表示准点。
  ///
  /// 只有「有确定时刻」的条目能配提醒：全天日程与没有截止时刻的待办没有时间
  /// 锚点，编辑器不会给出这一项。
  final List<int> reminderOffsets;

  /// 最后一次写入时间。为 null 表示创建后从未修改（此时以 [createdAt] 计）。
  final DateTime? updatedAt;

  /// 软删除时间。非 null 的条目不再出现在任何常规查询与检索里，
  /// 但仍留在本地，供撤销与后续同步墓碑使用。
  final DateTime? deletedAt;

  /// 乐观锁版本号。每次成功写入 +1，用于多端同步的字段级比较。
  final int version;

  bool get isTodo => kind == AgendaEntryKind.todo;

  bool get isDeleted => deletedAt != null;

  /// 用于同步与提醒对账的「最后写入时间」。
  DateTime get effectiveUpdatedAt => updatedAt ?? createdAt;

  /// 硬性截止日的 `yyyy-MM-dd`；未设置时返回空串。
  String get deadlineKey => deadline == null ? '' : formatDateKey(deadline!);

  bool get isEvent => kind == AgendaEntryKind.event;

  /// 是否需要落在时间轴上。
  ///
  /// 全天日程、没有时刻的待办都不落在时间轴上，它们进日视图顶部的固定区。
  bool get isTimed {
    if (date == null) return false;
    if (isEvent && allDay) return false;
    return startMinute != null;
  }

  /// 没有日期、也没有时刻：只在日程页的「未安排」分组里出现。
  bool get isUnscheduled => date == null;

  /// 日程是否跨越零点。
  bool get crossesMidnight {
    final end = endMinute;
    return isEvent && end != null && end > 24 * 60;
  }

  /// 跨零点时，次日部分的结束分钟数（已减去 1440）。
  int? get nextDayEndMinute {
    if (!crossesMidnight) return null;
    return endMinute! - 24 * 60;
  }

  /// 日程的结束时刻；缺省时按开始后 60 分钟补齐，只为绘制服务。
  int get effectiveEndMinute {
    final start = startMinute;
    if (start == null) return 0;
    final end = endMinute;
    if (end != null && end > start) return end;
    return (start + 60).clamp(0, 24 * 60);
  }

  /// `yyyy-MM-dd` 形式的日期键；无日期时返回空串。
  String get dateKey => date == null ? '' : formatDateKey(date!);

  /// 时间文本：`08:00-09:30` / `09:00 截止` / `全天` / `未安排`。
  String get timeLabel {
    if (isTodo) {
      final minute = startMinute;
      if (date == null) return '未安排';
      if (minute == null) return '当天';
      return '${formatMinute(minute)} 截止';
    }
    if (allDay) return '全天';
    final start = startMinute;
    if (start == null) return '全天';
    final end = endMinute;
    if (end == null || end <= start) return formatMinute(start);
    if (end > 24 * 60) {
      return '${formatMinute(start)}-次日 ${formatMinute(end - 24 * 60)}';
    }
    return '${formatMinute(start)}-${formatMinute(end)}';
  }

  AgendaEntry copyWith({
    String? id,
    AgendaEntryKind? kind,
    String? title,
    String? note,
    String? location,
    DateTime? date,
    int? startMinute,
    int? endMinute,
    bool? allDay,
    bool? done,
    String? courseKey,
    String? courseTitle,
    DateTime? createdAt,
    DateTime? completedAt,
    DateTime? deadline,
    String? rrule,
    List<String>? exdates,
    List<int>? reminderOffsets,
    DateTime? updatedAt,
    DateTime? deletedAt,
    int? version,
    bool clearDate = false,
    bool clearStartMinute = false,
    bool clearEndMinute = false,
    bool clearCompletedAt = false,
    bool clearDeadline = false,
    bool clearDeletedAt = false,
  }) {
    return AgendaEntry(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      note: note ?? this.note,
      location: location ?? this.location,
      date: clearDate ? null : date ?? this.date,
      startMinute: clearStartMinute ? null : startMinute ?? this.startMinute,
      endMinute: clearEndMinute ? null : endMinute ?? this.endMinute,
      allDay: allDay ?? this.allDay,
      done: done ?? this.done,
      courseKey: courseKey ?? this.courseKey,
      courseTitle: courseTitle ?? this.courseTitle,
      createdAt: createdAt ?? this.createdAt,
      completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
      deadline: clearDeadline ? null : deadline ?? this.deadline,
      rrule: rrule ?? this.rrule,
      exdates: exdates ?? this.exdates,
      reminderOffsets: reminderOffsets ?? this.reminderOffsets,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : deletedAt ?? this.deletedAt,
      version: version ?? this.version,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    if (note.isNotEmpty) 'note': note,
    if (location.isNotEmpty) 'location': location,
    if (date != null) 'date': dateKey,
    if (startMinute != null) 'start': startMinute,
    if (endMinute != null) 'end': endMinute,
    if (allDay) 'allDay': true,
    if (done) 'done': true,
    if (courseKey.isNotEmpty) 'courseKey': courseKey,
    if (courseTitle.isNotEmpty) 'courseTitle': courseTitle,
    'createdAt': createdAt.millisecondsSinceEpoch,
    if (completedAt != null) 'completedAt': completedAt!.millisecondsSinceEpoch,
    if (deadline != null) 'deadline': deadlineKey,
    if (rrule != null && rrule!.isNotEmpty) 'rrule': rrule,
    if (exdates.isNotEmpty) 'exdates': exdates,
    if (reminderOffsets.isNotEmpty) 'reminders': reminderOffsets,
    if (updatedAt != null) 'updatedAt': updatedAt!.millisecondsSinceEpoch,
    if (deletedAt != null) 'deletedAt': deletedAt!.millisecondsSinceEpoch,
    if (version != 1) 'version': version,
  };

  /// 解析一条存档记录。字段缺失或非法时返回 null，由调用方跳过该条，
  /// 不让一条坏数据拖垮整个列表。
  static AgendaEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = (json['id']?.toString() ?? '').trim();
    final title = (json['title']?.toString() ?? '').trim();
    if (id.isEmpty || title.isEmpty) return null;
    final kind = AgendaEntryKind.values.firstWhere(
      (value) => value.name == json['kind']?.toString(),
      orElse: () => AgendaEntryKind.event,
    );
    final start = _readMinute(json['start'], max: 24 * 60 - 1);
    final end = _readMinute(json['end'], max: 48 * 60);
    final created = _readEpoch(json['createdAt']);
    if (created == null) return null;
    final completed = _readEpoch(json['completedAt']);
    final date = parseDateKey(json['date']?.toString());
    // 日程必须有日期，否则它既不在时间轴上也不在待办清单里，永远看不到。
    if (kind == AgendaEntryKind.event && date == null) return null;
    return AgendaEntry(
      id: id,
      kind: kind,
      title: title,
      note: json['note']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      date: date,
      startMinute: start,
      endMinute: kind == AgendaEntryKind.todo ? null : end,
      allDay: json['allDay'] == true,
      done: json['done'] == true,
      courseKey: json['courseKey']?.toString() ?? '',
      courseTitle: json['courseTitle']?.toString() ?? '',
      createdAt: created,
      completedAt: completed,
      deadline: parseDateKey(json['deadline']?.toString()),
      rrule: (json['rrule']?.toString().trim().isEmpty ?? true)
          ? null
          : json['rrule'].toString().trim(),
      exdates: _readDateKeys(json['exdates']),
      reminderOffsets: readReminderOffsets(json['reminders']),
      updatedAt: _readEpoch(json['updatedAt']),
      deletedAt: _readEpoch(json['deletedAt']),
      version: _readVersion(json['version']),
    );
  }

  /// 解码重复规则的例外日期列表（存储里是 JSON 数组文本）。
  static List<String> decodeDateKeys(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return const [];
    try {
      return _readDateKeys(jsonDecode(text));
    } catch (_) {
      return const [];
    }
  }

  /// 编码例外日期列表；空列表返回 `[]`，与存档默认值一致。
  static String encodeDateKeys(List<String> keys) {
    if (keys.isEmpty) return '[]';
    return jsonEncode(keys);
  }

  static List<String> _readDateKeys(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (parseDateKey(item?.toString()) != null) item.toString(),
    ];
  }

  /// 允许的提醒提前量（分钟）。0 为准点，1440 为提前一天。
  static const List<int> allowedReminderOffsets = [0, 5, 15, 30, 60, 1440];

  /// 解析并过滤提醒提前量：只保留白名单内的值，去重后升序。
  static List<int> readReminderOffsets(Object? raw) {
    if (raw is! List) return const [];
    final values = <int>{};
    for (final item in raw) {
      final value = item is num ? item.toInt() : int.tryParse('$item');
      if (value == null) continue;
      if (!allowedReminderOffsets.contains(value)) continue;
      values.add(value);
    }
    final sorted = values.toList()..sort();
    return sorted;
  }

  static int _readVersion(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    if (value == null || value < 1) return 1;
    return value;
  }

  static int? _readMinute(Object? raw, {int max = 24 * 60}) {
    final value = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    if (value == null || value < 0 || value > max) return null;
    return value;
  }

  static DateTime? _readEpoch(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    if (value == null || value <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(value);
  }

  /// `yyyy-MM-dd`。
  static String formatDateKey(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '${value.year}-$month-$day';
  }

  /// 解析 `yyyy-MM-dd`；格式不对返回 null。
  static DateTime? parseDateKey(String? raw) {
    final text = raw?.trim() ?? '';
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    final result = DateTime(year, month, day);
    // DateTime 会把 2026-02-31 进位到 3 月，这种值不能当成合法日期。
    if (result.month != month || result.day != day) return null;
    return result;
  }

  /// 距零点分钟数格式化为 `HH:mm`。
  static String formatMinute(int minute) {
    final normalized = minute.clamp(0, 24 * 60);
    if (normalized == 24 * 60) return '24:00';
    final hour = normalized ~/ 60;
    final rest = normalized % 60;
    return '${hour.toString().padLeft(2, '0')}:'
        '${rest.toString().padLeft(2, '0')}';
  }

  /// 两个日期是否同一天。
  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// 去掉时刻，只留年月日。
  static DateTime dayOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  /// 编码整个列表；空列表返回空串，调用方据此决定是否落盘。
  static String encodeAll(List<AgendaEntry> entries) {
    if (entries.isEmpty) return '';
    return jsonEncode([for (final entry in entries) entry.toJson()]);
  }

  /// 解码存档；任何异常都退化成空列表，不向界面抛错。
  static List<AgendaEntry> decodeAll(String? raw) =>
      decodeWithReport(raw).entries;

  /// 解码存档并给出损坏统计。迁移器要靠它区分「空存档」与「坏存档」，
  /// 后者不能当成空数据直接丢弃。
  static AgendaDecodeReport decodeWithReport(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) {
      return const AgendaDecodeReport(entries: [], corrupt: false);
    }
    try {
      final payload = jsonDecode(text);
      if (payload is! List) {
        return const AgendaDecodeReport(entries: [], corrupt: true);
      }
      final entries = <AgendaEntry>[];
      var invalid = 0;
      for (final item in payload) {
        final entry = AgendaEntry.fromJson(item);
        if (entry == null) {
          invalid++;
        } else {
          entries.add(entry);
        }
      }
      entries.sort(compareEntries);
      return AgendaDecodeReport(
        entries: entries,
        corrupt: false,
        invalid: invalid,
        total: payload.length,
      );
    } catch (_) {
      return const AgendaDecodeReport(entries: [], corrupt: true);
    }
  }

  /// 列表排序：有日期的在前，日期升序；同一天里无时刻的在前，再按开始时刻；
  /// 时刻相同按创建时间。
  static int compareEntries(AgendaEntry left, AgendaEntry right) {
    final leftDate = left.date;
    final rightDate = right.date;
    if (leftDate == null && rightDate != null) return 1;
    if (leftDate != null && rightDate == null) return -1;
    if (leftDate != null && rightDate != null) {
      final byDate = leftDate.compareTo(rightDate);
      if (byDate != 0) return byDate;
    }
    final leftMinute = left.startMinute;
    final rightMinute = right.startMinute;
    if (leftMinute == null && rightMinute != null) return -1;
    if (leftMinute != null && rightMinute == null) return 1;
    if (leftMinute != null && rightMinute != null) {
      final byMinute = leftMinute.compareTo(rightMinute);
      if (byMinute != 0) return byMinute;
    }
    return left.createdAt.compareTo(right.createdAt);
  }
}

/// 一次存档解码的结果。
///
/// [corrupt] 表示整份文本不是合法 JSON 数组；[invalid] 是数组里解析失败的
/// 单条数量。两者都为 0 才是「干净的空存档」。
class AgendaDecodeReport {
  const AgendaDecodeReport({
    required this.entries,
    required this.corrupt,
    this.invalid = 0,
    this.total = 0,
  });

  final List<AgendaEntry> entries;
  final bool corrupt;
  final int invalid;
  final int total;

  bool get isEmpty => entries.isEmpty && !corrupt && invalid == 0;
}
