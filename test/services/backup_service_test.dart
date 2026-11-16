import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/backup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'custom_courses': '[{"id":"custom-1"}]',
      'course_notes': '{"course-1":"记得带书"}',
      'schedule_background_base64': 'AAAA',
      'is_dark_theme': true,
      'schedule_row_height': 64,
      'peer_schedule_snapshots': <String>['NJSC1:abc'],
      // 不该被备份的两类：账号密码、可由服务器重新拉取的课表。
      'saved_password': 'secret',
      'online_courses': '[]',
      'background_sync_last_run_at': 1700000000000,
    });
  });

  test('导出文件名使用 LiKeCheng 与 likecheng 扩展名', () {
    expect(
      BackupService.fileNameFor(DateTime(2026, 11, 15, 9, 8, 7, 45)),
      'LiKeCheng-20261115-090807.likecheng',
    );
  });

  test('不同秒生成不同备份文件名，允许云端保留多个版本', () {
    expect(
      BackupService.fileNameFor(DateTime(2026, 11, 15, 9, 8, 7)),
      isNot(BackupService.fileNameFor(DateTime(2026, 11, 15, 9, 8, 8))),
    );
  });

  test('允许无口令导出与恢复，供仅上传个人网盘使用', () async {
    final service = BackupService();
    final exported = await service.export(password: '');

    SharedPreferences.setMockInitialValues({});
    final report = await service.restore(bytes: exported.bytes, password: '');
    final prefs = await SharedPreferences.getInstance();

    expect(report.entryCount, greaterThan(0));
    expect(prefs.getString('custom_courses'), '[{"id":"custom-1"}]');
  });

  test('仅补齐缺失项时保留本机已有数据', () async {
    SharedPreferences.setMockInitialValues({
      'custom_courses': '["backup-course"]',
      'course_notes': '{"backup":"course-note"}',
    });
    final service = BackupService();
    final exported = await service.export(password: '');

    SharedPreferences.setMockInitialValues({
      'custom_courses': '["local-course"]',
    });
    final report = await service.restore(
      bytes: exported.bytes,
      password: '',
      policy: BackupRestorePolicy.keepExisting,
    );
    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getString('custom_courses'), '["local-course"]');
    expect(prefs.getString('course_notes'), '{"backup":"course-note"}');
    expect(report.entryCount, 1);
    expect(report.skippedCount, 1);
  });

  test('覆盖恢复会用备份值替换本机同名项', () async {
    SharedPreferences.setMockInitialValues({
      'custom_courses': '["backup-course"]',
      'course_notes': '{"backup":"course-note"}',
    });
    final service = BackupService();
    final exported = await service.export(password: '');

    SharedPreferences.setMockInitialValues({
      'custom_courses': '["local-course"]',
    });
    final report = await service.restore(
      bytes: exported.bytes,
      password: '',
      policy: BackupRestorePolicy.overwrite,
    );
    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getString('custom_courses'), '["backup-course"]');
    expect(report.skippedCount, 0);
  });

  test('可选择不恢复备份中的背景图', () async {
    SharedPreferences.setMockInitialValues({
      'schedule_background_base64': 'backup-image',
      'schedule_background_transform': '{"scale":2}',
    });
    final service = BackupService();
    final exported = await service.export(password: '');

    SharedPreferences.setMockInitialValues({
      'schedule_background_base64': 'current-image',
      'schedule_background_transform': '{"scale":1}',
    });
    await service.restore(
      bytes: exported.bytes,
      password: '',
      restoreBackground: false,
    );
    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getString('schedule_background_base64'), 'current-image');
    expect(prefs.getString('schedule_background_transform'), '{"scale":1}');
  });

  test('百度云主备份排除背景图字节但保留背景显示参数', () async {
    SharedPreferences.setMockInitialValues({
      'schedule_background_base64': 'large-background-image',
      'schedule_background_transform': '{"scale":2}',
      'schedule_background_opacity': 0.72,
    });
    final service = BackupService();
    final exported = await service.export(
      password: '',
      includeBackgroundBytes: false,
    );

    SharedPreferences.setMockInitialValues({});
    await service.restore(bytes: exported.bytes, password: '');
    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getString('schedule_background_base64'), isNull);
    expect(prefs.getString('schedule_background_transform'), '{"scale":2}');
    expect(prefs.getDouble('schedule_background_opacity'), 0.72);
  });

  test('导出后能原样恢复用户数据', () async {
    final service = BackupService();
    final exported = await service.export(password: '123456');

    SharedPreferences.setMockInitialValues({});
    final report = await service.restore(
      bytes: exported.bytes,
      password: '123456',
    );
    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getString('custom_courses'), '[{"id":"custom-1"}]');
    expect(prefs.getString('course_notes'), '{"course-1":"记得带书"}');
    expect(prefs.getString('schedule_background_base64'), 'AAAA');
    expect(prefs.getBool('is_dark_theme'), isTrue);
    expect(prefs.getInt('schedule_row_height'), 64);
    expect(prefs.getStringList('peer_schedule_snapshots'), ['NJSC1:abc']);
    expect(report.entryCount, greaterThan(0));
  });

  test('账号密码与在线课表不进备份', () async {
    final service = BackupService();
    final exported = await service.export(password: '123456');

    SharedPreferences.setMockInitialValues({});
    await service.restore(bytes: exported.bytes, password: '123456');
    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getString('saved_password'), isNull);
    expect(prefs.getString('online_courses'), isNull);
    expect(prefs.getInt('background_sync_last_run_at'), isNull);
  });

  test('口令错误时抛异常且不写入任何数据', () async {
    final service = BackupService();
    final exported = await service.export(password: '123456');

    SharedPreferences.setMockInitialValues({});
    await expectLater(
      service.restore(bytes: exported.bytes, password: '654321'),
      throwsA(isA<BackupException>()),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });

  test('不是备份文件的字节会被拒绝', () async {
    final service = BackupService();
    await expectLater(
      service.restore(
        bytes: Uint8List.fromList(List.filled(100, 7)),
        password: '123456',
      ),
      throwsA(isA<BackupException>()),
    );
  });

  test('截断的备份文件会被拒绝', () async {
    final service = BackupService();
    final exported = await service.export(password: '123456');
    final truncated = exported.bytes.sublist(0, exported.bytes.length - 8);

    await expectLater(
      service.restore(bytes: truncated, password: '123456'),
      throwsA(isA<BackupException>()),
    );
  });
}
