import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';
import 'package:njust_schedule/services/github_gist_service.dart';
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

http.Response _json(Object value, {int status = 200}) => http.Response(
  jsonEncode(value),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('通过 GitHub App 设备授权连接，并只保存混淆后的令牌', () async {
    final storage = _MemoryStorage();
    final client = MockClient((request) async {
      if (request.url.path == '/login/device/code') {
        return _json({
          'device_code': 'device-code',
          'user_code': 'ABCD-EFGH',
          'verification_uri': 'https://github.com/login/device',
          'expires_in': 900,
          'interval': 1,
        });
      }
      if (request.url.path == '/login/oauth/access_token') {
        return _json({
          'access_token': 'ghu_access',
          'refresh_token': 'ghr_refresh',
          'expires_in': 28800,
          'refresh_token_expires_in': 15897600,
        });
      }
      if (request.url.path == '/user') {
        expect(request.headers['Authorization'], 'Bearer ghu_access');
        return _json({
          'login': 'likecheng-user',
          'name': '梨课程用户',
          'avatar_url': 'https://avatars.example/user.png',
        });
      }
      return _json({'message': 'unexpected'}, status: 500);
    });
    final service = GitHubGistService(
      client: client,
      storage: storage,
      clientId: 'client-id',
      wait: (_) async {},
    );

    final authorization = await service.startDeviceAuthorization();
    final user = await service.pollAuthorization(authorization);

    expect(authorization.userCode, 'ABCD-EFGH');
    expect(user.displayName, '梨课程用户');
    expect(
      storage.values[GitHubGistService.accessTokenKey],
      isNot('ghu_access'),
    );
    expect(
      deobfuscateCredential(
        storage.values[GitHubGistService.accessTokenKey]?.toString(),
      ),
      'ghu_access',
    );
  });

  test('上传备份时创建私密 Gist，并在清单中记录分片与校验值', () async {
    final storage = _MemoryStorage()
      ..values[GitHubGistService.accessTokenKey] = obfuscateCredential('token');
    final bytes = Uint8List.fromList(
      List.generate(1500, (index) => index % 256),
    );
    late Map<String, dynamic> payload;
    final client = MockClient((request) async {
      if (request.url.path == '/gists' && request.method == 'POST') {
        payload = jsonDecode(request.body) as Map<String, dynamic>;
        final description = payload['description'].toString();
        return _json({
          'id': 'gist-id',
          'description': description,
          'created_at': '2026-11-15T08:00:00Z',
          'updated_at': '2026-11-15T08:00:00Z',
          'files': {
            GitHubGistService.manifestFileName: {'size': 200},
            'LiKeCheng.part001.b64': {'size': 2000},
          },
        }, status: 201);
      }
      return _json({'message': 'unexpected'}, status: 500);
    });
    final service = GitHubGistService(client: client, storage: storage);

    final version = await service.uploadBackup(
      bytes: bytes,
      fileName: 'LiKeCheng-backup.likecheng',
      passwordProtected: true,
    );

    expect(payload['public'], isFalse);
    final files = payload['files'] as Map<String, dynamic>;
    final manifest = jsonDecode(
      (files[GitHubGistService.manifestFileName]
              as Map<String, dynamic>)['content']
          .toString(),
    );
    expect(manifest['chunk_count'], 1);
    expect(manifest['sha256'], sha256.convert(bytes).toString());
    expect(version.passwordProtected, isTrue);
    expect(version.fileName, 'LiKeCheng-backup.likecheng');
  });

  test('从 Gist 下载分片后校验并还原原始备份', () async {
    final storage = _MemoryStorage()
      ..values[GitHubGistService.accessTokenKey] = obfuscateCredential('token');
    final bytes = Uint8List.fromList(
      List.generate(1800, (index) => index % 251),
    );
    final encoded = base64Encode(bytes);
    final manifest = jsonEncode({
      'chunk_count': 2,
      'byte_length': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
    });
    final split = encoded.length ~/ 2;
    final gist = {
      'id': 'gist-id',
      'description':
          '${GitHubGistService.descriptionPrefix}'
          '2026-11-15T08:00:00.000Z|LiKeCheng-backup.likecheng|0',
      'created_at': '2026-11-15T08:00:00Z',
      'updated_at': '2026-11-15T08:00:00Z',
      'files': {
        'LiKeCheng.manifest.json': {
          'size': manifest.length,
          'truncated': false,
          'content': manifest,
        },
        'LiKeCheng.part001.b64': {
          'size': split,
          'truncated': false,
          'content': encoded.substring(0, split),
        },
        'LiKeCheng.part002.b64': {
          'size': encoded.length - split,
          'truncated': false,
          'content': encoded.substring(split),
        },
      },
    };
    final client = MockClient((request) async {
      if (request.url.path == '/gists') return _json([gist]);
      if (request.url.path == '/gists/gist-id') return _json(gist);
      return _json({'message': 'unexpected'}, status: 500);
    });
    final service = GitHubGistService(client: client, storage: storage);

    final versions = await service.listBackups();
    final restored = await service.downloadBackup(versions.single);

    expect(versions.single.fileName, 'LiKeCheng-backup.likecheng');
    expect(restored, bytes);
  });

  test('超过 8 MB 的备份在发起网络请求前拒绝', () async {
    final storage = _MemoryStorage()
      ..values[GitHubGistService.accessTokenKey] = obfuscateCredential('token');
    final service = GitHubGistService(
      client: MockClient((_) async => _json({})),
      storage: storage,
    );

    await expectLater(
      service.uploadBackup(
        bytes: Uint8List(GitHubGistService.maxBackupBytes + 1),
        fileName: 'large.likecheng',
        passwordProtected: false,
      ),
      throwsA(
        isA<GitHubGistException>().having(
          (error) => error.message,
          'message',
          contains('超过 8 MB'),
        ),
      ),
    );
  });
}
