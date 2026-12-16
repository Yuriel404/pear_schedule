import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/app/deferred_navigation.dart';

/// 延迟加载失败不能让用户「点了没反应」：要给出可操作的刷新提示，且不能压栈。
void main() {
  Future<void> pumpLauncher(
    WidgetTester tester, {
    required Future<void> Function() load,
    String label = '成绩学分',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                pushDeferredPage(
                  context,
                  load: load,
                  builder: () => const Scaffold(body: Text('目标页面')),
                  path: '/scores',
                  label: label,
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('分块加载失败：显示刷新提示且不压栈', (tester) async {
    await pumpLauncher(
      tester,
      load: () async => throw Exception('chunk load failed'),
    );

    expect(find.text('「成绩学分」加载失败，刷新页面后可重试'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('目标页面'), findsNothing);

    // 让 SnackBar 的 10 秒定时器走完，避免测试结束时留下 pending timer。
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
  });

  testWidgets('加载成功时正常进入页面', (tester) async {
    await pumpLauncher(tester, load: () async {});
    await tester.pumpAndSettle();

    expect(find.text('目标页面'), findsOneWidget);
    expect(find.textContaining('加载失败'), findsNothing);
  });
}
