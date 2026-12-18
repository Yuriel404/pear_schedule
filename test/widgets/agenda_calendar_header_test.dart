import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_view_mode.dart';
import 'package:njust_schedule/widgets/agenda_calendar_header.dart';

void main() {
  test('月份标题在同月、跨月、跨年时使用完整且不重复的写法', () {
    expect(agendaMonthLabel(DateTime(2026, 12, 7)), '2026 年 12 月');
    expect(agendaMonthLabel(DateTime(2026, 11, 30)), '2026 年 11 月 – 12 月');
    expect(
      agendaMonthLabel(DateTime(2026, 12, 28)),
      '2026 年 12 月 – 2027 年 1 月',
    );
  });

  testWidgets('月份导航把选日期、前后一天和回到今天分开响应', (tester) async {
    var previous = 0;
    var next = 0;
    var today = 0;
    var pick = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AgendaMonthNavigation(
              label: '2026 年 12 月',
              isToday: false,
              onPreviousDay: () => previous += 1,
              onNextDay: () => next += 1,
              onToday: () => today += 1,
              onPickDate: () => pick += 1,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('agenda-month-picker')));
    await tester.tap(find.byKey(const ValueKey('agenda-previous-day')));
    await tester.tap(find.byKey(const ValueKey('agenda-next-day')));
    await tester.tap(find.byKey(const ValueKey('agenda-today')));
    await tester.pump();

    expect(pick, 1);
    expect(previous, 1);
    expect(next, 1);
    expect(today, 1);
  });

  testWidgets('已在今天时不再渲染可点的回到今天按钮', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaMonthNavigation(
            label: '2026 年 12 月',
            isToday: true,
            onPreviousDay: () {},
            onNextDay: () {},
            onToday: () {},
            onPickDate: () {},
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('agenda-today')), findsNothing);
    expect(find.text('今天'), findsOneWidget);
  });

  testWidgets('视图切换三段等宽，周入口单独回调且不改变选中态', (tester) async {
    final changes = <AgendaViewMode>[];
    var openedWeek = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaViewModeSwitch(
            value: AgendaViewMode.timeline,
            onChanged: changes.add,
            onOpenWeek: () => openedWeek += 1,
          ),
        ),
      ),
    );

    final keys = [
      'agenda-mode-timeline',
      'agenda-mode-month',
      'agenda-mode-grouped',
    ];
    final width = tester.getSize(find.byKey(ValueKey(keys.first))).width;
    for (final key in keys) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
      expect(tester.getSize(find.byKey(ValueKey(key))).width, width);
    }
    expect(find.byKey(const ValueKey('agenda-open-week')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('agenda-open-week')));
    await tester.pump();
    expect(openedWeek, 1);
    expect(changes, isEmpty);

    await tester.tap(find.byKey(const ValueKey('agenda-mode-timeline')));
    await tester.pump();
    expect(changes, isEmpty);

    await tester.tap(find.byKey(const ValueKey('agenda-mode-grouped')));
    await tester.pump();
    expect(changes, [AgendaViewMode.grouped]);
  });

  testWidgets('周条选择具体日期，并用读屏标签说明负载条数', (tester) async {
    final selected = <DateTime>[];
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AgendaWeekStrip(
              weekStart: DateTime(2026, 11, 30),
              selectedDate: DateTime(2026, 11, 30),
              today: DateTime(2026, 12, 2),
              activeCounts: const [0, 1, 2, 0, 0, 0, 0],
              onSelectDate: selected.add,
            ),
          ),
        ),
      ),
    );

    expect(
      find.bySemanticsLabel(RegExp('12 月 2 日 周三，今天，2 项安排')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('agenda-day-2026-12-03')));
    await tester.pump();
    expect(selected, [DateTime(2026, 12, 3)]);
    semantics.dispose();
  });
}
