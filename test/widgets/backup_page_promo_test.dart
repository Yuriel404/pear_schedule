import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/remote_feature_flags.dart';
import 'package:njust_schedule/services/dev_mode_service.dart';
import 'package:njust_schedule/views/backup_page.dart';

Future<void> _pumpPage(WidgetTester tester, DevModeService devMode) async {
  await tester.pumpWidget(MaterialApp(home: BackupPage(devMode: devMode)));
  await tester.pumpAndSettle();
}

void main() {
  // 避开真实平台的 OAuth / 网盘初始化；必须在测试体内复位，
  // 否则 flutter_test 会判定调试变量被污染。
  testWidgets('推广位默认展示：显示推广徽章与内置文案', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    try {
      await _pumpPage(tester, devMode);

      expect(find.text('推广'), findsOneWidget);
      expect(
        find.text(RemoteFeatureFlags.defaultBaiduPromoText),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('开发模式关闭推广位后卡片消失', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    try {
      await _pumpPage(tester, devMode);
      expect(
        find.text(RemoteFeatureFlags.defaultBaiduPromoText),
        findsOneWidget,
      );

      await tester.longPress(find.text('备份包含'));
      await tester.pumpAndSettle();
      final promoButton = find.byKey(const ValueKey('dev-mode-promo'));
      await tester.tap(
        find.descendant(of: promoButton, matching: find.text('关闭')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      expect(devMode.overrideFor(RemoteFeatureFlags.baiduPromoKey), isFalse);
      expect(
        find.text(RemoteFeatureFlags.defaultBaiduPromoText),
        findsNothing,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
