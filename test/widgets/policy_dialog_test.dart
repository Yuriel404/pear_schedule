import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/data_collection_consent.dart';

void main() {
  testWidgets('勾选协议后点「同意并继续」返回 agreedWithoutData', (tester) async {
    PolicyDecision? decision;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              decision = await showPolicyDialog(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('使用协议与隐私政策'), findsOneWidget);

    // 未勾选时按钮禁用：点它应该什么也不发生。
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(decision, isNull, reason: '未勾选协议时不应该能关闭弹窗');

    // 勾选「我已阅读并接受」。
    await tester.tap(find.text('我已阅读并接受《使用协议与隐私政策》'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.agreedWithoutData);
  });

  testWidgets('两个都勾选返回 agreedWithData', (tester) async {
    PolicyDecision? decision;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              decision = await showPolicyDialog(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我已阅读并接受《使用协议与隐私政策》'));
    await tester.tap(find.text('参加用户体验改进计划'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.agreedWithData);
  });

  testWidgets('点「不同意并退出」返回 declined', (tester) async {
    PolicyDecision? decision;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              decision = await showPolicyDialog(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('不同意并退出'));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.declined);
  });

  testWidgets('小屏 + 200% 字号下仍能勾选并同意', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    PolicyDecision? decision;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                decision = await showPolicyDialog(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('我已阅读并接受《使用协议与隐私政策》'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.agreedWithoutData);
  });
}
