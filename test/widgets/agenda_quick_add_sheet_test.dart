import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/widgets/agenda_quick_add_sheet.dart';

void main() {
  testWidgets('课程上下文默认创建待办，并带默认日期与关联课名', (tester) async {
    AgendaQuickAddOutcome? outcome;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                outcome = await showAgendaQuickAddSheet(
                  context,
                  now: DateTime(2026, 12, 18, 10),
                  initialKind: AgendaEntryKind.todo,
                  defaultDate: DateTime(2026, 12, 22),
                  courseTitle: '数据结构',
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda-quick-add-input')),
      '交实验报告',
    );
    await tester.pump();

    expect(find.text('创建待办'), findsOneWidget);
    expect(find.textContaining('关联课程 · 数据结构'), findsOneWidget);
    expect(find.textContaining('12 月 22 日'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda-quick-add-submit')),
    );
    await tester.tap(find.byKey(const ValueKey('agenda-quick-add-submit')));
    await tester.pumpAndSettle();

    expect(outcome?.manual, isFalse);
    final result = outcome?.result;
    expect(result, isNotNull);
    expect(result!.isTodo, isTrue);
    expect(result.title, '交实验报告');
    expect(result.date, DateTime(2026, 12, 22));
  });

  testWidgets('点手动填写返回 manual 标记，请求进入完整编辑器', (tester) async {
    AgendaQuickAddOutcome? outcome;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                outcome = await showAgendaQuickAddSheet(
                  context,
                  now: DateTime(2026, 12, 18, 10),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda-quick-add-manual')),
    );
    await tester.tap(find.byKey(const ValueKey('agenda-quick-add-manual')));
    await tester.pumpAndSettle();

    expect(outcome?.manual, isTrue);
  });
}
