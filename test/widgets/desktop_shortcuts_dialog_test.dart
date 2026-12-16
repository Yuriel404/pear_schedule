import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/desktop/desktop_shortcuts_dialog.dart';

void main() {
  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showDesktopShortcutsDialog(context),
                child: const Text('打开快捷键'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开快捷键'));
    await tester.pumpAndSettle();
  }

  testWidgets('列出已实现的快捷键，点知道了关闭', (tester) async {
    await openDialog(tester);

    expect(find.text('键盘快捷键'), findsOneWidget);
    expect(find.text('Ctrl / Cmd + K'), findsOneWidget);
    expect(find.textContaining('打开命令面板'), findsOneWidget);
    expect(find.text('右键课程卡片'), findsOneWidget);
    expect(find.textContaining('Esc'), findsOneWidget);

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('键盘快捷键'), findsNothing);
  });

  testWidgets('200% 字号下弹窗仍可滚动且不溢出', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await openDialog(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('键盘快捷键'), findsOneWidget);
  });
}
