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

  testWidgets('极简主标题样式显示下拉箭头，不附带本周状态行', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              prominent: true,
              value: 10,
              currentWeek: 10,
              onTap: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('第 10 周'), findsOneWidget);
    expect(find.text('本周'), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
  });

  testWidgets('非本周且提供回调时在「非本周」旁显示「回本周」按钮', (tester) async {
    var back = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              value: 12,
              currentWeek: 10,
              onTap: () {},
              onBackToCurrent: () => back++,
            ),
          ),
        ),
      ),
    );

    expect(find.text('非本周'), findsOneWidget);
    expect(find.text('回本周'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('week-selector-back-to-current')));
    expect(back, 1);
  });

  testWidgets('本周时不显示「回本周」按钮，未传回调时不显示', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              value: 10,
              currentWeek: 10,
              onTap: () {},
              onBackToCurrent: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('回本周'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              value: 12,
              currentWeek: 10,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('非本周'), findsOneWidget);
    expect(find.text('回本周'), findsNothing);
  });

  testWidgets('极简主标题的非本周同样显示「回本周」按钮', (tester) async {
    var back = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              prominent: true,
              value: 12,
              currentWeek: 10,
              onTap: () {},
              onBackToCurrent: () => back++,
            ),
          ),
        ),
      ),
    );

    expect(find.text('回本周'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('week-selector-back-to-current')));
    expect(back, 1);
  });

  testWidgets('每页显示五个周次，左右滑动按整组吸附切换', (tester) async {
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

    // 选中第 10 周时落在第二组，这一页只展示 6–10 五个周次。
    for (var week = 6; week <= 10; week++) {
      expect(
        find.byKey(ValueKey('week-picker-week-$week')).hitTestable(),
        findsOneWidget,
      );
    }
    expect(
      find.byKey(const ValueKey('week-picker-week-5')).hitTestable(),
      findsNothing,
    );

    final pageView = find.descendant(
      of: panel,
      matching: find.byType(PageView),
    );
    final pageWidth = tester.getSize(pageView).width;
    await tester.drag(pageView, Offset(-pageWidth * 0.75, 0));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();

    // 滑动一次直接翻过一整组五周，浏览分组不等于选中周次。
    expect(selected, isNull);
    for (var week = 11; week <= 15; week++) {
      expect(
        find.byKey(ValueKey('week-picker-week-$week')).hitTestable(),
        findsOneWidget,
      );
    }
    final controller = tester.widget<PageView>(pageView).controller!;
    expect(controller.page, closeTo(2, 0.01));
  });

  testWidgets('点击其他周次选中该周，是否收起由外层决定', (tester) async {
    int? selected;
    var closed = false;
    await pumpPanel(
      tester,
      onSelected: (week) => selected = week,
      onClose: () => closed = true,
    );

    await tester.tap(find.byKey(const ValueKey('week-picker-week-9')));
    await tester.pumpAndSettle();

    expect(selected, 9);
    expect(closed, isFalse);
    expect(find.text('本周').hitTestable(), findsOneWidget);
    expect(find.text('非本周').hitTestable(), findsOneWidget);
  });

  testWidgets('再次点击已选中的周次请求关闭', (tester) async {
    var closed = false;
    await pumpPanel(tester, onClose: () => closed = true);

    await tester.tap(find.byKey(const ValueKey('week-picker-week-10')));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  testWidgets('非本周的选中项显示非本周', (tester) async {
    await pumpPanel(tester, initialWeek: 12, currentWeek: 10);

    expect(find.text('第 12 周').hitTestable(), findsOneWidget);
    expect(find.text('非本周').hitTestable(), findsOneWidget);
  });
}
