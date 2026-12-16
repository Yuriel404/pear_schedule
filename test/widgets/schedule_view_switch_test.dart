import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/schedule_view_switch.dart';

void main() {
  Future<void> pumpSwitch(
    WidgetTester tester, {
    required ScheduleViewMode value,
    required ValueChanged<ScheduleViewMode> onChanged,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ScheduleViewSwitch(value: value, onChanged: onChanged),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('三个视图都在，点击未选中项才回调', (tester) async {
    var current = ScheduleViewMode.week;
    final changes = <ScheduleViewMode>[];
    await pumpSwitch(
      tester,
      value: current,
      onChanged: (mode) {
        changes.add(mode);
        current = mode;
      },
    );

    expect(find.text('周'), findsOneWidget);
    expect(find.text('单日'), findsOneWidget);
    expect(find.text('整学期'), findsOneWidget);

    await tester.tap(find.text('周'));
    expect(changes, isEmpty);

    await tester.tap(find.text('单日'));
    expect(changes, [ScheduleViewMode.day]);
    await tester.tap(find.text('整学期'));
    expect(changes, [ScheduleViewMode.day, ScheduleViewMode.semester]);
  });

  testWidgets('控件高度 32，工具条里不撑高', (tester) async {
    await pumpSwitch(tester, value: ScheduleViewMode.week, onChanged: (_) {});
    expect(tester.getSize(find.byType(ScheduleViewSwitch)).height, 32);
  });

  testWidgets('选中态带语义，读屏能分辨当前视图', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSwitch(tester, value: ScheduleViewMode.day, onChanged: (_) {});
    final semantics = tester.getSemantics(find.text('单日'));
    expect(semantics, isSemantics(isButton: true, isSelected: true));
    final label = tester.getSemantics(find.text('周'));
    expect(label, isSemantics(isButton: true, isSelected: false));
    handle.dispose();
  });
}
