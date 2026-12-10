import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/dorm_energy_consent.dart';
import 'package:njust_schedule/widgets/feature_disclaimer_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 功能级免责声明门控的行为契约。
///
/// 重点是三条不能用改动破坏的性质：
/// 1. 已同意过就不再弹页；
/// 2. 用户点了同意，本次一定放行，且与写档是否成功无关（历史故障见
///    `lib/widgets/feature_disclaimer_gate.dart` 的注释与提交 `ef31482`）；
/// 3. 存档读不出来或值损坏时，声明照常展示，不能静默跳过、也不能当成已同意。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('已同意过：不再展示页面，直接放行', (tester) async {
    SharedPreferences.setMockInitialValues({_key: true});
    late Future<bool> pending;
    await tester.pumpWidget(
      _host((context) {
        pending = ensureFeatureDisclaimer(
          context,
          storageKey: _key,
          title: '测试声明',
          content: _shortBody,
        );
      }),
    );

    await tester.tap(find.text('打开门控'));
    await tester.pumpAndSettle();

    expect(await pending, isTrue);
    expect(find.text('测试声明'), findsNothing);
  });

  testWidgets('点不同意：返回 false，且不写同意标记', (tester) async {
    late Future<bool> pending;
    await tester.pumpWidget(
      _host((context) {
        pending = ensureFeatureDisclaimer(
          context,
          storageKey: _key,
          title: '测试声明',
          content: _shortBody,
        );
      }),
    );

    await tester.tap(find.text('打开门控'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不同意并退出'));
    await tester.pumpAndSettle();

    expect(await pending, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_key), isNull);
  });

  testWidgets('没有「不再提醒」选项时，同意即写入并放行（电费语义）', (tester) async {
    late Future<bool> pending;
    await tester.pumpWidget(
      _host((context) {
        pending = ensureFeatureDisclaimer(
          context,
          storageKey: _key,
          title: '测试声明',
          content: _shortBody,
        );
      }),
    );

    await tester.tap(find.text('打开门控'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(await pending, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_key), isTrue);
  });

  testWidgets('有「不再提醒」但没勾选：放行，但不写标记（下次仍会告知）', (tester) async {
    late Future<bool> pending;
    await tester.pumpWidget(
      _host((context) {
        pending = ensureFeatureDisclaimer(
          context,
          storageKey: _key,
          title: '测试声明',
          content: _shortBody,
          acceptLabel: '我已了解',
          declineLabel: '关闭',
          allowDontRemind: true,
          dontRemindDescription: '下次进入不再自动展示',
        );
      }),
    );

    await tester.tap(find.text('打开门控'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我已了解'));
    await tester.pumpAndSettle();

    expect(await pending, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_key), isNull);
  });

  testWidgets('存档值损坏（读取抛异常）：仍展示声明，确认后放行并覆盖坏值', (tester) async {
    // bool 键里存的是字符串列表：getBool 会抛类型错误，等价于「存档读不出来」。
    SharedPreferences.setMockInitialValues({
      _key: <String>['broken'],
    });
    late Future<bool> pending;
    await tester.pumpWidget(
      _host((context) {
        pending = ensureFeatureDisclaimer(
          context,
          storageKey: _key,
          title: '测试声明',
          content: _shortBody,
        );
      }),
    );

    await tester.tap(find.text('打开门控'));
    await tester.pumpAndSettle();

    // 读档失败不能让声明被跳过。
    expect(find.text('测试声明'), findsOneWidget);
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(await pending, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_key), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长正文必须读到底才能同意', (tester) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late Future<bool> pending;
    await tester.pumpWidget(
      _host((context) {
        pending = ensureFeatureDisclaimer(
          context,
          storageKey: _key,
          title: '测试声明',
          content: _longBody,
        );
      }),
    );

    await tester.tap(find.text('打开门控'));
    await tester.pumpAndSettle();

    final accept = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '同意并继续'),
    );
    expect(accept.onPressed, isNull);

    await tester.scrollUntilVisible(
      find.textContaining('结尾标记'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(await pending, isTrue);
  });

  testWidgets('电费声明沿用既有存档键，老用户不会被再问一次', (tester) async {
    // 键名是存档格式的一部分，写死字面量才能防住常量被改名。
    SharedPreferences.setMockInitialValues({
      'dorm_energy_disclaimer_accepted_v1': true,
    });
    late Future<bool> pending;
    await tester.pumpWidget(
      _host((context) {
        pending = ensureDormEnergyDisclaimer(context);
      }),
    );

    await tester.tap(find.text('打开门控'));
    await tester.pumpAndSettle();

    expect(await pending, isTrue);
    expect(find.text('授权说明'), findsNothing);
  });
}

const String _key = 'test_disclaimer_accepted_v1';

const String _shortBody = '''
本声明仅用于测试。

一、第一段

正文内容。
''';

final String _longBody = [
  '版本：测试',
  for (var i = 0; i < 30; i++) '第 $i 段正文，用于撑出滚动区域，确保必须读到底才能同意。',
  '结尾标记',
].join('\n\n');

Widget _host(void Function(BuildContext context) onOpen) {
  return MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => onOpen(context),
            child: const Text('打开门控'),
          ),
        ),
      ),
    ),
  );
}
