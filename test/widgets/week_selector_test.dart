import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/week_selector.dart';

void main() {
  Future<void> pumpSelector(
    WidgetTester tester, {
    int value = 10,
    int? currentWeek = 10,
    ValueChanged<int>? onChanged,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              value: value,
              minWeek: 1,
              maxWeek: 25,
              currentWeek: currentWeek,
              onChanged: onChanged ?? (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('顶部只显示选中的周次，不常驻横向滚动条', (tester) async {
    await pumpSelector(tester);

    expect(find.text('第 10 周'), findsOneWidget);
    expect(find.text('本周'), findsOneWidget);
    expect(find.byKey(const ValueKey('week-strip')), findsNothing);
    expect(find.byKey(const ValueKey('week-option-11')), findsNothing);
  });

  testWidgets('点击后弹出横向周次条，当前周标记完整可见且选中周居中', (tester) async {
    await pumpSelector(tester, value: 10);

    await tester.tap(find.text('第 10 周'));
    await tester.pumpAndSettle();

    final strip = find.byKey(const ValueKey('week-strip'));
    final current = find.text('本周').hitTestable();
    expect(strip, findsOneWidget);
    expect(current, findsOneWidget);
    expect(find.byKey(const ValueKey('week-option-10')), findsOneWidget);
    expect(find.text('第 10 周').hitTestable(), findsOneWidget); // 弹层内选中的那一项

    final stripRect = tester.getRect(strip);
    final currentRect = tester.getRect(current);
    expect(currentRect.left, greaterThanOrEqualTo(stripRect.left));
    expect(currentRect.right, lessThanOrEqualTo(stripRect.right));
  });

  testWidgets('弹层内左右滑动浏览附近周次，点击周次后回调并关闭', (tester) async {
    int? selected;
    await pumpSelector(tester, onChanged: (week) => selected = week);

    await tester.tap(find.text('第 10 周'));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('week-strip')),
      const Offset(-180, 0),
    );
    await tester.pumpAndSettle();

    final target = find.text('第 14 周').hitTestable();
    expect(target, findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();

    expect(selected, 14);
    expect(find.byKey(const ValueKey('week-strip')), findsNothing);
  });

  testWidgets('非本周的选中项在顶部与弹层显示非本周', (tester) async {
    await pumpSelector(tester, value: 12, currentWeek: 10);

    expect(find.text('第 12 周'), findsOneWidget);
    expect(find.text('非本周'), findsOneWidget);

    await tester.tap(find.text('第 12 周'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('week-strip')), findsOneWidget);
    expect(find.text('非本周').hitTestable(), findsOneWidget);
  });

  testWidgets('弹层内回到本周直接返回当前周', (tester) async {
    int? selected;
    await pumpSelector(
      tester,
      value: 12,
      currentWeek: 10,
      onChanged: (week) => selected = week,
    );

    await tester.tap(find.text('第 12 周'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('回到本周'));
    await tester.pumpAndSettle();

    expect(selected, 10);
    expect(find.byKey(const ValueKey('week-strip')), findsNothing);
  });
}
