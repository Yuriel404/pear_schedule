import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/remote_feature_flags.dart';
import 'package:njust_schedule/services/dev_mode_service.dart';
import 'package:njust_schedule/views/backup_page.dart';
import 'package:njust_schedule/views/baidu_cloud_backup_card.dart';

BaiduCloudBackupCard _baiduCard(WidgetTester tester) =>
    tester.widget<BaiduCloudBackupCard>(find.byType(BaiduCloudBackupCard));

Future<void> _pumpPage(WidgetTester tester, DevModeService devMode) async {
  await tester.pumpWidget(MaterialApp(home: BackupPage(devMode: devMode)));
  await tester.pumpAndSettle();
}

void main() {
  // 避开真实平台的 OAuth / 网盘初始化：这里只验证开发模式面板的联动。
  // 必须在测试体结束前复位，否则 flutter_test 会判定调试变量被污染。
  testWidgets('长按「备份包含」打开开发模式面板，完成后面板关闭且无覆盖', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    try {
      await _pumpPage(tester, devMode);

      await tester.longPress(find.text('备份包含'));
      await tester.pumpAndSettle();

      expect(find.text('开发模式'), findsOneWidget);
      // 「百度网盘备份」同时出现在卡片标题与面板里。
      expect(find.text('百度网盘备份'), findsWidgets);
      expect(find.text('百度网盘推广位'), findsOneWidget);
      // 面板里现在有两个分段按钮（网盘入口 / 推广位），按 key 区分。
      expect(find.text('云端：关闭'), findsOneWidget);
      expect(find.text('云端：开启'), findsOneWidget);
      for (final key in const ['dev-mode-baidu', 'dev-mode-promo']) {
        final button = find.byKey(ValueKey(key));
        expect(button, findsOneWidget);
        expect(
          find.descendant(of: button, matching: find.text('跟随云端')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: button, matching: find.text('开启')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: button, matching: find.text('关闭')),
          findsOneWidget,
        );
      }

      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      expect(find.text('开发模式'), findsNothing);
      expect(devMode.hasOverrides, isFalse);
      expect(_baiduCard(tester).enabled, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('面板里选「开启」放开百度入口，选「跟随云端」恢复云端值', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    try {
      await _pumpPage(tester, devMode);

      // 初始：云端关闭 → 置灰
      expect(_baiduCard(tester).enabled, isFalse);
      expect(find.text('即将开放'), findsOneWidget);

      await tester.longPress(find.text('备份包含'));
      await tester.pumpAndSettle();
      final baiduButton = find.byKey(const ValueKey('dev-mode-baidu'));
      await tester.tap(
        find.descendant(of: baiduButton, matching: find.text('开启')),
      );
      await tester.pumpAndSettle();

      expect(
        devMode.overrideFor(RemoteFeatureFlags.baiduNetdiskKey),
        isTrue,
      );
      expect(_baiduCard(tester).enabled, isTrue);
      expect(find.text('即将开放'), findsNothing);

      // 面板保持打开，可以继续切回跟随云端
      await tester.tap(
        find.descendant(of: baiduButton, matching: find.text('跟随云端')),
      );
      await tester.pumpAndSettle();

      expect(devMode.hasOverrides, isFalse);
      expect(_baiduCard(tester).enabled, isFalse);
      expect(find.text('即将开放'), findsOneWidget);

      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(find.text('开发模式'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
