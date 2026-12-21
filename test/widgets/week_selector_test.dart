import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/week_selector.dart';

void main() {
  Future<void> pumpPanel(
    WidgetTester tester, {
    int initialWeek = 10,
    int? currentWeek = 10,
    ValueChanged<int>? onSelected,
    VoidCallback? onClose,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 350,
              child: WeekPickerPanel(
                initialWeek: initialWeek,
                currentWeek: currentWeek,
                minWeek: 1,
                maxWeek: 25,
                onSelected: onSelected ?? (_) {},
                onClose: onClose,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('顶部只显示选中的周次，点击触发打开', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              value: 10,
              currentWeek: 10,
              expanded: false,
              onTap: () => opened = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('第 10 周'), findsOneWidget);
    expect(find.text('本周'), findsOneWidget);
    expect(find.byKey(const ValueKey('week-picker-panel')), findsNothing);

    await tester.tap(find.text('第 10 周'));
    expect(opened, isTrue);
  });

  testWidgets('弹出横向周次条，用分页滑动带动画地切换附近周次', (tester) async {
    int? selected;
    await pumpPanel(tester, onSelected: (week) => selected = week);

    final panel = find.byKey(const ValueKey('week-picker-panel'));
    expect(panel, findsOneWidget);
    expect(find.text('本周').hitTestable(), findsOneWidget);
    // 不提供翻页箭头。
    expect(find.byIcon(Icons.chevron_left), findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.byIcon(Icons.arrow_forward), findsNothing);

    final pageView = find.descendant(
      of: panel,
      matching: find.byType(PageView),
    );
    // viewportFraction=0.26：拖动略多于半页后松手，应吸附到下一周。
    final pageWidth = tester.getSize(pageView).width * 0.26;
    await tester.drag(pageView, Offset(-pageWidth * 0.75, 0));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();

    expect(selected, 11);
    final controller = tester.widget<PageView>(pageView).controller!;
    expect(controller.page, closeTo(10, 0.01));
  });

  testWidgets('点击相邻周次先动画居中，再选中该周', (tester) async {
    int? selected;
    await pumpPanel(tester, onSelected: (week) => selected = week);

    final next = find.text('第 11 周').hitTestable();
    expect(next, findsOneWidget);
    await tester.tap(next);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();

    expect(selected, 11);
  });

  testWidgets('再次点击居中的周次关闭选择条', (tester) async {
    var closed = false;
    await pumpPanel(tester, onClose: () => closed = true);

    await tester.tap(find.text('第 10 周'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  testWidgets('非本周的选中项显示非本周', (tester) async {
    await pumpPanel(tester, initialWeek: 12, currentWeek: 10);

    expect(find.text('第 12 周').hitTestable(), findsOneWidget);
    expect(find.text('非本周').hitTestable(), findsOneWidget);
  });
}
