import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/views/settings_search_sheet.dart';

void main() {
  const entries = [
    SettingsSearchEntry(
      label: '备份与恢复',
      description: '导出与恢复设置',
      icon: Icons.backup_rounded,
      keywords: ['备份', '恢复'],
      builder: _emptyBuilder,
    ),
    SettingsSearchEntry(
      label: '网络通道',
      description: '选择网络通道',
      icon: Icons.wifi_rounded,
      keywords: ['网络', '代理'],
      builder: _emptyBuilder,
    ),
  ];

  testWidgets('设置搜索按关键词过滤，点击返回选中项', (tester) async {
    SettingsSearchEntry? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  selected = await showSettingsSearch(context, entries);
                },
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();
    expect(find.text('搜索设置'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '备份');
    await tester.pumpAndSettle();
    expect(find.text('备份与恢复'), findsOneWidget);
    expect(find.text('网络通道'), findsNothing);

    await tester.tap(find.text('备份与恢复'));
    await tester.pumpAndSettle();
    expect(selected?.label, '备份与恢复');
  });

  testWidgets('设置搜索在 200% 字号下不溢出', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showSettingsSearch(context, entries),
                  child: const Text('打开搜索'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();
    expect(find.text('搜索设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('输入法弹起时搜索弹层整体移到键盘上方', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showSettingsSearch(context, entries),
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开搜索'));
    await tester.pumpAndSettle();

    // 360×640 逻辑像素，键盘占 300dp，键盘顶边在 y=340。
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byType(DraggableScrollableSheet)).bottom,
      lessThanOrEqualTo(340),
    );
    expect(find.text('网络通道'), findsOneWidget);
  });
}

Widget _emptyBuilder(BuildContext context) => const SizedBox.shrink();
