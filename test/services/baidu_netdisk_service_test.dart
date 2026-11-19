import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/baidu_netdisk_service.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';
import 'package:njust_schedule/services/preferences_service.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key] as String?;

  @override
  bool? getBool(String key) => values[key] as bool?;

  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

http.Response _json(Object value) => http.Response(
  jsonEncode(value),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('备份元数据只解析恢复所需技术字段，忽略旧身份字段', () {
    final metadata = BaiduBackupMetadata.fromJson({
      'student_name': '张三',
      'student_id': '923000001',
      'app_version': '1.1.8-10117',
      'created_at': '2026-11-15T09:08:07',
      'has_background': true,
      'password_protected': false,
      'baidu_name': '网盘用户',
      'baidu_uk': 208281036,
      'background_file': 'LiKeCheng-background-20261115.jpg',
    });

    expect(metadata.appVersion, '1.1.8-10117');
    expect(metadata.hasBackground, isTrue);
    expect(metadata.passwordProtected, isFalse);
    expect(metadata.backgroundFile, 'LiKeCheng-background-20261115.jpg');
  });

  test('新建云备份元数据不包含姓名、学号或百度网盘身份', () {
    final metadata = buildBaiduBackupMetadata(
      appVersion: '1.1.9-10118',
      createdAt: DateTime.utc(2026, 11, 15, 8),
      hasBackground: true,
      passwordProtected: true,
      backgroundFile: 'LiKeCheng-background-20261115.jpg',
    );

    expect(metadata.keys, {
      'app_version',
      'created_at',
      'has_background',
      'background_file',
      'password_protected',
    });
  });

  test('用户信息解析百度网盘 UK、名称、头像与会员类型', () async {
    final storage = _MemoryStorage()
      ..values['baidu_netdisk_gateway_url'] = 'https://gateway.test/'
      ..values['baidu_netdisk_app_name'] = 'LiKeCheng'
      ..values['baidu_netdisk_access_token'] = obfuscateCredential(
        'access-token',
      )
      ..values['baidu_netdisk_refresh_token'] = obfuscateCredential(
        'refresh-token',
      )
      ..values['baidu_netdisk_expires_at'] =
          DateTime.now().millisecondsSinceEpoch / 1000 + 3600;
    final client = MockClient((request) async {
      if (request.url.path == '/rest/2.0/xpan/nas') {
        return _json({
          'errno': 0,
          'netdisk_name': '网盘用户',
          'baidu_name': '百度用户',
          'avatar_url': 'https://example.com/avatar.png',
          'vip_type': 2,
          'uk': 208281036,
        });
      }
      if (request.url.path == '/api/quota') {
        return _json({'errno': 0, 'total': 1000, 'used': 400, 'free': 600});
      }
      throw StateError('unexpected request ${request.url}');
    });
    final service = BaiduNetdiskService(client: client, storage: storage);

    final account = await service.fetchAccount();

    expect(account.name, '网盘用户');
    expect(account.uk, 208281036);
    expect(account.avatarUrl, 'https://example.com/avatar.png');
    expect(account.vipType, 2);
    expect(account.usedBytes, 400);
  });

  test('读取 serverless 网关配置并从回调完成 OAuth', () async {
    final storage = _MemoryStorage();
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' &&
          request.url.queryParameters['action'] == 'config') {
        return _json({'success': true, 'app_name': 'LiKeCheng'});
      }
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['grant_type'], 'authorization_code');
        expect(body['code'], 'oauth-code');
        return _json({
          'success': true,
          'access_token': 'access-token',
          'refresh_token': 'refresh-token',
          'expires_in': 2592000,
        });
      }
      throw StateError('unexpected request ${request.method} ${request.url}');
    });
    final service = BaiduNetdiskService(client: client, storage: storage);

    final config = await service.configureGateway('https://gateway.test/');
    expect(config.appName, 'LiKeCheng');
    expect(config.rootPath, '/apps/LiKeCheng');

    final authorize = await service.authorizationUri();
    expect(authorize.queryParameters['action'], 'authorize');
    final state = authorize.queryParameters['state']!;
    await service.completeAuthorization(
      Uri.parse('likecheng://oauth/baidu?code=oauth-code&state=$state'),
    );

    expect(requests.where((request) => request.method == 'POST'), hasLength(1));
    expect(
      deobfuscateCredential(storage.getString('baidu_netdisk_access_token')),
      'access-token',
    );
    expect(
      deobfuscateCredential(storage.getString('baidu_netdisk_refresh_token')),
      'refresh-token',
    );
  });

  test('按官方流程创建目录、预上传、上传分片并创建文件', () async {
    final storage = _MemoryStorage()
      ..values['baidu_netdisk_gateway_url'] = 'https://gateway.test/'
      ..values['baidu_netdisk_app_name'] = 'LiKeCheng'
      ..values['baidu_netdisk_access_token'] = obfuscateCredential(
        'access-token',
      )
      ..values['baidu_netdisk_refresh_token'] = obfuscateCredential(
        'refresh-token',
      )
      ..values['baidu_netdisk_expires_at'] =
          DateTime.now().millisecondsSinceEpoch / 1000 + 3600;
    final operations = <String>[];
    final client = MockClient((request) async {
      final query = request.url.queryParameters;
      final method = query['method'];
      if (request.url.host == 'pan.baidu.com' &&
          method == 'create' &&
          request.body.contains('isdir=1')) {
        operations.add('root');
        final fields = Uri.splitQueryString(request.body);
        expect(fields['path'], '/apps/LiKeCheng');
        // rtype=1 时百度网盘不会返回 -8，而是静默建一个带时间戳的同级空目录。
        expect(fields['rtype'], '0');
        return _json({'errno': -8});
      }
      if (request.url.host == 'pan.baidu.com' && method == 'precreate') {
        operations.add('precreate');
        final fields = Uri.splitQueryString(request.body);
        expect(fields['path'], '/apps/LiKeCheng/backup.likecheng');
        expect(jsonDecode(fields['block_list']!), hasLength(1));
        return _json({
          'errno': 0,
          'uploadid': 'upload-id',
          'block_list': [0],
        });
      }
      if (request.url.host == 'd.pcs.baidu.com' && method == 'locateupload') {
        operations.add('locate');
        return _json({
          'error_code': 0,
          'servers': [
            {'server': 'https://upload.test'},
          ],
        });
      }
      if (request.url.host == 'upload.test' && method == 'upload') {
        operations.add('upload');
        expect(query['partseq'], '0');
        expect(
          request.headers['Content-Type'],
          contains('multipart/form-data'),
        );
        return _json({'md5': 'block-md5', 'request_id': 1});
      }
      if (request.url.host == 'pan.baidu.com' &&
          method == 'create' &&
          request.body.contains('isdir=0')) {
        operations.add('create');
        return _json({'errno': 0, 'path': '/apps/LiKeCheng/backup.likecheng'});
      }
      throw StateError('unexpected request ${request.method} ${request.url}');
    });
    final service = BaiduNetdiskService(client: client, storage: storage);
    final progress = <BaiduUploadProgress>[];

    final path = await service.uploadBackup(
      bytes: Uint8List.fromList(utf8.encode('encrypted-backup')),
      fileName: 'backup.likecheng',
      onProgress: progress.add,
    );

    expect(path, '/apps/LiKeCheng/backup.likecheng');
    expect(operations, ['root', 'precreate', 'locate', 'upload', 'create']);
    expect(progress, isNotEmpty);
    expect(progress.last.fraction, 1);
    expect(progress.last.label, '云端备份已完成');
  });

  test('云端列表区分加密备份与单独背景图', () async {
    final storage = _MemoryStorage()
      ..values['baidu_netdisk_gateway_url'] = 'https://gateway.test/'
      ..values['baidu_netdisk_app_name'] = 'LiKeCheng'
      ..values['baidu_netdisk_access_token'] = obfuscateCredential(
        'access-token',
      )
      ..values['baidu_netdisk_refresh_token'] = obfuscateCredential(
        'refresh-token',
      )
      ..values['baidu_netdisk_expires_at'] =
          DateTime.now().millisecondsSinceEpoch / 1000 + 3600;
    final client = MockClient((request) async {
      expect(request.url.queryParameters['method'], 'list');
      return _json({
        'errno': 0,
        'list': [
          {
            'server_filename': 'backup.likecheng',
            'path': '/apps/LiKeCheng/backup.likecheng',
            'size': 1024,
            'server_mtime': 1700000000,
            'isdir': 0,
          },
          {
            'server_filename': 'LiKeCheng-background-20261115.png',
            'path': '/apps/LiKeCheng/LiKeCheng-background-20261115.png',
            'size': 2048,
            'server_mtime': 1700000100,
            'isdir': 0,
            'thumbs': {'url2': 'https://thumbnail.test/background.png'},
          },
          {
            'server_filename': 'other-image.png',
            'path': '/apps/LiKeCheng/other-image.png',
            'size': 4096,
            'server_mtime': 1700000200,
            'isdir': 0,
          },
        ],
      });
    });
    final service = BaiduNetdiskService(client: client, storage: storage);

    final files = await service.listCloudFiles();

    expect(files, hasLength(2));
    expect(files.first.type, BaiduCloudFileType.background);
    expect(files.first.thumbnailUrl, 'https://thumbnail.test/background.png');
    expect(files.last.type, BaiduCloudFileType.backup);
  });

  test('meta 未返回 dlink 时回退到 filemetas 并下载备份', () async {
    final storage = _MemoryStorage()
      ..values['baidu_netdisk_gateway_url'] = 'https://gateway.test/'
      ..values['baidu_netdisk_app_name'] = 'LiKeCheng'
      ..values['baidu_netdisk_access_token'] = obfuscateCredential(
        'access-token',
      )
      ..values['baidu_netdisk_refresh_token'] = obfuscateCredential(
        'refresh-token',
      )
      ..values['baidu_netdisk_expires_at'] =
          DateTime.now().millisecondsSinceEpoch / 1000 + 3600;
    final requests = <String>[];
    final client = MockClient((request) async {
      final method = request.url.queryParameters['method'];
      requests.add('${request.method} $method ${request.url.host}');
      if (request.url.host == 'pan.baidu.com' && method == 'meta') {
        return _json({
          'errno': 0,
          'list': [
            {'path': '/apps/LiKeCheng/backup.likecheng', 'dlink': ''},
          ],
        });
      }
      if (request.url.host == 'pan.baidu.com' && method == 'filemetas') {
        return _json({
          'errno': 0,
          'info': [
            {
              'path': '/apps/LiKeCheng/backup.likecheng',
              'dlink': 'https://d.pcs.baidu.com/download?signature=ok',
            },
          ],
        });
      }
      if (request.url.host == 'd.pcs.baidu.com') {
        return http.Response.bytes(
          utf8.encode('downloaded-backup'),
          200,
          headers: const {'content-type': 'application/octet-stream'},
        );
      }
      throw StateError('unexpected request ${request.method} ${request.url}');
    });
    final service = BaiduNetdiskService(client: client, storage: storage);

    final bytes = await service.downloadFile(
      BaiduCloudFile(
        fsId: 123,
        name: 'backup.likecheng',
        path: '/apps/LiKeCheng/backup.likecheng',
        size: 16,
        modifiedAt: DateTime(2026, 11, 15),
        type: BaiduCloudFileType.backup,
      ),
    );

    expect(utf8.decode(bytes), 'downloaded-backup');
    expect(requests, contains('POST filemetas pan.baidu.com'));
    expect(requests.last, 'GET null d.pcs.baidu.com');
  });
}
