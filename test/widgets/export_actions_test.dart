import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/dev_mode_service.dart';
import 'package:njust_schedule/services/file_save_result.dart';
import 'package:njust_schedule/views/backup_page.dart';
import 'package:njust_schedule/widgets/schedule_more_menu.dart';

void main() {
  test('FileSaveResult 区分成功、取消与失败', () {
    const saved = FileSaveResult.saved(
      message: '已保存',
      location: '/tmp/export.png',
    );
    expect(saved.saved, isTrue);
    expect(saved.cancelled, isFalse);
    expect(saved.location, '/tmp/export.png');

    const cancelled = FileSaveResult.cancelled();
    expect(cancelled.saved, isFalse);
    expect(cancelled.cancelled, isTrue);
    expect(cancelled.message, '已取消保存');

    const failed = FileSaveResult.failed('保存失败');
    expect(failed.saved, isFalse);
    expect(failed.cancelled, isFalse);
    expect(failed.location, isNull);
  });

  testWidgets('课表更多菜单分开提供保存与分享', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleMoreMenuButton(
            dayMode: false,
            wholeSemester: false,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();

    expect(find.text('保存课表图片'), findsOneWidget);
    expect(find.text('分享课表图片'), findsOneWidget);
  });

  testWidgets('备份导出分开提供保存与分享', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    try {
      await tester.pumpWidget(MaterialApp(home: BackupPage(devMode: devMode)));
      await tester.pumpAndSettle();

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('生成并保存'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('生成并保存'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('生成并分享'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('生成并分享'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
