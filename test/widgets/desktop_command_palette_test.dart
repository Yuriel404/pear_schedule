import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/desktop/desktop_command_palette.dart';

void main() {
  Future<void> openPalette(
    WidgetTester tester, {
    required void Function(String id) onInvoke,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showDesktopCommandPalette(
                  context,
                  commands: [
                    DesktopCommand(
                      id: 'apps',
                      label: '前往应用中心',
                      description: '全部校园服务与常用入口',
                      icon: Icons.apps_rounded,
                      keywords: const ['应用', '功能'],
                      shortcut: 'Ctrl 1',
                      onInvoke: () => onInvoke('apps'),
                    ),
                    DesktopCommand(
                      id: 'schedule',
                      label: '前往课表',
                      description: '查看每周课程与日程',
                      icon: Icons.calendar_view_week_rounded,
                      keywords: const ['课表', '日历', '日程'],
                      shortcut: 'Ctrl 2',
                      onInvoke: () => onInvoke('schedule'),
                    ),
                    DesktopCommand(
                      id: 'settings',
                      label: '打开设置',
                      description: '主题、通知与隐私',
                      icon: Icons.settings_outlined,
                      keywords: const ['设置', '主题', '隐私'],
                      onInvoke: () => onInvoke('settings'),
                    ),
                  ],
                ),
                child: const Text('打开命令面板'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开命令面板'));
    await tester.pumpAndSettle();
  }

  testWidgets('展示全部命令并按关键词过滤', (tester) async {
    final invoked = <String>[];
    await openPalette(tester, onInvoke: invoked.add);

    expect(find.text('前往应用中心'), findsOneWidget);
    expect(find.text('前往课表'), findsOneWidget);
    expect(find.text('打开设置'), findsOneWidget);
    expect(find.text('Ctrl 1'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '课表');
    await tester.pumpAndSettle();
    expect(find.text('前往课表'), findsOneWidget);
    expect(find.text('前往应用中心'), findsNothing);
    expect(find.text('打开设置'), findsNothing);

    // 关键词与描述都能命中同一项。
    await tester.enterText(find.byType(TextField), '隐私');
    await tester.pumpAndSettle();
    expect(find.text('打开设置'), findsOneWidget);
    expect(find.text('前往课表'), findsNothing);

    await tester.tap(find.text('打开设置'));
    await tester.pumpAndSettle();
    expect(invoked, ['settings']);
    expect(find.byType(DesktopCommandPalette), findsNothing);
  });

  testWidgets('上下键选择，回车执行当前命令', (tester) async {
    final invoked = <String>[];
    await openPalette(tester, onInvoke: invoked.add);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(invoked, ['schedule']);
    expect(find.byType(DesktopCommandPalette), findsNothing);
  });

  testWidgets('上键从第一项绕到最后一项', (tester) async {
    final invoked = <String>[];
    await openPalette(tester, onInvoke: invoked.add);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(invoked, ['settings']);
  });

  testWidgets('没有匹配项时给出空态，回车不执行', (tester) async {
    final invoked = <String>[];
    await openPalette(tester, onInvoke: invoked.add);

    await tester.enterText(find.byType(TextField), '不存在的命令');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的命令'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(invoked, isEmpty);
    expect(find.byType(DesktopCommandPalette), findsOneWidget);
  });

  testWidgets('Esc 关闭且不执行命令', (tester) async {
    final invoked = <String>[];
    await openPalette(tester, onInvoke: invoked.add);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopCommandPalette), findsNothing);
    expect(invoked, isEmpty);
  });

  testWidgets('200% 字号下保持可用且不溢出', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final invoked = <String>[];
    await openPalette(tester, onInvoke: invoked.add);
    expect(tester.takeException(), isNull);
    expect(find.text('前往课表'), findsOneWidget);
  });
}
