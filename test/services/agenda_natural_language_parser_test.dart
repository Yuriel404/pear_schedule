import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/services/agenda_natural_language_parser.dart';

void main() {
  const parser = AgendaNaturalLanguageParser();
  // 2026-12-18 是周五。
  final now = DateTime(2026, 12, 18, 10, 0);

  AgendaQuickParseResult? parse(String input) => parser.parse(input, now: now);

  test('明天下午三点到四点开会', () {
    final result = parse('明天下午3点到4点开会')!;
    expect(result.title, '开会');
    expect(result.kind, AgendaEntryKind.event);
    expect(result.date, DateTime(2026, 12, 19));
    expect(result.startMinute, 15 * 60);
    expect(result.endMinute, 16 * 60);
    expect(result.allDay, isFalse);
    expect(result.location, '');
  });

  test('周五带显式时间段与会话后地点', () {
    final result = parse('周五 14:30-16:00 组会 @图书馆302')!;
    expect(result.title, '组会');
    expect(result.date, DateTime(2026, 12, 18));
    expect(result.startMinute, 14 * 60 + 30);
    expect(result.endMinute, 16 * 60);
    expect(result.location, '图书馆302');
  });

  test('中文数字与下周一，继承时段词', () {
    final result = parse('下周一 上午十点到十一点半 项目讨论')!;
    expect(result.title, '项目讨论');
    expect(result.date, DateTime(2026, 12, 21));
    expect(result.startMinute, 10 * 60);
    expect(result.endMinute, 11 * 60 + 30);
  });

  test('只写时间：未到则今天，已过则明天', () {
    expect(parse('下午3点开会')!.date, DateTime(2026, 12, 18));
    expect(parse('上午9点开会')!.date, DateTime(2026, 12, 19));
    expect(parse('上午9点开会')!.startMinute, 9 * 60);
  });

  test('普通周几已过时刻顺延一周', () {
    final result = parse('周五 上午9点 组会')!;
    expect(result.date, DateTime(2026, 12, 25));
    expect(result.startMinute, 9 * 60);
  });

  test('待办前缀与截止时刻', () {
    final result = parse('提醒我明天下午3点前交作业')!;
    expect(result.kind, AgendaEntryKind.todo);
    expect(result.title, contains('交作业'));
    expect(result.date, DateTime(2026, 12, 19));
    expect(result.startMinute, 15 * 60);
    expect(result.endMinute, isNull);
  });

  test('无时间的日程按全天处理，待办保持当天', () {
    final event = parse('后天 社团招新')!;
    expect(event.allDay, isTrue);
    expect(event.startMinute, isNull);
    expect(event.date, DateTime(2026, 12, 20));

    final todo = parse('待办 交实验报告')!;
    expect(todo.isTodo, isTrue);
    expect(todo.allDay, isFalse);
    expect(todo.startMinute, isNull);
    expect(todo.date, DateTime(2026, 12, 18));
  });

  test('跨年日期自动取下一次', () {
    final result = parse('1月3日 20:00 演唱会')!;
    expect(result.date, DateTime(2027, 1, 3));
    expect(result.startMinute, 20 * 60);
    expect(result.endMinute, 21 * 60);
  });

  test('「在……开会」中的地点会拆出来', () {
    final result = parse('明天下午3点在图书馆302开会')!;
    expect(result.title, '开会');
    expect(result.location, '图书馆302');
  });

  test('全天关键词、全角数字与跨零点', () {
    final allDay = parse('明天全天 校运会')!;
    expect(allDay.allDay, isTrue);
    expect(allDay.title, '校运会');

    final fullWidth = parse('１２月２０日　２０：００－２２：００　晚会')!;
    expect(fullWidth.date, DateTime(2026, 12, 20));
    expect(fullWidth.startMinute, 20 * 60);
    expect(fullWidth.endMinute, 22 * 60);
    expect(fullWidth.title, '晚会');

    final late = parse('晚上10点到12点 夜聊')!;
    expect(late.startMinute, 22 * 60);
    expect(late.endMinute, 24 * 60);
  });

  test('创建上下文可指定默认类型，显式前缀能覆盖默认类型', () {
    final todo = parser.parse(
      '明天 交作业',
      now: now,
      defaultKind: AgendaEntryKind.todo,
    )!;
    expect(todo.isTodo, isTrue);
    expect(todo.startMinute, isNull);

    final event = parser.parse(
      '日程 明天 开会',
      now: now,
      defaultKind: AgendaEntryKind.todo,
    )!;
    expect(event.kind, AgendaEntryKind.event);
    expect(event.title, '开会');
  });

  test('是否写了日期可供调用方决定是否补默认日期', () {
    final noDate = parser.parse('下午3点 开会', now: now)!;
    expect(noDate.matchedDate, isFalse);
    expect(
      noDate.withDate(DateTime(2026, 12, 22)).date,
      DateTime(2026, 12, 22),
    );

    final explicit = parser.parse('明天下午3点 开会', now: now)!;
    expect(explicit.matchedDate, isTrue);
  });

  test('空输入、没有标题或非法日期返回 null', () {
    expect(parse('   '), isNull);
    expect(parse('明天下午3点'), isNull);
    expect(parse('2月30日 开会'), isNull);
  });
}
