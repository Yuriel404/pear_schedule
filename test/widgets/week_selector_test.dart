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

  testWidgets('选中周在中间，当前周标记完整可见', (tester) async {
    await pumpSelector(tester);

    final strip = find.byKey(const ValueKey('week-strip'));
    final selected = find.text('第 10 周');
    final current = find.text('本周');
    expect(strip, findsOneWidget);
    expect(selected.hitTestable(), findsOneWidget);
    expect(current.hitTestable(), findsOneWidget);
    final stripRect = tester.getRect(strip);
    final currentRect = tester.getRect(current);
    expect(currentRect.left, greaterThanOrEqualTo(stripRect.left));
    expect(currentRect.right, lessThanOrEqualTo(stripRect.right));
  });

  testWidgets('非本周的选中项显示非本周', (tester) async {
    await pumpSelector(tester, value: 12, currentWeek: 10);

    expect(find.text('第 12 周').hitTestable(), findsOneWidget);
    expect(find.text('非本周').hitTestable(), findsOneWidget);
  });

  testWidgets('左右滑动浏览附近周次，点击周次触发切换', (tester) async {
    int? selected;
    await pumpSelector(tester, onChanged: (week) => selected = week);

    await tester.drag(
      find.byKey(const ValueKey('week-strip')),
      const Offset(-180, 0),
    );
    await tester.pumpAndSettle();

    final target = find.text('第 14 周').hitTestable();
    expect(target, findsOneWidget);
    await tester.tap(target);
    expect(selected, 14);
  });

  testWidgets('选中周变化后自动滚回可见区域', (tester) async {
    await pumpSelector(tester, value: 10);
    expect(find.text('第 20 周').hitTestable(), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WeekSelector(
              compact: true,
              value: 20,
              minWeek: 1,
              maxWeek: 25,
              currentWeek: 10,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('第 20 周').hitTestable(), findsOneWidget);
    expect(find.text('非本周').hitTestable(), findsOneWidget);
  });
}
