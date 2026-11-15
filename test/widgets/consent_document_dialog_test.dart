import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/consent_document_dialog.dart';

void main() {
  testWidgets('免责声明必须读到底后才能同意，并返回不再提醒状态', (tester) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late Future<ConsentDocumentResult?> result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {
                  result = showConsentDocumentDialog(
                    context,
                    title: '测试功能免责声明',
                    subtitle: '请完整阅读后继续',
                    content: _longDisclaimer,
                    allowDontRemind: true,
                    dontRemindDescription: '下次进入直接使用',
                  );
                },
                child: const Text('打开声明'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开声明'));
    await tester.pumpAndSettle();

    expect(find.text('测试功能免责声明'), findsOneWidget);
    expect(find.text('请向下滑动并阅读完整内容'), findsOneWidget);
    expect(find.byIcon(Icons.policy_outlined), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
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

  testWidgets('不同意时返回拒绝结果', (tester) async {
    late Future<ConsentDocumentResult?> result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {
                  result = showConsentDocumentDialog(
                    context,
                    title: '测试声明',
                    content: '正文',
                    declineLabel: '暂不使用',
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('暂不使用'));
    await tester.pumpAndSettle();

    final value = await result;
    expect(value?.accepted, isFalse);
    expect(value?.dontRemind, isFalse);
  });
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
