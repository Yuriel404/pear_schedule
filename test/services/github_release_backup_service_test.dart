import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';
import 'package:njust_schedule/services/github_release_backup_service.dart';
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

const _repository = GitHubBackupRepository(
  id: 42,
  owner: 'likecheng-user',
  name: 'private-schedule-backup',
  private: true,
  defaultBranch: 'main',
);

_MemoryStorage _authorizedStorage({GitHubBackupRepository? repository}) {
  final storage = _MemoryStorage()
    ..values[GitHubReleaseBackupService.accessTokenKey] = obfuscateCredential(
      'token',
    );
  if (repository != null) {
    storage.values[GitHubReleaseBackupService.selectedRepositoryKey] =
        jsonEncode(repository.toJson());
  }
  return storage;
}

void main() {
  test('通过网关浏览器授权连接，并只保存混淆后的令牌', () async {
    final storage = _MemoryStorage();
    final client = MockClient((request) async {
      if (request.url.host == 'gateway.test' && request.url.path == '/') {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        expect(payload['provider'], 'github');
        expect(payload['grant_type'], 'authorization_code');
        expect(payload['code'], 'github-code');
        expect(
          payload['code_verifier'],
          storage.values[GitHubReleaseBackupService.oauthVerifierKey],
        );
        return _json({
          'success': true,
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
    final service = GitHubReleaseBackupService(
      client: client,
      storage: storage,
      gatewayUrl: 'https://gateway.test/',
    );

    final authorization = await service.authorizationUri();
    final state = authorization.queryParameters['state']!;
    final challenge = authorization.queryParameters['code_challenge']!;
    final verifier =
        storage.values[GitHubReleaseBackupService.oauthVerifierKey]!;
    final user = await service.completeBrowserAuthorization(
      Uri.parse('likecheng://oauth/github?code=github-code&state=$state'),
    );

    expect(authorization.path, '/github/authorize');
    expect(
      challenge,
      base64Url
          .encode(sha256.convert(utf8.encode(verifier.toString())).bytes)
          .replaceAll('=', ''),
    );
    expect(user.displayName, '梨课程用户');
    expect(
      storage.values[GitHubReleaseBackupService.accessTokenKey],
      isNot('ghu_access'),
    );
  });

  test('只列出 GitHub App 可访问的私有仓库', () async {
    final service = GitHubReleaseBackupService(
      storage: _authorizedStorage(),
      client: MockClient((request) async {
        if (request.url.path == '/user/installations') {
          return _json({
            'total_count': 1,
            'installations': [
              {'id': 7},
            ],
          });
        }
        if (request.url.path == '/user/installations/7/repositories') {
          return _json({
            'total_count': 2,
            'repositories': [
              {
                'id': 42,
                'name': 'private-schedule-backup',
                'private': true,
                'default_branch': 'main',
                'owner': {'login': 'likecheng-user'},
              },
              {
                'id': 43,
                'name': 'public-repo',
                'private': false,
                'default_branch': 'main',
                'owner': {'login': 'likecheng-user'},
              },
            ],
          });
        }
        return _json({'message': 'unexpected'}, status: 500);
      }),
    );

    final repositories = await service.listPrivateRepositories();

    expect(repositories.map((item) => item.fullName), [
      'likecheng-user/private-schedule-backup',
    ]);
  });

  test('访问令牌过期后通过网关刷新', () async {
    final storage = _MemoryStorage()
      ..values[GitHubReleaseBackupService.accessTokenKey] = obfuscateCredential(
        'expired-token',
      )
      ..values[GitHubReleaseBackupService.refreshTokenKey] =
          obfuscateCredential('refresh-token')
      ..values[GitHubReleaseBackupService.accessExpiresAtKey] =
          DateTime.now().millisecondsSinceEpoch / 1000 - 1;
    final service = GitHubReleaseBackupService(
      storage: storage,
      gatewayUrl: 'https://gateway.test/',
      client: MockClient((request) async {
        if (request.url.host == 'gateway.test') {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          expect(payload['provider'], 'github');
          expect(payload['grant_type'], 'refresh_token');
          expect(payload['refresh_token'], 'refresh-token');
          return _json({
            'success': true,
            'access_token': 'fresh-token',
            'refresh_token': 'fresh-refresh-token',
            'expires_in': 28800,
            'refresh_token_expires_in': 15897600,
          });
        }
        if (request.url.path == '/user') {
          expect(request.headers['Authorization'], 'Bearer fresh-token');
          return _json({
            'login': 'likecheng-user',
            'name': '梨课程用户',
            'avatar_url': '',
          });
        }
        return _json({'message': 'unexpected'}, status: 500);
      }),
    );

    final user = await service.fetchUser();

    expect(user.login, 'likecheng-user');
    expect(
      deobfuscateCredential(
        storage.values[GitHubReleaseBackupService.accessTokenKey]?.toString(),
      ),
      'fresh-token',
    );
  });

  test('网关配置提供 GitHub App 私有仓库安装入口', () async {
    final service = GitHubReleaseBackupService(
      storage: _MemoryStorage(),
      gatewayUrl: 'https://gateway.test/',
      client: MockClient((request) async {
        expect(request.url.queryParameters['action'], 'github_config');
        return _json({
          'success': true,
          'install_url': 'https://github.com/apps/likecheng/installations/new',
        });
      }),
    );

    final uri = await service.installationUri();

    expect(
      uri.toString(),
      'https://github.com/apps/likecheng/installations/new',
    );
  });

  test('显式创建私有备份仓库并自动初始化默认分支', () async {
    Map<String, dynamic>? payload;
    final service = GitHubReleaseBackupService(
      storage: _authorizedStorage(),
      client: MockClient((request) async {
        if (request.url.path == '/user/repos' && request.method == 'POST') {
          payload = jsonDecode(request.body) as Map<String, dynamic>;
          return _json({
            'id': 42,
            'name': 'likecheng-backup',
            'private': true,
            'default_branch': 'main',
            'owner': {'login': 'likecheng-user'},
          }, status: 201);
        }
        return _json({'message': 'unexpected'}, status: 500);
      }),
    );

    final repository = await service.createPrivateRepository(
      ownerLogin: 'likecheng-user',
    );

    expect(payload!['private'], isTrue);
    expect(payload!['auto_init'], isTrue);
    expect(payload!['has_issues'], isFalse);
    expect(repository.fullName, 'likecheng-user/likecheng-backup');
    expect(repository.private, isTrue);
  });

  test('仓库重名时回退到 App 已授权的同名私有仓库', () async {
    final service = GitHubReleaseBackupService(
      storage: _authorizedStorage(),
      client: MockClient((request) async {
        if (request.url.path == '/user/repos') {
          return _json({'message': 'Repository creation failed'}, status: 422);
        }
        if (request.url.path == '/user/installations') {
          return _json({
            'installations': [
              {'id': 7},
            ],
          });
        }
        if (request.url.path == '/user/installations/7/repositories') {
          return _json({
            'repositories': [
              {
                'id': 42,
                'name': 'likecheng-backup',
                'private': true,
                'default_branch': 'main',
                'owner': {'login': 'likecheng-user'},
              },
            ],
          });
        }
        return _json({'message': 'unexpected'}, status: 500);
      }),
    );

    final repository = await service.createPrivateRepository(
      ownerLogin: 'likecheng-user',
    );

    expect(repository.fullName, 'likecheng-user/likecheng-backup');
    expect(repository.private, isTrue);
  });

  test('创建仓库遇到 403 时保留授权并显示 GitHub 原始错误', () async {
    final storage = _authorizedStorage()
      ..values[GitHubReleaseBackupService.refreshTokenKey] =
          obfuscateCredential('refresh-token');
    final service = GitHubReleaseBackupService(
      storage: storage,
      client: MockClient(
        (_) async => _json({'message': 'Resource not accessible'}, status: 403),
      ),
    );

    await expectLater(
      service.createPrivateRepository(ownerLogin: 'likecheng-user'),
      throwsA(
        isA<GitHubBackupException>()
            .having((error) => error.statusCode, 'statusCode', 403)
            .having(
              (error) => error.message,
              'message',
              allOf(contains('Resource not accessible'), contains('批准最新权限')),
            ),
      ),
    );
    expect(
      storage.getString(GitHubReleaseBackupService.accessTokenKey),
      isNotNull,
    );
    expect(
      storage.getString(GitHubReleaseBackupService.refreshTokenKey),
      isNotNull,
    );
  });

  test('上传时先建草稿 Release，再上传二进制资产并发布', () async {
    final bytes = Uint8List.fromList(List.generate(256, (index) => index));
    Map<String, dynamic>? releasePayload;
    var uploaded = false;
    var published = false;
    final service = GitHubReleaseBackupService(
      storage: _authorizedStorage(repository: _repository),
      client: MockClient((request) async {
        if (request.url.path ==
                '/repos/likecheng-user/private-schedule-backup/releases' &&
            request.method == 'POST') {
          releasePayload = jsonDecode(request.body) as Map<String, dynamic>;
          return _json({
            'id': 100,
            'tag_name': releasePayload!['tag_name'],
            'upload_url':
                'https://uploads.github.test/repos/likecheng-user/private-schedule-backup/releases/100/assets{?name,label}',
            'body': releasePayload!['body'],
            'created_at': '2026-11-15T08:00:00Z',
            'assets': [],
          }, status: 201);
        }
        if (request.url.host == 'uploads.github.test') {
          uploaded = true;
          expect(request.bodyBytes, bytes);
          expect(request.url.queryParameters['name'], endsWith('.likecheng'));
          return _json({
            'id': 200,
            'name': request.url.queryParameters['name'],
            'size': bytes.length,
            'state': 'uploaded',
            'digest': 'sha256:${sha256.convert(bytes)}',
          }, status: 201);
        }
        if (request.url.path ==
                '/repos/likecheng-user/private-schedule-backup/releases/100' &&
            request.method == 'PATCH') {
          published = jsonDecode(request.body)['draft'] == false;
          return _json({
            'id': 100,
            'tag_name': releasePayload!['tag_name'],
            'body': releasePayload!['body'],
            'published_at': '2026-11-15T08:00:01Z',
            'assets': [
              {
                'id': 200,
                'name': 'LiKeCheng-20261115-080000.likecheng',
                'size': bytes.length,
                'state': 'uploaded',
                'digest': 'sha256:${sha256.convert(bytes)}',
              },
            ],
          });
        }
        return _json({'message': 'unexpected'}, status: 500);
      }),
    );

    final version = await service.uploadBackup(
      bytes: bytes,
      fileName: 'LiKeCheng-20261115-080000.likecheng',
      passwordProtected: true,
    );

    expect(releasePayload!['draft'], isTrue);
    expect(uploaded, isTrue);
    expect(published, isTrue);
    expect(version.assetId, 200);
    expect(version.passwordProtected, isTrue);
    expect(version.digest, 'sha256:${sha256.convert(bytes)}');
  });

  test('恢复时读取版本并通过 API 下载私有 Release 资产', () async {
    final bytes = Uint8List.fromList(List.generate(512, (index) => index));
    final digest = sha256.convert(bytes).toString();
    final body =
        '${GitHubReleaseBackupService.releaseMarkerPrefix}'
        '2026-11-15T08:00:00.000Z|0';
    final service = GitHubReleaseBackupService(
      storage: _authorizedStorage(repository: _repository),
      client: MockClient((request) async {
        if (request.url.path ==
            '/repos/likecheng-user/private-schedule-backup/releases') {
          return _json([
            {
              'id': 100,
              'tag_name': 'likecheng-backup-1',
              'body': body,
              'published_at': '2026-11-15T08:00:01Z',
              'assets': [
                {
                  'id': 200,
                  'name': 'LiKeCheng-backup.likecheng',
                  'size': bytes.length,
                  'state': 'uploaded',
                  'digest': 'sha256:$digest',
                },
              ],
            },
          ]);
        }
        if (request.url.path ==
            '/repos/likecheng-user/private-schedule-backup/releases/assets/200') {
          return http.Response(
            '',
            302,
            headers: {
              'location': 'https://objects.github.test/backup.likecheng',
            },
          );
        }
        if (request.url.host == 'objects.github.test') {
          return http.Response.bytes(bytes, 200);
        }
        return _json({'message': 'unexpected'}, status: 500);
      }),
    );

    final versions = await service.listBackups();
    final restored = await service.downloadBackup(versions.single);

    expect(versions.single.fileName, 'LiKeCheng-backup.likecheng');
    expect(restored, bytes);
  });

  test('没有选择私有仓库时拒绝上传', () async {
    final service = GitHubReleaseBackupService(
      storage: _authorizedStorage(),
      client: MockClient((_) async => _json({})),
    );

    await expectLater(
      service.uploadBackup(
        bytes: Uint8List.fromList([1]),
        fileName: 'backup.likecheng',
        passwordProtected: false,
      ),
      throwsA(
        isA<GitHubBackupException>().having(
          (error) => error.message,
          'message',
          contains('选择 GitHub 私有备份仓库'),
        ),
      ),
    );
  });

  test('清除授权会删除本地令牌和已选仓库', () async {
    final storage = _authorizedStorage(repository: _repository);
    final service = GitHubReleaseBackupService(
      storage: storage,
      client: MockClient((_) async => _json({})),
    );

    await service.disconnect();

    expect(
      storage.getString(GitHubReleaseBackupService.accessTokenKey),
      isNull,
    );
    expect(
      storage.getString(GitHubReleaseBackupService.refreshTokenKey),
      isNull,
    );
    expect(
      storage.getString(GitHubReleaseBackupService.selectedRepositoryKey),
      isNull,
    );
  });
}
