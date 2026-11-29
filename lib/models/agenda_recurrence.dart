import 'agenda_entry.dart';

/// 重复预设。P0 只做这六种，外加一个自定义 RRULE 输入。
enum AgendaRepeatPreset {
  none,
  daily,
  weekdays,
  weekly,
  biweekly,
  monthly,
  custom,
}

/// 重复规则的文本形式与预设之间的换算。
///
/// 一律存 RFC 5545 的 RRULE 字符串，不存预设枚举：以后加预设、改文案都不会
/// 影响已经存下来的数据。
abstract final class AgendaRepeat {
  /// 工作日：周一到周五。
  static const String weekdaysRule = 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR';

  /// 每天。
  static const String dailyRule = 'FREQ=DAILY';

  /// 每周（与起始日同一个星期几）。
  static String weeklyRule(DateTime date) =>
      'FREQ=WEEKLY;BYDAY=${_byDayOf(date)}';

  /// 每两周。文案统一写「每两周」，不写「单双周」。
  static String biweeklyRule(DateTime date) =>
      'FREQ=WEEKLY;INTERVAL=2;BYDAY=${_byDayOf(date)}';

  /// 每月（与起始日同一个日号）。
  static String monthlyRule(DateTime date) =>
      'FREQ=MONTHLY;BYMONTHDAY=${date.day}';

  /// 按预设生成规则；[AgendaRepeatPreset.none] 返回 null。
  static String? ruleOf(AgendaRepeatPreset preset, DateTime date) {
    switch (preset) {
      case AgendaRepeatPreset.none:
        return null;
      case AgendaRepeatPreset.daily:
        return dailyRule;
      case AgendaRepeatPreset.weekdays:
        return weekdaysRule;
      case AgendaRepeatPreset.weekly:
        return weeklyRule(date);
      case AgendaRepeatPreset.biweekly:
        return biweeklyRule(date);
      case AgendaRepeatPreset.monthly:
        return monthlyRule(date);
      case AgendaRepeatPreset.custom:
        return null;
    }
  }

  /// 反查预设，用于编辑器回填。
  static AgendaRepeatPreset presetOf(String? rrule, DateTime date) {
    final rule = rrule?.trim().toUpperCase() ?? '';
    if (rule.isEmpty) return AgendaRepeatPreset.none;
    if (rule == dailyRule) return AgendaRepeatPreset.daily;
    if (rule == weekdaysRule) return AgendaRepeatPreset.weekdays;
    if (rule == weeklyRule(date)) return AgendaRepeatPreset.weekly;
    if (rule == biweeklyRule(date)) return AgendaRepeatPreset.biweekly;
    if (rule == monthlyRule(date)) return AgendaRepeatPreset.monthly;
    return AgendaRepeatPreset.custom;
  }

  /// 界面上的简短说明。
  static String labelOf(AgendaRepeatPreset preset) {
    switch (preset) {
      case AgendaRepeatPreset.none:
        return '不重复';
      case AgendaRepeatPreset.daily:
        return '每天';
      case AgendaRepeatPreset.weekdays:
        return '工作日';
      case AgendaRepeatPreset.weekly:
        return '每周';
      case AgendaRepeatPreset.biweekly:
        return '每两周';
      case AgendaRepeatPreset.monthly:
        return '每月';
      case AgendaRepeatPreset.custom:
        return '自定义';
    }
  }

  static const Map<int, String> _byDayNames = {
    DateTime.monday: 'MO',
    DateTime.tuesday: 'TU',
    DateTime.wednesday: 'WE',
    DateTime.thursday: 'TH',
    DateTime.friday: 'FR',
    DateTime.saturday: 'SA',
    DateTime.sunday: 'SU',
  };

  static String _byDayOf(DateTime date) => _byDayNames[date.weekday]!;
}

/// 重复系列里某一次实例的覆写。
///
/// 存「这一次跟系列定义有什么不同」：改标题、改时间、标完成、取消这一次。
/// 系列本身仍是一条记录，实例在查询时惰性展开，数据库里不会多出 N 条。
class AgendaRecurrenceOverride {
  const AgendaRecurrenceOverride({
    required this.entryId,
    required this.instanceDateKey,
    this.title,
    this.startMinute,
    this.endMinute,
    this.location,
    this.done,
    this.completedAt,
    this.cancelled = false,
    required this.updatedAt,
  });

  /// 所属系列条目的 id。
  final String entryId;

  /// 被改的那一次原本的执行日（`yyyy-MM-dd`）。
  final String instanceDateKey;

  final String? title;
  final int? startMinute;
  final int? endMinute;
  final String? location;
  final bool? done;
  final DateTime? completedAt;

  /// 这一次被取消：既不显示也不提醒。
  final bool cancelled;

  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'entryId': entryId,
    'instance': instanceDateKey,
    if (title != null) 'title': title,
    if (startMinute != null) 'start': startMinute,
    if (endMinute != null) 'end': endMinute,
    if (location != null) 'location': location,
    if (done != null) 'done': done,
    if (completedAt != null) 'completedAt': completedAt!.millisecondsSinceEpoch,
    if (cancelled) 'cancelled': true,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  static AgendaRecurrenceOverride? fromJson(Object? json) {
    if (json is! Map) return null;
    final entryId = (json['entryId']?.toString() ?? '').trim();
    final instance = AgendaEntry.parseDateKey(json['instance']?.toString());
    if (entryId.isEmpty || instance == null) return null;
    final updated = json['updatedAt'] is num
        ? (json['updatedAt'] as num).toInt()
        : int.tryParse('${json['updatedAt'] ?? ''}');
    return AgendaRecurrenceOverride(
      entryId: entryId,
      instanceDateKey: AgendaEntry.formatDateKey(instance),
      title: json['title']?.toString(),
      startMinute: _readInt(json['start']),
      endMinute: _readInt(json['end']),
      location: json['location']?.toString(),
      done: json['done'] is bool ? json['done'] as bool : null,
      completedAt: _readEpoch(json['completedAt']),
      cancelled: json['cancelled'] == true,
      updatedAt: updated == null || updated <= 0
          ? DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(updated),
    );
  }

  /// 应用覆写，得到这一次实例的实际内容。
  AgendaEntry applyTo(AgendaEntry instance) {
    return instance.copyWith(
      title: title ?? instance.title,
      startMinute: startMinute ?? instance.startMinute,
      endMinute: endMinute ?? instance.endMinute,
      location: location ?? instance.location,
      done: done ?? instance.done,
      completedAt: completedAt ?? instance.completedAt,
    );
  }

  static int? _readInt(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    return value;
  }

  static DateTime? _readEpoch(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    if (value == null || value <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
}

/// 一系列实例的合成 id：`<系列 id>@<日期键>`。
String recurringInstanceId(String seriesId, String dateKey) =>
    '$seriesId@$dateKey';

/// 从实例 id 里取回系列 id；不是实例 id 时原样返回。
String recurringSeriesIdOf(String id) {
  final index = id.lastIndexOf('@');
  if (index <= 0) return id;
  return id.substring(0, index);
}

/// 从实例 id 里取回实例日期键；不是实例 id 时返回空串。
String recurringInstanceDateKeyOf(String id) {
  final index = id.lastIndexOf('@');
  if (index <= 0 || index >= id.length - 1) return '';
  return id.substring(index + 1);
}

/// 是否是一条重复实例的合成 id。
bool isRecurringInstanceId(String id) =>
    recurringInstanceDateKeyOf(id).isNotEmpty;
