import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/webdav_backup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('WebDAV 密码不会以明文写入本机存储', () async {
    final service = WebDavBackupService();
    const config = WebDavConfig(
      directoryUrl: 'https://dav.example/backup',
      username: 'student',
      password: 'app-password',
    );

    await service.saveConfig(config);
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('webdav_backup_password') ?? '';
    expect(stored, isNot('app-password'));
    expect(stored, isNotEmpty);

    final restored = await service.loadConfig();
    expect(restored?.password, 'app-password');
    expect(restored?.normalizedUrl, 'https://dav.example/backup/');
  });

  test('PROPFIND 只保留 likecheng 文件并按修改时间倒序', () async {
    final client = MockClient((request) async {
      expect(request.method, 'PROPFIND');
      expect(request.headers['depth'], '1');
      expect(request.headers['Authorization'], startsWith('Basic '));
      return http.Response('''
<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/backup/</D:href>
    <D:propstat><D:prop><D:getcontentlength>0</D:getcontentlength></D:prop></D:propstat>
  </D:response>
  <D:response>
    <D:href>/backup/older.likecheng</D:href>
    <D:propstat><D:prop>
      <D:getcontentlength>100</D:getcontentlength>
      <D:getlastmodified>Mon, 16 Nov 2026 01:00:00 GMT</D:getlastmodified>
    </D:prop></D:propstat>
  </D:response>
  <D:response>
    <D:href>/backup/newer.likecheng</D:href>
    <D:propstat><D:prop>
      <D:getcontentlength>200</D:getcontentlength>
      <D:getlastmodified>Mon, 16 Nov 2026 02:00:00 GMT</D:getlastmodified>
    </D:prop></D:propstat>
  </D:response>
  <D:response>
    <D:href>/backup/not-a-backup.txt</D:href>
    <D:propstat><D:prop><D:getcontentlength>9</D:getcontentlength></D:prop></D:propstat>
  </D:response>
</D:multistatus>
''', 207);
    });
    final service = WebDavBackupService(client: client);

    final entries = await service.listBackups(
      const WebDavConfig(
        directoryUrl: 'https://dav.example/backup/',
        username: 'student',
        password: 'app-password',
      ),
    );

    expect(entries.map((entry) => entry.name), [
      'newer.likecheng',
      'older.likecheng',
    ]);
    expect(entries.first.url, 'https://dav.example/backup/newer.likecheng');
  });

  test('PUT 上传保留文件名编码与原始字节', () async {
    final uploaded = <int>[];
    final client = MockClient((request) async {
      expect(request.method, 'PUT');
      expect(request.url.path, '/backup/LiKeCheng-20261116.likecheng');
      uploaded.addAll(request.bodyBytes);
      return http.Response('', 201);
    });
    final service = WebDavBackupService(client: client);

    await service.upload(
      const WebDavConfig(
        directoryUrl: 'https://dav.example/backup',
        username: 'student',
        password: 'app-password',
      ),
      'LiKeCheng-20261116.likecheng',
      Uint8List.fromList(utf8.encode('backup-bytes')),
    );

    expect(uploaded, utf8.encode('backup-bytes'));
  });

  group('parseWebDavDate', () {
    test('ISO 8601（本项目本地测试服务）', () {
      expect(
        parseWebDavDate('2026-11-16T02:00:00Z'),
        DateTime.utc(2026, 11, 16, 2),
      );
    });

    test('RFC1123：标准 WebDAV 服务器格式', () {
      // 修复前这里是 null，导致列表退化成按文件名排序。
      expect(
        parseWebDavDate('Mon, 16 Nov 2026 02:00:00 GMT'),
        DateTime.utc(2026, 11, 16, 2),
      );
    });

    test('RFC1123：带数字时区偏移', () {
      expect(
        parseWebDavDate('Mon, 16 Nov 2026 10:00:00 +0800'),
        DateTime.utc(2026, 11, 16, 2),
      );
    });

    test('RFC1123：省略星期', () {
      expect(
        parseWebDavDate('16 Nov 2026 02:00:00 GMT'),
        DateTime.utc(2026, 11, 16, 2),
      );
    });

    test('RFC850：两位年份', () {
      expect(
        parseWebDavDate('Monday, 16-Nov-26 08:49:37 GMT'),
        DateTime.utc(2026, 11, 16, 8, 49, 37),
      );
    });

    test('asctime：单位数日期前的双空格', () {
      expect(
        parseWebDavDate('Sun Nov  6 08:49:37 1994'),
        DateTime.utc(1994, 11, 6, 8, 49, 37),
      );
    });

    test('认不出来的输入返回 null，不抛异常', () {
      expect(parseWebDavDate(''), isNull);
      expect(parseWebDavDate('   '), isNull);
      expect(parseWebDavDate('not a date'), isNull);
      // 2 月 31 日不能被顺延成 3 月 3 日。
      expect(parseWebDavDate('Tue, 31 Feb 2026 00:00:00 GMT'), isNull);
    });
  });
}
