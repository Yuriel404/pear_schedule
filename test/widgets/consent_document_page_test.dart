import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/views/consent_document_page.dart';

void main() {
  testWidgets('免责声明是路由页：必须读到底后才能同意，并返回不再提醒状态', (tester) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late Future<ConsentDocumentResult?> result;
    await tester.pumpWidget(
      _host((context) {
        result = showConsentDocumentPage(
          context,
          title: '测试功能免责声明',
          subtitle: '请完整阅读后继续',
          content: _longDisclaimer,
          allowDontRemind: true,
          dontRemindDescription: '下次进入直接使用',
        );
      }),
    );

    await tester.tap(find.text('打开声明'));
    await tester.pumpAndSettle();

    // 页面形态：有导航栏（含关闭按钮），不再是全屏弹窗。
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.text('免责声明'), findsOneWidget);
    expect(find.text('测试功能免责声明'), findsOneWidget);
    expect(find.text('请向下滑动并阅读完整内容'), findsOneWidget);
    expect(_acceptButton(tester).onPressed, isNull);

    await tester.scrollUntilVisible(
      find.textContaining('结尾标记'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(find.text('已阅读完整内容'), findsOneWidget);
    expect(_acceptButton(tester).onPressed, isNotNull);

    await tester.tap(find.text('不再提醒'));
    await tester.pump();
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    final value = await result;
    expect(value?.accepted, isTrue);
    expect(value?.dontRemind, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('指定 acceptWait 后无需滚动，等待结束才解锁', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ConsentDocumentPage(
          title: '测试声明',
          content: _longDisclaimer,
          acceptWait: const Duration(seconds: 3),
        ),
      ),
    );

    expect(find.text('3 秒后可继续'), findsOneWidget);
    expect(_acceptButton(tester).onPressed, isNull);

    // 倒计时属于整页的阅读状态：显示在页面顶部，不贴在同意按钮上方。
    final countdownRect = tester.getRect(find.text('3 秒后可继续'));
    final acceptRect = tester.getRect(
      find.widgetWithText(FilledButton, '同意并继续'),
    );
    expect(countdownRect.bottom, lessThan(acceptRect.top - 80));
    expect(find.text('请向下滑动并阅读完整内容'), findsNothing);

    await tester.pump(const Duration(milliseconds: 2999));
    expect(find.text('1 秒后可继续'), findsOneWidget);
    expect(_acceptButton(tester).onPressed, isNull, reason: '等待未满 3 秒时仍禁用');

    await tester.pump(const Duration(milliseconds: 1));
    expect(
      _acceptButton(tester).onPressed,
      isNotNull,
      reason: '等待满 3 秒即解锁，无需滚动到底',
    );
    expect(find.textContaining('秒后可继续'), findsNothing);
  });

  testWidgets('不同意时返回拒绝结果', (tester) async {
    late Future<ConsentDocumentResult?> result;
    await tester.pumpWidget(
      _host((context) {
        result = showConsentDocumentPage(
          context,
          title: '测试声明',
          content: '正文',
          declineLabel: '暂不使用',
        );
      }),
    );

    await tester.tap(find.text('打开声明'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('暂不使用'));
    await tester.pumpAndSettle();

    final value = await result;
    expect(value?.accepted, isFalse);
    expect(value?.dontRemind, isFalse);
  });

  testWidgets('关闭按钮等价于不同意，返回 null', (tester) async {
    late Future<ConsentDocumentResult?> result;
    await tester.pumpWidget(
      _host((context) {
        result = showConsentDocumentPage(context, title: '测试声明', content: '正文');
      }),
    );

    await tester.tap(find.text('打开声明'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(await result, isNull);
    expect(find.byType(AppBar), findsNothing);
  });
}

Widget _host(void Function(BuildContext context) onOpen) {
  return MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => onOpen(context),
            child: const Text('打开声明'),
          ),
        ),
      ),
    ),
  );
}

FilledButton _acceptButton(WidgetTester tester) {
  return tester.widget<FilledButton>(
    find.widgetWithText(FilledButton, '同意并继续'),
  );
}

final String _longDisclaimer = [
  '版本：v1.0\n生效日期：2026年11月4日',
  '一、非官方性质',
  for (var index = 0; index < 18; index++)
    '第 $index 段说明。本功能仅用于辅助查看学校系统数据，'
        '涉及重要事项时请以学校官方记录为准。',
  '结尾标记：已经完整阅读。',
].join('\n\n');
