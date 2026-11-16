import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/backup_service.dart';
import 'package:njust_schedule/widgets/cloud_backup_restore_sheet.dart';

void main() {
  test('云端备份时间与大小格式保持一致', () {
    expect(
      formatCloudBackupTime(DateTime(2026, 11, 16, 9, 5)),
      '2026-11-16 09:05',
    );
    expect(formatCloudBackupBytes(0), '0 B');
    expect(formatCloudBackupBytes(1023), '1023 B');
    expect(formatCloudBackupBytes(1536 * 1024), '1.5 MB');
  });

  testWidgets('版本选择器支持长文件名并返回所选版本', (tester) async {
    const version = 'release-version';
    const fileName =
        'LiKeCheng-backup-2026-11-16-very-long-file-name-that-needs-to-wrap.zip';
    String? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  selected = await showModalBottomSheet<String>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => CloudBackupVersionPicker<String>(
                      title: '选择备份版本',
                      versions: [
                        CloudBackupVersionItem<String>(
                          value: version,
                          fileName: fileName,
                          createdAt: DateTime(2026, 11, 16, 9, 5),
                          sizeBytes: 1024 * 1024,
                          passwordProtected: false,
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(fileName));
    await tester.pumpAndSettle();

    expect(selected, version);
  });

  testWidgets('恢复面板返回所选策略与背景图选项', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    CloudBackupRestoreOptions? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  result =
                      await showModalBottomSheet<CloudBackupRestoreOptions>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => CloudBackupRestoreSheet(
                          fileName: 'LiKeCheng-backup.zip',
                          createdAt: DateTime(2026, 11, 16, 9, 5),
                          passwordProtected: false,
                          background: const CloudBackupBackgroundInfo(
                            sizeBytes: 512 * 1024,
                          ),
                        ),
                      );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('覆盖本机数据'));
    await tester.tap(find.text('同时恢复背景图'));
    await tester.pump();
    await tester.tap(find.text('继续恢复'));
    await tester.pumpAndSettle();

    expect(result?.policy, BackupRestorePolicy.overwrite);
    expect(result?.restoreBackground, isFalse);
  });

  testWidgets('本地文件模式无元数据时也能勾选恢复背景图', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    CloudBackupRestoreOptions? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  result =
                      await showModalBottomSheet<CloudBackupRestoreOptions>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => CloudBackupRestoreSheet(
                          fileName: '本地备份.zip',
                          createdAt: DateTime(2026, 11, 16, 9, 5),
                          fileSizeBytes: 2048,
                          allowBackgroundRestore: true,
                          title: '从备份恢复',
                        ),
                      );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    // 显示了背景图勾选项（无缩略图、无体积），且标题为本地语境。
    expect(find.text('从备份恢复'), findsOneWidget);
    expect(find.text('同时恢复背景图'), findsOneWidget);
    expect(find.textContaining('2.0 KB'), findsOneWidget);

    await tester.tap(find.text('仅补齐缺失项'));
    await tester.pump();
    await tester.tap(find.text('继续恢复'));
    await tester.pumpAndSettle();

    expect(result?.policy, BackupRestorePolicy.keepExisting);
    expect(result?.restoreBackground, isTrue);
  });
}
