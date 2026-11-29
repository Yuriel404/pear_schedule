import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/models/agenda_recurrence.dart';
import 'package:njust_schedule/services/agenda_recurrence_engine.dart';

void main() {
  const engine = AgendaRecurrenceEngine();

  /// 2026-12-02 是周三。
  final wednesday = DateTime(2026, 12, 2);

  AgendaEntry series({
    String id = 'series',
    DateTime? start,
    required String rule,
    List<String> exdates = const [],
    int? startMinute,
    int? endMinute,
    AgendaEntryKind kind = AgendaEntryKind.todo,
  }) {
    return AgendaEntry(
      id: id,
      kind: kind,
      title: '实验报告',
      date: AgendaEntry.dayOnly(start ?? wednesday),
      startMinute: startMinute,
      endMinute: endMinute,
      rrule: rule,
      exdates: exdates,
      createdAt: DateTime(2026, 11, 1),
    );
  }

  List<String> dateKeys(List<AgendaEntry> entries) => [
    for (final entry in entries) entry.dateKey,
  ];

  test('每周展开，只在区间内生成实例', () {
    final entry = series(rule: AgendaRepeat.weeklyRule(wednesday));

    final expanded = engine.expand(
      [entry],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 22),
    );

    expect(dateKeys(expanded), [
      '2026-12-02',
      '2026-12-09',
      '2026-12-16',
    ]);
    // 每个实例的 id 带日期，避免与系列本身冲突。
    expect(expanded.first.id, recurringInstanceId('series', '2026-12-02'));
  });

  test('每两周按 INTERVAL=2 展开', () {
    final entry = series(rule: AgendaRepeat.biweeklyRule(wednesday));

    final expanded = engine.expand(
      [entry],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 31),
    );

    expect(dateKeys(expanded), [
      '2026-12-02',
      '2026-12-16',
      '2026-12-30',
    ]);
  });

  test('工作日规则跳过周末', () {
    final entry = series(
      rule: AgendaRepeat.weekdaysRule,
      start: DateTime(2026, 12, 3),
    );

    final expanded = engine.expand(
      [entry],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 8),
    );

    expect(dateKeys(expanded), [
      '2026-12-03',
      '2026-12-04',
      '2026-12-07',
      '2026-12-08',
    ]);
  });

  test('每月 31 日的规则跳过没有 31 日的月份', () {
    final entry = series(
      rule: AgendaRepeat.monthlyRule(DateTime(2027, 1, 31)),
      start: DateTime(2027, 1, 31),
    );

    final expanded = engine.expand(
      [entry],
      from: DateTime(2027, 1, 1),
      to: DateTime(2027, 5, 31),
    );

    // 2 月、4 月没有 31 日，被 RFC 5545 的规则自然跳过。
    expect(dateKeys(expanded), ['2027-01-31', '2027-03-31', '2027-05-31']);
  });

  test('exdates 里的日期不生成实例', () {
    final entry = series(
      rule: AgendaRepeat.weeklyRule(wednesday),
      exdates: const ['2026-12-09'],
    );

    final expanded = engine.expand(
      [entry],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 16),
    );

    expect(dateKeys(expanded), ['2026-12-02', '2026-12-16']);
  });

  test('单次覆写只影响那一天', () {
    final entry = series(
      rule: AgendaRepeat.weeklyRule(wednesday),
      startMinute: 14 * 60,
      endMinute: 15 * 60,
      kind: AgendaEntryKind.event,
    );
    final override = AgendaRecurrenceOverride(
      entryId: 'series',
      instanceDateKey: '2026-12-09',
      title: '改过的标题',
      startMinute: 16 * 60,
      updatedAt: DateTime(2026, 12, 1),
    );

    final expanded = engine.expand(
      [entry],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 16),
      overrides: {
        'series': {'2026-12-09': override},
      },
    );

    expect(expanded.length, 3);
    final changed = expanded.firstWhere(
      (item) => item.dateKey == '2026-12-09',
    );
    expect(changed.title, '改过的标题');
    expect(changed.startMinute, 16 * 60);
    // 覆写没提到的字段仍沿用系列定义。
    expect(changed.endMinute, 15 * 60);

    final untouched = expanded.firstWhere(
      (item) => item.dateKey == '2026-12-02',
    );
    expect(untouched.title, '实验报告');
  });

  test('单次取消后这一天不再出现', () {
    final entry = series(rule: AgendaRepeat.weeklyRule(wednesday));
    final override = AgendaRecurrenceOverride(
      entryId: 'series',
      instanceDateKey: '2026-12-09',
      cancelled: true,
      updatedAt: DateTime(2026, 12, 1),
    );

    final expanded = engine.expand(
      [entry],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 16),
      overrides: {
        'series': {'2026-12-09': override},
      },
    );

    expect(dateKeys(expanded), ['2026-12-02', '2026-12-16']);
  });

  test('跨零点的重复日程：前一天生成带次日结束时刻的实例', () {
    final entry = series(
      rule: AgendaRepeat.weeklyRule(wednesday),
      startMinute: 22 * 60 + 30,
      endMinute: 25 * 60,
      kind: AgendaEntryKind.event,
    );

    // 当天视图查 12-02：实例带 crossesMidnight。
    final sameDay = engine.expand(
      [entry],
      from: DateTime(2026, 12, 2),
      to: DateTime(2026, 12, 2),
    );
    expect(sameDay.single.crossesMidnight, isTrue);
    expect(sameDay.single.timeLabel, '22:30-次日 01:00');

    // 次日视图靠「前一天的隔夜条目」承接那一段，所以前一天必须查得到它。
    final previousDay = engine.expand(
      [entry],
      from: DateTime(2026, 12, 2),
      to: DateTime(2026, 12, 2),
    );
    expect(previousDay.single.nextDayEndMinute, 60);
  });

  test('完成后写入覆写：实例保留且标记完成，撤销后恢复', () {
    final entry = series(
      rule: AgendaRepeat.weeklyRule(wednesday),
      startMinute: 20 * 60,
    );
    final doneOverride = AgendaRecurrenceOverride(
      entryId: 'series',
      instanceDateKey: '2026-12-02',
      done: true,
      completedAt: DateTime(2026, 12, 2, 20, 5),
      updatedAt: DateTime(2026, 12, 2, 20, 5),
    );

    final afterDone = engine.expand(
      [entry],
      from: DateTime(2026, 12, 2),
      to: DateTime(2026, 12, 9),
      overrides: {
        'series': {'2026-12-02': doneOverride},
      },
    );

    expect(afterDone.first.done, isTrue);
    expect(afterDone.first.completedAt, isNotNull);
    // 下一次照常生成，不需要额外插一条重复记录。
    expect(dateKeys(afterDone), ['2026-12-02', '2026-12-09']);
    expect(afterDone.last.done, isFalse);
  });

  test('截断后不再生成分界日之后的实例', () {
    final entry = series(rule: AgendaRepeat.weeklyRule(wednesday));
    final truncated = engine.truncateBefore(
      entry.rrule!,
      DateTime(2026, 12, 16),
    );

    expect(truncated, isNotNull);
    final expanded = engine.expand(
      [entry.copyWith(rrule: truncated)],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 31),
    );

    // UNTIL 是 12-15（分界日的前一天），因此 12-16 及以后都不再出现。
    expect(dateKeys(expanded), ['2026-12-02', '2026-12-09']);
  });

  test('不可解析的规则退化成只出现一次', () {
    final entry = series(rule: '这不是规则');

    final expanded = engine.expand(
      [entry],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 31),
    );

    expect(dateKeys(expanded), ['2026-12-02']);
  });

  test('非重复条目原样返回，软删除的跳过', () {
    final plain = AgendaEntry(
      id: 'plain',
      kind: AgendaEntryKind.event,
      title: '开会',
      date: DateTime(2026, 12, 3),
      createdAt: DateTime(2026, 11, 1),
    );
    final deleted = plain.copyWith(
      id: 'deleted',
      deletedAt: DateTime(2026, 11, 2),
    );

    final expanded = engine.expand(
      [plain, deleted],
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 5),
    );

    expect(expanded.map((entry) => entry.id), ['plain']);
  });

  test('实例 id 可以拆回系列 id 与日期', () {
    final id = recurringInstanceId('series-1', '2026-12-02');

    expect(isRecurringInstanceId(id), isTrue);
    expect(recurringSeriesIdOf(id), 'series-1');
    expect(recurringInstanceDateKeyOf(id), '2026-12-02');
    expect(recurringSeriesIdOf('plain-id'), 'plain-id');
    expect(isRecurringInstanceId('plain-id'), isFalse);
  });

  test('预设与 RRULE 文本互为逆运算', () {
    for (final preset in AgendaRepeatPreset.values) {
      if (preset == AgendaRepeatPreset.custom ||
          preset == AgendaRepeatPreset.none) {
        continue;
      }
      final rule = AgendaRepeat.ruleOf(preset, wednesday);
      expect(rule, isNotNull);
      expect(AgendaRepeat.presetOf(rule, wednesday), preset);
    }
    expect(AgendaRepeat.presetOf(null, wednesday), AgendaRepeatPreset.none);
    expect(
      AgendaRepeat.presetOf('FREQ=YEARLY', wednesday),
      AgendaRepeatPreset.custom,
    );
  });
}
