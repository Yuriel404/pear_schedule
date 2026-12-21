import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/data_collection_consent.dart';

/// 启动政策页等待 3 秒后解锁「同意并继续」，不需要滚动正文。
Future<void> _waitForAccept(WidgetTester tester) async {
  final accept = find.widgetWithText(FilledButton, '同意并继续');
  if (tester.widget<FilledButton>(accept).onPressed != null) return;
  await tester.pump(policyAcceptWait);
  await tester.pumpAndSettle();
  if (tester.widget<FilledButton>(accept).onPressed == null) {
    fail('等待 ${policyAcceptWait.inSeconds} 秒后「同意并继续」仍不可用');
  }
}

void main() {
  testWidgets('等待 3 秒后点「同意并继续」返回 agreedWithoutData，无需滚动到底', (tester) async {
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

    expect(find.text('服务条款与隐私政策'), findsOneWidget);
    expect(
      find.textContaining('固化'),
      findsNothing,
      reason: '界面不解释正文来源，标题与正文本身应自明',
    );
    expect(find.byType(Dialog), findsNothing, reason: '应使用进入式路由页而不是弹窗');
    expect(find.text('3 秒后可继续'), findsOneWidget);

    // 不滚动正文：等待未满时按钮禁用，点击不会关闭页面。
    await tester.tap(find.text('同意并继续'));
    await tester.pump();
    expect(decision, isNull, reason: '未满 3 秒时不应该能关闭协议页');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2 秒后可继续'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 秒后可继续'), findsOneWidget);
    expect(_acceptButton(tester).onPressed, isNull, reason: '2 秒时仍不能同意');

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      _acceptButton(tester).onPressed,
      isNotNull,
      reason: '等待 3 秒后无需滚动即可同意',
    );
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.agreedWithoutData);
  });

  testWidgets('勾选数据收集后返回 agreedWithData', (tester) async {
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

    await _waitForAccept(tester);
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

  testWidgets('关闭协议页返回 deferred，不当作拒绝', (tester) async {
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

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.deferred);
  });

  testWidgets('小屏 + 200% 字号下仍能等待 3 秒并同意', (tester) async {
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

    expect(find.text('服务条款与隐私政策'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _waitForAccept(tester);
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.agreedWithoutData);
  });
}

FilledButton _acceptButton(WidgetTester tester) {
  return tester.widget<FilledButton>(
    find.widgetWithText(FilledButton, '同意并继续'),
  );
}
