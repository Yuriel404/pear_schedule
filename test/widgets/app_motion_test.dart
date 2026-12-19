import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_motion.dart';

void main() {
  testWidgets('AppAnimatedContent 在状态切换时保留进出场过渡', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppAnimatedContent(
            child: Text('正在加载', key: ValueKey('loading')),
          ),
        ),
      ),
    );
    expect(find.text('正在加载'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppAnimatedContent(child: Text('内容', key: ValueKey('content'))),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('正在加载'), findsOneWidget);
    expect(find.text('内容'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('正在加载'), findsNothing);
    expect(find.text('内容'), findsOneWidget);
  });

  testWidgets('系统减弱动效时 AppAnimatedContent 直接替换子节点', (tester) async {
    Widget host(Widget child) => MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(body: AppAnimatedContent(child: child)),
      ),
    );

    await tester.pumpWidget(host(const Text('旧', key: ValueKey('old'))));
    await tester.pumpWidget(host(const Text('新', key: ValueKey('new'))));
    expect(find.text('旧'), findsNothing);
    expect(find.text('新'), findsOneWidget);
  });

  testWidgets('AppItemReveal 在过渡结束后完全显示条目', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppItemReveal(index: 0, child: Text('条目'))),
      ),
    );
    await tester.pump();
    expect(find.text('条目'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('条目'), findsOneWidget);
  });
}
