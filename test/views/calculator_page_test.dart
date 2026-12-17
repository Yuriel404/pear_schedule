import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/feature_entries.dart';
import 'package:njust_schedule/views/calculator_page.dart';

void main() {
  test('内嵌网页视图只在 Android 与 iOS 可用', () {
    final previous = debugDefaultTargetPlatformOverride;
    try {
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          calculatorWebViewSupported,
          platform == TargetPlatform.android || platform == TargetPlatform.iOS,
          reason: '平台 $platform 的可用性判断不符合预期',
        );
      }
    } finally {
      debugDefaultTargetPlatformOverride = previous;
    }
  });

  test('桌面端不显示计算器入口', () {
    final previous = debugDefaultTargetPlatformOverride;
    final entry = featureEntryById('calculator');
    expect(entry, isNotNull);
    try {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(isFeatureVisible(entry!, isGraduate: false), isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(isFeatureVisible(entry, isGraduate: false), isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = previous;
    }
  });

  test('嵌入地址带上 embed 参数', () {
    final uri = Uri.parse(
      CalculatorPage.calculatorUrl,
    ).replace(queryParameters: {'embed': '1'});
    expect(uri.host, 'calc-cnx.njust.store');
    expect(uri.path, '/app/');
    expect(uri.queryParameters['embed'], '1');
  });

  test('计算器嵌入页禁用缩放，站外页面恢复缩放', () {
    expect(
      calculatorAllowsZoom(
        Uri.parse('https://calc-cnx.njust.store/app/?embed=1'),
      ),
      isFalse,
    );
    expect(
      calculatorAllowsZoom(Uri.parse('https://example.com/document')),
      isTrue,
    );
  });

  testWidgets('不支持的平台给出说明而不是空白页', (tester) async {
    final previous = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      // 这条路径不会创建网页视图，因此测试环境不需要平台实现。
      await tester.pumpWidget(const MaterialApp(home: CalculatorPage()));
      await tester.pump();
      expect(find.text('当前平台不支持内嵌网页视图'), findsOneWidget);
      expect(find.text('重新加载'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = previous;
    }
  });
}
