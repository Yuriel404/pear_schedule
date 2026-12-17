import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_refresh_view.dart';

void main() {
  Widget host({required Future<void> Function() onRefresh}) {
    return MaterialApp(
      home: Scaffold(
        body: AppRefreshView(
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: const [SizedBox(height: 400, child: Text('内容'))],
          ),
        ),
      ),
    );
  }

  testWidgets('下拉触发刷新回调，完成后指示器收起', (tester) async {
    var calls = 0;
    final completer = Completer<void>();
    await tester.pumpWidget(
      host(
        onRefresh: () {
          calls++;
          return completer.future;
        },
      ),
    );

    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 1);

    completer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });

  testWidgets('刷新回调未完成时重复触发复用同一个 Future', (tester) async {
    var calls = 0;
    final completer = Completer<void>();
    await tester.pumpWidget(
      host(
        onRefresh: () {
          calls++;
          return completer.future;
        },
      ),
    );

    final indicator = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    final first = indicator.onRefresh();
    final second = indicator.onRefresh();
    expect(identical(first, second), isTrue);
    await tester.pump();
    expect(calls, 1);

    completer.complete();
    await Future.wait([first, second]);
    await tester.pumpAndSettle();
  });

  test('桌面与 Web 保留显式刷新入口，触屏平台隐藏', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(AppRefreshView.showExplicitRefreshAction, isFalse);

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(AppRefreshView.showExplicitRefreshAction, isTrue);
  });
}
