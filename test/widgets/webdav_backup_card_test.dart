import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/backup_service.dart';
import 'package:njust_schedule/services/webdav_backup_service.dart';
import 'package:njust_schedule/views/webdav_backup_card.dart';

/// 只替换网络与存储，UI 全部走真实实现。
class _FakeWebDavService extends WebDavBackupService {
  WebDavConfig? config;
  Object? failWith;
  List<WebDavBackupEntry> entries = const [];

  @override
  Future<WebDavConfig?> loadConfig() async => config;

  @override
  Future<void> saveConfig(WebDavConfig value) async {
    config = value;
  }

  @override
  Future<void> clearConfig() async {
    config = null;
  }

  @override
  Future<List<WebDavBackupEntry>> listBackups(WebDavConfig value) async {
    final error = failWith;
    if (error != null) throw error;
    return entries;
  }

  @override
  Future<Uint8List> download(
    WebDavConfig config,
    WebDavBackupEntry entry,
  ) async => Uint8List.fromList([1, 2, 3]);
}

Future<({Uint8List bytes, String name, bool passwordProtected})?>
_noBackup() async => null;

Future<void> _noRestore(
  Uint8List bytes,
  String name,
  BackupRestorePolicy policy,
  bool restoreBackground,
) async {}

void main() {
  late _FakeWebDavService service;

  setUp(() => service = _FakeWebDavService());

  Widget card() => WebDavBackupCard(
    service: service,
    createBackup: _noBackup,
    onRestoreBackup: _noRestore,
  );

  Widget wrap(Widget child) => MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  /// 手机竖屏（360 x 800 逻辑像素）。
  void usePhoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('未配置时渲染表单', (tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(wrap(card()));
    await tester.pumpAndSettle();

    expect(find.text('WebDAV 网盘'), findsOneWidget);
    expect(find.text('服务器目录'), findsOneWidget);
    expect(find.text('保存并连接'), findsOneWidget);
  });

  testWidgets('连接成功后切换为已连接状态', (tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(wrap(card()));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://127.0.0.1:8080/backup/');
    await tester.enterText(fields.at(1), 'test');
    await tester.enterText(fields.at(2), 'test123');
    await tester.pump();

    await tester.tap(find.text('保存并连接'));
    await tester.pumpAndSettle();

    expect(find.text('上传当前备份'), findsOneWidget);
    expect(find.text('这个目录里还没有备份'), findsOneWidget);
    expect(service.config?.username, 'test');
  });

  // 回归测试：按钮曾用 `const TextStyle(fontSize: x)` 覆盖样式，inherit 与主题
  // 里的 labelLarge 不一致，点击后按钮在启用/禁用间切换会触发
  // 「Failed to interpolate TextStyles with different inherit values」，
  // debug 下按钮被替换成红色错误块。这里刻意让状态来回切换来守住它。
  testWidgets('按钮状态切换不产生插值异常', (tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(wrap(card()));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).at(0),
      'http://127.0.0.1:8080/backup/',
    );
    await tester.tap(find.text('保存并连接'));
    await tester.pumpAndSettle();

    // 已连接状态下再点「刷新」，又一次触发启用/禁用切换。
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();

    // 未捕获的构建异常会让 flutter_test 自动判定失败；
    // 这里再显式确认一次没有残留异常。
    expect(tester.takeException(), isNull);
  });

  testWidgets('连接失败时展示错误文案且不崩', (tester) async {
    service.failWith = Exception('列目录失败：HTTP 405');
    usePhoneSize(tester);
    await tester.pumpWidget(wrap(card()));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).at(0),
      'http://127.0.0.1:8080/backup/',
    );
    await tester.tap(find.text('保存并连接'));
    await tester.pumpAndSettle();

    expect(find.text('列目录失败：HTTP 405'), findsOneWidget);
  });

  testWidgets('窄屏 320x568 不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrap(card()));
    await tester.pumpAndSettle();

    expect(find.text('保存并连接'), findsOneWidget);
  });

  testWidgets('恢复 WebDAV 备份时默认恢复其中附带的背景图', (tester) async {
    usePhoneSize(tester);
    service.config = const WebDavConfig(
      directoryUrl: 'https://dav.example/backup/',
      username: 'test',
      password: 'test123',
    );
    service.entries = [
      WebDavBackupEntry(
        url: 'https://dav.example/backup/a.likecheng',
        name: 'a.likecheng',
        size: 1024,
        modified: DateTime.utc(2026, 11, 16, 2),
      ),
    ];
    bool? restoreBackground;

    await tester.pumpWidget(
      wrap(
        WebDavBackupCard(
          service: service,
          createBackup: _noBackup,
          onRestoreBackup: (bytes, name, policy, restore) async {
            expect(policy, BackupRestorePolicy.overwrite);
            restoreBackground = restore;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('a.likecheng'));
    await tester.pumpAndSettle();
    expect(find.text('同时恢复背景图'), findsOneWidget);

    await tester.tap(find.text('覆盖本机数据'));
    await tester.pump();
    await tester.tap(find.text('继续恢复'));
    await tester.pumpAndSettle();

    expect(restoreBackground, isTrue);
  });
}
