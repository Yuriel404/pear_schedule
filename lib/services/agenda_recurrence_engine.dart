import 'package:rrule/rrule.dart';

import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';

/// 重复规则的展开引擎。
///
/// 设计要点：**不往数据库里写无限条实例**。一个重复系列始终只有一条记录，
/// 查询某个区间时在内存里展开，再合并 `agenda_recurrence_overrides` 里的单次
/// 改动。这样存档体积只跟「新建了几件事」有关，与「重复了多少周」无关。
class AgendaRecurrenceEngine {
  const AgendaRecurrenceEngine();

  /// 把 [entries] 展开到 [from, to]（含首尾两天）。
  ///
  /// [overrides] 以「系列 id → 实例日期键 → 覆写」组织。非重复条目原样返回，
  /// 但同样只保留落在区间内的那些。
  List<AgendaEntry> expand(
    Iterable<AgendaEntry> entries, {
    required DateTime from,
    required DateTime to,
    Map<String, Map<String, AgendaRecurrenceOverride>> overrides = const {},
  }) {
    final start = AgendaEntry.dayOnly(from);
    final end = AgendaEntry.dayOnly(to);
    if (end.isBefore(start)) return const [];

    final result = <AgendaEntry>[];
    for (final entry in entries) {
      if (entry.isDeleted) continue;
      final rule = entry.rrule?.trim() ?? '';
      if (rule.isEmpty) {
        final date = entry.date;
        if (date == null) continue;
        final day = AgendaEntry.dayOnly(date);
        if (day.isBefore(start) || day.isAfter(end)) continue;
        result.add(entry);
        continue;
      }
      result.addAll(
        _expandSeries(entry, rule, start, end, overrides[entry.id] ?? const {}),
      );
    }
    result.sort(AgendaEntry.compareEntries);
    return result;
  }

  /// 展开一个系列。
  List<AgendaEntry> _expandSeries(
    AgendaEntry series,
    String rule,
    DateTime start,
    DateTime end,
    Map<String, AgendaRecurrenceOverride> overrides,
  ) {
    final anchor = series.date;
    if (anchor == null) return const [];
    final RecurrenceRule parsed;
    try {
      parsed = _parse(rule);
    } catch (_) {
      // 规则解析不了就退化成「只出现一次」，不让一条坏数据吃掉整条日程。
      final day = AgendaEntry.dayOnly(anchor);
      if (day.isBefore(start) || day.isAfter(end)) return const [];
      return [series.copyWith(id: _instanceId(series, day), date: day)];
    }

    final dtStart = DateTime.utc(anchor.year, anchor.month, anchor.day);
    final excluded = series.exdates.toSet();
    final instances = <AgendaEntry>[];
    // 区间两端各放宽一天：跨零点实例的次日切片要由前一天生成。
    // 下界不能早于系列起点，否则 rrule 包的迭代会直接断言失败。
    final widened = DateTime.utc(
      start.year,
      start.month,
      start.day,
    ).subtract(const Duration(days: 1));
    final after = widened.isBefore(dtStart) ? dtStart : widened;
    final before = DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).add(const Duration(days: 1));

    for (final instance in parsed.getInstances(
      start: dtStart,
      after: after,
      includeAfter: true,
      before: before,
      includeBefore: true,
    )) {
      final day = DateTime(instance.year, instance.month, instance.day);
      if (day.isBefore(start) || day.isAfter(end)) continue;
      final key = AgendaEntry.formatDateKey(day);
      if (excluded.contains(key)) continue;
      final override = overrides[key];
      if (override != null && override.cancelled) continue;
      final base = series.copyWith(id: _instanceId(series, day), date: day);
      instances.add(override == null ? base : override.applyTo(base));
    }
    return instances;
  }

  /// 解析 RRULE。
  ///
  /// `rrule` 包的解码器要的是完整的**内容行**（`RRULE:FREQ=WEEKLY`），而我们
  /// 存的是属性值（`FREQ=WEEKLY`）。这里统一补前缀，两种写法都接受。
  RecurrenceRule _parse(String rule) {
    final text = rule.trim().toUpperCase();
    final content = text.startsWith('RRULE:') ? text : 'RRULE:$text';
    return RecurrenceRule.fromString(content);
  }

  String _instanceId(AgendaEntry series, DateTime day) =>
      recurringInstanceId(series.id, AgendaEntry.formatDateKey(day));

  /// 判断 [entry] 在 [day] 这天是否有实例。用于「某天有没有这门课的待办」这类计数。
  bool occursOn(AgendaEntry entry, DateTime day) {
    final expanded = expand([entry], from: day, to: day);
    return expanded.isNotEmpty;
  }

  /// 把系列在 [date] 之前截断：用于「修改本次及此后」。
  ///
  /// 返回新的 RRULE（带 UNTIL）。[date] 是分界日，截断后的系列不再包含这一天，
  /// 调用方用同一天开一个新系列承接后续。
  String? truncateBefore(String rule, DateTime date) {
    final RecurrenceRule parsed;
    try {
      parsed = _parse(rule);
    } catch (_) {
      return null;
    }
    final until = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).subtract(const Duration(days: 1));
    return _withUntil(parsed, until);
  }

  String _withUntil(RecurrenceRule rule, DateTime untilDay) {
    // Frequency 的 toString 就是 RRULE 里的大写词（DAILY / WEEKLY …）。
    final buffer = StringBuffer('FREQ=${rule.frequency.toString()}');
    if (rule.interval != null && rule.interval! > 1) {
      buffer.write(';INTERVAL=${rule.interval}');
    }
    if (rule.byWeekDays.isNotEmpty) {
      final days = rule.byWeekDays
          .map((entry) => entry.toString().split('.').last)
          .join(',');
      buffer.write(';BYDAY=$days');
    }
    if (rule.byMonthDays.isNotEmpty) {
      buffer.write(';BYMONTHDAY=${rule.byMonthDays.join(',')}');
    }
    if (rule.byMonths.isNotEmpty) {
      buffer.write(';BYMONTH=${rule.byMonths.join(',')}');
    }
    buffer.write(';UNTIL=${_untilText(untilDay)}');
    return buffer.toString();
  }

  /// RFC 5545 的 UNTIL 用 UTC 紧凑格式：`20261201T235900Z`。
  String _untilText(DateTime day) {
    final buffer = StringBuffer()
      ..write(day.year.toString().padLeft(4, '0'))
      ..write(day.month.toString().padLeft(2, '0'))
      ..write(day.day.toString().padLeft(2, '0'))
      ..write('T235900Z');
    return buffer.toString();
  }
}
