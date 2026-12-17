import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/widgets/agenda_editor_sheet.dart';

/// 编辑器里的提醒选择只在「有确定时刻」时出现：
/// 全天日程与没有截止时刻的待办算不出提醒时间，给出开关等于骗人。
void main() {
  final date = DateTime(2026, 12, 1);

  Future<void> pumpEditor(WidgetTester tester, AgendaEntry initial) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAgendaEditor(
                context,
                initial: initial,
                allowDelete: initial.id.isNotEmpty,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('编辑弹层只保留卡片内拖拽条，系统拖拽条关闭', (tester) async {
    await pumpEditor(
      tester,
      AgendaEntry(
        id: 'e-drag',
        kind: AgendaEntryKind.todo,
        title: '交作业',
        date: date,
        createdAt: DateTime(2026, 11, 1),
      ),
    );

    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.showDragHandle, isFalse);
  });

  testWidgets('有时刻的日程显示提醒选项，可多选', (tester) async {
    await pumpEditor(
      tester,
      AgendaEntry(
        id: 'e1',
        kind: AgendaEntryKind.event,
        title: '组会',
        date: date,
        startMinute: 14 * 60,
        endMinute: 15 * 60,
        createdAt: DateTime(2026, 11, 1),
      ),
    );

    expect(find.text('提醒'), findsOneWidget);
    expect(find.text('准点'), findsOneWidget);

    await tester.tap(find.text('提前 15 分钟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提前 1 小时'));
    await tester.pumpAndSettle();

    final chips = tester
        .widgetList<FilterChip>(find.byType(FilterChip))
        .where((chip) => chip.selected)
        .length;
    expect(chips, 2);
  });

  testWidgets('已设置的提醒回填为选中状态', (tester) async {
    await pumpEditor(
      tester,
      AgendaEntry(
        id: 'e2',
        kind: AgendaEntryKind.event,
        title: '实验',
        date: date,
        startMinute: 9 * 60,
        endMinute: 11 * 60,
        createdAt: DateTime(2026, 11, 1),
        reminderOffsets: const [0, 30],
      ),
    );

    final selected = tester
        .widgetList<FilterChip>(find.byType(FilterChip))
        .where((chip) => chip.selected)
        .length;
    expect(selected, 2);
  });

  testWidgets('全天日程不显示提醒选项', (tester) async {
    await pumpEditor(
      tester,
      AgendaEntry(
        id: 'e3',
        kind: AgendaEntryKind.event,
        title: '校庆',
        date: date,
        allDay: true,
        createdAt: DateTime(2026, 11, 1),
      ),
    );

    expect(find.text('提醒'), findsNothing);
  });

  testWidgets('没有截止时刻的待办不显示提醒选项', (tester) async {
    await pumpEditor(
      tester,
      AgendaEntry(
        id: 't1',
        kind: AgendaEntryKind.todo,
        title: '交报告',
        date: date,
        createdAt: DateTime(2026, 11, 1),
      ),
    );

    expect(find.text('提醒'), findsNothing);
  });

  testWidgets('有截止时刻的待办显示提醒选项', (tester) async {
    await pumpEditor(
      tester,
      AgendaEntry(
        id: 't2',
        kind: AgendaEntryKind.todo,
        title: '交报告',
        date: date,
        startMinute: 18 * 60,
        createdAt: DateTime(2026, 11, 1),
      ),
    );

    expect(find.text('提醒'), findsOneWidget);
  });
}
