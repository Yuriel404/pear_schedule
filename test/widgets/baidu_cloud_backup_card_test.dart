import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/backup_service.dart';
import 'package:njust_schedule/views/baidu_cloud_backup_card.dart';

Future<({Uint8List bytes, String name, bool passwordProtected})?>
_noBackup() async => null;

Future<void> _noRestore(
  Uint8List bytes,
  String name,
  BackupRestorePolicy policy,
  bool restoreBackground,
) async {}

void main() {
  testWidgets('开关关闭时置灰提示且没有任何可点按钮', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BaiduCloudBackupCard(
            enabled: false,
            createBackup: _noBackup,
            onRestoreBackup: _noRestore,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('百度网盘备份'), findsOneWidget);
    expect(find.text('即将开放'), findsOneWidget);
    expect(find.textContaining('正在审核中'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    // 未启动 OAuth / 网关初始化，不会有「正在检查网盘连接…」。
    expect(find.textContaining('正在检查网盘连接'), findsNothing);
  });
}
