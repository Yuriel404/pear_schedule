import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_day_data.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/models/agenda_view_mode.dart';
import 'package:njust_schedule/widgets/agenda_month_view.dart';

AgendaEntry _event({
  required String id,
  required String title,
  required DateTime date,
  required int start,
}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.event,
    title: title,
    date: date,
    startMinute: start,
    endMinute: start + 60,
    createdAt: DateTime(2026, 11, 1),
  );
}

void main() {
  // 2026-11-18 是周三。
  final selectedDay = DateTime(2026, 11, 18);
  final nextDay = DateTime(2026, 11, 19);
  final events = [
    _event(id: 'a', title: '事件 A', date: selectedDay, start: 9 * 60),
    _event(id: 'b', title: '事件 B', date: selectedDay, start: 11 * 60),
    _event(id: 'c', title: '事件 C', date: selectedDay, start: 13 * 60),
    _event(id: 'd', title: '次日事件', date: nextDay, start: 10 * 60),
  ];

  Future<void> pumpView(
    WidgetTester tester, {
    AgendaCalendarDensity density = AgendaCalendarDensity.comfortable,
    ValueChanged<DateTime>? onSelectDate,
    VoidCallback? onOpenDayView,
    ValueChanged<AgendaEntry>? onEntryTap,
    Size size = const Size(360, 700),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: size.width,
            height: size.height,
            child: AgendaMonthView(
              selectedDate: selectedDay,
              today: selectedDay,
              density: density,
              loader: (date) => AgendaDayData(
                date: date,
                timedEntries: [
                  for (final entry in events)
                    if (AgendaEntry.isSameDay(entry.date!, date)) entry,
                ],
              ),
              showCompleted: true,
              onSelectDate: onSelectDate ?? (_) {},
              onOpenDayView: onOpenDayView ?? () {},
              onEntryTap: onEntryTap,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('舒适密度显示两条色条与 +N，紧凑密度只显示一条', (tester) async {
    await pumpView(tester);
    final cellKey = ValueKey(
      'agenda-month-day-${AgendaEntry.formatDateKey(selectedDay)}',
    );
    final comfortableCell = find.byKey(cellKey);
    expect(
      find.descendant(of: comfortableCell, matching: find.text('事件 A')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: comfortableCell, matching: find.text('事件 B')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: comfortableCell, matching: find.text('事件 C')),
      findsNothing,
    );
    expect(
      find.descendant(of: comfortableCell, matching: find.text('+1')),
      findsOneWidget,
    );

    await pumpView(tester, density: AgendaCalendarDensity.compact);
    final compactCell = find.byKey(cellKey);
    expect(
      find.descendant(of: compactCell, matching: find.text('事件 A')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: compactCell, matching: find.text('事件 B')),
      findsNothing,
    );
    expect(
      find.descendant(of: compactCell, matching: find.text('+2')),
      findsOneWidget,
    );
  });

  testWidgets('点日期格更新选中日，打开时间轴与点条目都有回调', (tester) async {
    final selected = <DateTime>[];
    var openedDay = 0;
    AgendaEntry? tapped;
    await pumpView(
      tester,
      onSelectDate: selected.add,
      onOpenDayView: () => openedDay += 1,
      onEntryTap: (entry) => tapped = entry,
    );

    await tester.tap(
      find.byKey(
        ValueKey('agenda-month-day-${AgendaEntry.formatDateKey(nextDay)}'),
      ),
    );
    await tester.pump();
    expect(selected, [nextDay]);

    await tester.tap(find.byKey(const ValueKey('agenda-month-open-day')));
    await tester.pump();
    expect(openedDay, 1);

    await tester.tap(find.text('事件 A').last);
    await tester.pump();
    expect(tapped?.id, 'a');
  });

  testWidgets('左右滑动月历翻到下个月，保持同号日期', (tester) async {
    final selected = <DateTime>[];
    await pumpView(tester, onSelectDate: selected.add);

    await tester.fling(
      find.byKey(const ValueKey('agenda-month-pager')),
      const Offset(-260, 0),
      1200,
    );
    await tester.pumpAndSettle();

    expect(selected.last, DateTime(2026, 12, 18));
  });

  testWidgets('窄屏放大字体时月视图仍可布局', (tester) async {
    await pumpView(tester, size: const Size(320, 640), textScale: 2.0);

    expect(find.byKey(const ValueKey('agenda-month-pager')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
