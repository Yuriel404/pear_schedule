import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/page_view_observer.dart';

/// 挂一个只记录不上报的 observer（原生端本来就是空实现，这里注入 spy）。
Future<GlobalKey<NavigatorState>> _pumpApp(
  WidgetTester tester,
  List<String> reported,
) async {
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigatorKey,
      navigatorObservers: [PageViewObserver(onPageView: reported.add)],
      home: const Scaffold(body: Text('home')),
    ),
  );
  return navigatorKey;
}

void main() {
  testWidgets('push 上报新页面，pop 上报被露出来的那一页', (tester) async {
    final reported = <String>[];
    final navigatorKey = await _pumpApp(tester, reported);
    reported.clear();

    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('settings')),
        settings: const RouteSettings(name: '/settings'),
      ),
    );
    await tester.pumpAndSettle();
    expect(reported, ['/settings']);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    // 返回也算一次浏览，但报的是「被露出来」的首页，而不是被关掉的那一页。
    expect(reported, ['/settings', '/']);
  });

  testWidgets('弹窗与没起名字的路由都不上报', (tester) async {
    final reported = <String>[];
    final navigatorKey = await _pumpApp(tester, reported);
    reported.clear();

    // 弹窗是 PopupRoute，不是一次页面浏览。
    unawaited(
      showDialog<void>(
        context: navigatorKey.currentContext!,
        builder: (_) => const AlertDialog(title: Text('提示')),
      ),
    );
    await tester.pumpAndSettle();
    expect(reported, isEmpty);

    // 没起名的路由同样跳过：宁可少报，也不报一堆无法解读的名字。
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('unnamed')),
      ),
    );
    await tester.pumpAndSettle();
    expect(reported, isEmpty);
  });

  testWidgets('连续同一路径只上报一次', (tester) async {
    final reported = <String>[];
    final navigatorKey = await _pumpApp(tester, reported);
    reported.clear();

    Future<void> pushA() async {
      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('a')),
          settings: const RouteSettings(name: '/a'),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pushA();
    await pushA();
    expect(reported, ['/a']);
  });
}
