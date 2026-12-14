import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/data_collection_consent.dart';

/// 协议页要求读到底后「同意并继续」才可用；测试里用固定步长往下滑，
/// 直到按钮真正可用，避免依赖具体字体高度。
Future<void> _readToEnd(WidgetTester tester) async {
  final scroll = find.byType(SingleChildScrollView);
  for (var i = 0; i < 120; i++) {
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '同意并继续'),
    );
    if (button.onPressed != null) return;
    await tester.drag(scroll, const Offset(0, -800));
    await tester.pumpAndSettle();
  }
  fail('滚动 120 次后「同意并继续」仍不可用');
}

void main() {
  testWidgets('完整阅读后点「同意并继续」返回 agreedWithoutData', (tester) async {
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

    // 还没读到底：按钮禁用，点它不会关闭页面。
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(decision, isNull, reason: '未读到底时不应该能关闭协议页');

    await _readToEnd(tester);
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

    await _readToEnd(tester);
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

  testWidgets('小屏 + 200% 字号下仍能读到底并同意', (tester) async {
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

    await _readToEnd(tester);
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();

    expect(decision, PolicyDecision.agreedWithoutData);
  });
}
