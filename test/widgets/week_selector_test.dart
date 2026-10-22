import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_theme.dart';
import 'package:njust_schedule/widgets/week_selector.dart';

void main() {
  Widget buildSelector({int value = 3, ValueChanged<int>? onChanged}) {
    return MaterialApp(
      theme: AppTheme.light(snackBarBehavior: SnackBarBehavior.fixed),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 240,
            child: WeekSelector(
              compact: true,
              value: value,
              minWeek: 1,
              maxWeek: 25,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('显示当前周并可从 Material 3 菜单选择其他周', (tester) async {
    int? selectedWeek;
    await tester.pumpWidget(
      buildSelector(onChanged: (week) => selectedWeek = week),
    );

    expect(find.text('第 3 周'), findsOneWidget);
    expect(find.byType(DropdownMenu<int>), findsOneWidget);

    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第 4 周').last);
    await tester.pumpAndSettle();

    expect(selectedWeek, 4);
  });

  testWidgets('禁用时不接受周次选择', (tester) async {
    await tester.pumpWidget(buildSelector());

    final dropdown = tester.widget<DropdownMenu<int>>(
      find.byType(DropdownMenu<int>),
    );
    expect(dropdown.enabled, isFalse);
    expect(dropdown.onSelected, isNull);
  });

  testWidgets('父组件更新周次时同步显示新周', (tester) async {
    var week = 3;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(snackBarBehavior: SnackBarBehavior.fixed),
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 240,
                      child: WeekSelector(
                        compact: true,
                        value: week,
                        minWeek: 1,
                        maxWeek: 25,
                        onChanged: (_) {},
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => week = 6),
                      child: const Text('切换周次'),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    expect(find.text('第 3 周'), findsOneWidget);

    await tester.tap(find.text('切换周次'));
    await tester.pumpAndSettle();

    expect(find.text('第 6 周'), findsOneWidget);
  });
}
