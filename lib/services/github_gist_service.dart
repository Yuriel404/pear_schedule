import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'credential_obfuscation.dart';
import 'preferences_service.dart';

class GitHubGistException implements Exception {
  const GitHubGistException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class GitHubGistUser {
  const GitHubGistUser({
    required this.login,
    required this.name,
    required this.avatarUrl,
  });

  final String login;
  final String name;
  final String avatarUrl;

  String get displayName => name.isEmpty ? login : name;
}

class GitHubDeviceAuthorization {
  const GitHubDeviceAuthorization({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresAt,
    required this.interval,
  });

  final String deviceCode;
  final String userCode;
  final Uri verificationUri;
  final DateTime expiresAt;
  final Duration interval;
}

class GitHubGistVersion {
  const GitHubGistVersion({
    required this.id,
    required this.fileName,
    required this.createdAt,
    required this.updatedAt,
    required this.passwordProtected,
    required this.size,
  });

  final String id;
  final String fileName;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool passwordProtected;
  final int size;
}

/// 把梨课程备份存入用户自己的 secret Gist。
///
/// 认证使用 GitHub App 的 OAuth Device Flow。客户端只内置公开的 Client ID，
/// 不包含 Client Secret。备份包沿用百度网盘渠道生成的加密 `.likecheng` 文件，
/// 不改变现有加密和口令流程。
class GitHubGistService {
  GitHubGistService({
    http.Client? client,
    PreferencesService? storage,
    String? clientId,
    Future<void> Function(Duration)? wait,
  }) : _client = client ?? http.Client(),
       _storage = storage ?? SharedPreferencesService(),
       _clientId = (clientId ?? defaultClientId).trim(),
       _wait = wait ?? Future<void>.delayed;

  static const String defaultClientId = String.fromEnvironment(
    'GITHUB_APP_CLIENT_ID',
  );
  static const String accessTokenKey = 'github_gist_access_token';
  static const String refreshTokenKey = 'github_gist_refresh_token';
  static const String accessExpiresAtKey = 'github_gist_access_expires_at';
  static const String refreshExpiresAtKey = 'github_gist_refresh_expires_at';
  static const String descriptionPrefix = 'LiKeCheng backup|v1|';
  static const int maxBackupBytes = 8 * 1024 * 1024;
  static const int chunkCharacters = 700 * 1024;
  static const String manifestFileName = 'LiKeCheng.manifest.json';
  static const String _apiVersion = '2022-11-28';
  static const String _userAgent = 'LiKeCheng';
  static final Uri _gistsUri = Uri.https('api.github.com', '/gists');
  static final Uri _deviceCodeUri = Uri.https(
    'github.com',
    '/login/device/code',
  );
  static final Uri _accessTokenUri = Uri.https(
    'github.com',
    '/login/oauth/access_token',
  );

  final http.Client _client;
  final PreferencesService _storage;
  final String _clientId;
  final Future<void> Function(Duration) _wait;
  String? _accessTokenOverride;

  bool get isConfigured => _clientId.isNotEmpty;

  Future<PreferencesService> get _prefs => _storage.open();

  Future<bool> hasSavedAuthorization() async {
    if ((_accessTokenOverride?.trim() ?? '').isNotEmpty) return true;
    final prefs = await _prefs;
    return [
      prefs.getString(accessTokenKey),
      prefs.getString(refreshTokenKey),
    ].any((value) => deobfuscateCredential(value)?.isNotEmpty ?? false);
  }

  Future<GitHubDeviceAuthorization> startDeviceAuthorization() async {
    if (!isConfigured) {
      throw const GitHubGistException('GitHub App 尚未配置');
    }
    final data = await _tokenRequest(
      {'client_id': _clientId, 'scope': 'offline_access'},
      operation: '申请 GitHub 设备授权',
      deviceCode: true,
    );
    final deviceCode = data['device_code']?.toString().trim() ?? '';
    final userCode = data['user_code']?.toString().trim() ?? '';
    final verificationUri = Uri.tryParse(
      data['verification_uri']?.toString().trim() ?? '',
    );
    final expiresIn = _asInt(data['expires_in']);
    final interval = _asInt(data['interval']);
    if (deviceCode.isEmpty ||
        userCode.isEmpty ||
        verificationUri == null ||
        expiresIn <= 0) {
      throw const GitHubGistException('GitHub 返回了无效的设备授权信息');
    }
    return GitHubDeviceAuthorization(
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUri: verificationUri,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      interval: Duration(seconds: interval <= 0 ? 5 : interval),
    );
  }

  Future<GitHubGistUser> pollAuthorization(
    GitHubDeviceAuthorization authorization, {
    bool Function()? isCancelled,
  }) async {
    var interval = authorization.interval;
    while (DateTime.now().isBefore(authorization.expiresAt)) {
      if (isCancelled?.call() ?? false) {
        throw const GitHubGistException('已取消 GitHub 授权');
      }
      await _wait(interval);
      if (isCancelled?.call() ?? false) {
        throw const GitHubGistException('已取消 GitHub 授权');
      }
      final data = await _tokenRequest({
        'client_id': _clientId,
        'device_code': authorization.deviceCode,
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
      }, operation: '检查 GitHub 授权');
      final accessToken = data['access_token']?.toString().trim() ?? '';
      if (accessToken.isNotEmpty) {
        await _saveTokens(data);
        return fetchUser();
      }
      final error = data['error']?.toString() ?? '';
      if (error == 'authorization_pending') continue;
      if (error == 'slow_down') {
        final seconds = _asInt(data['interval']);
        interval = Duration(
          seconds: seconds > 0 ? seconds : interval.inSeconds + 5,
        );
        continue;
      }
      if (error == 'expired_token') {
        throw const GitHubGistException('GitHub 授权码已过期，请重试');
      }
      if (error == 'access_denied') {
        throw const GitHubGistException('GitHub 授权已取消');
      }
      throw GitHubGistException(
        data['error_description']?.toString().trim().isNotEmpty == true
            ? data['error_description'].toString()
            : 'GitHub 授权失败${error.isEmpty ? '' : '（$error）'}',
      );
    }
    throw const GitHubGistException('GitHub 授权码已过期，请重试');
  }

  Future<GitHubGistUser> fetchUser() async {
    final data = await _requestJson(
      'GET',
      Uri.https('api.github.com', '/user'),
      operation: '读取 GitHub 用户',
    );
    if (data is! Map) {
      throw const GitHubGistException('GitHub 返回了无效的用户信息');
    }
    return GitHubGistUser(
      login: data['login']?.toString().trim() ?? '',
      name: data['name']?.toString().trim() ?? '',
      avatarUrl: data['avatar_url']?.toString().trim() ?? '',
    );
  }

  Future<GitHubGistVersion> uploadBackup({
    required Uint8List bytes,
    required String fileName,
    required bool passwordProtected,
  }) async {
    if (bytes.isEmpty) {
      throw const GitHubGistException('备份内容为空');
    }
    if (bytes.length > maxBackupBytes) {
      throw const GitHubGistException(
        '备份超过 8 MB，Gist 不适合保存过大的背景图，请改用百度网盘或本地备份',
      );
    }
    final encoded = base64Encode(bytes);
    final chunks = <String>[];
    for (var offset = 0; offset < encoded.length; offset += chunkCharacters) {
      final end = offset + chunkCharacters < encoded.length
          ? offset + chunkCharacters
          : encoded.length;
      chunks.add(encoded.substring(offset, end));
    }
    final now = DateTime.now().toUtc();
    final manifest = {
      'format': 'LiKeChengGistBackup',
      'version': 1,
      'file_name': fileName,
      'created_at': now.toIso8601String(),
      'password_protected': passwordProtected,
      'byte_length': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
      'chunk_count': chunks.length,
    };
    final files = <String, Object?>{
      manifestFileName: {'content': jsonEncode(manifest)},
      for (var index = 0; index < chunks.length; index++)
        _chunkFileName(index): {'content': chunks[index]},
    };
    final response = await _requestJson(
      'POST',
      _gistsUri,
      operation: '创建 GitHub Gist 备份',
      body: {
        'description': _descriptionFor(
          fileName: fileName,
          createdAt: now,
          passwordProtected: passwordProtected,
        ),
        'public': false,
        'files': files,
      },
    );
    final version = _versionFromGist(response);
    if (version == null) {
      throw const GitHubGistException('GitHub 创建 Gist 后未返回有效信息');
    }
    return version;
  }

  Future<List<GitHubGistVersion>> listBackups() async {
    final data = await _requestJson(
      'GET',
      _gistsUri.replace(queryParameters: {'per_page': '100'}),
      operation: '读取 GitHub Gist 备份',
    );
    if (data is! List) return const [];
    final versions = <GitHubGistVersion>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final version = _versionFromGist(raw);
      if (version != null) versions.add(version);
    }
    versions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return versions;
  }

  Future<Uint8List> downloadBackup(GitHubGistVersion version) async {
    final data = await _requestJson(
      'GET',
      Uri.https('api.github.com', '/gists/${version.id}'),
      operation: '读取 Gist 备份详情',
    );
    if (data is! Map || data['files'] is! Map) {
      throw const GitHubGistException('Gist 返回了无效的文件列表');
    }
    final files = data['files'] as Map;
    final manifestRaw = await _readGistFile(files, manifestFileName);
    if (manifestRaw.isEmpty) {
      throw const GitHubGistException('Gist 缺少备份清单');
    }
    final Object? decodedManifest;
    try {
      decodedManifest = jsonDecode(manifestRaw);
    } catch (_) {
      throw const GitHubGistException('Gist 备份清单已损坏');
    }
    if (decodedManifest is! Map) {
      throw const GitHubGistException('Gist 备份清单格式不正确');
    }
    final chunkCount = int.tryParse(
      decodedManifest['chunk_count']?.toString() ?? '',
    );
    final byteLength = int.tryParse(
      decodedManifest['byte_length']?.toString() ?? '',
    );
    final expectedDigest = decodedManifest['sha256']?.toString().trim() ?? '';
    if (chunkCount == null ||
        chunkCount <= 0 ||
        byteLength == null ||
        byteLength <= 0 ||
        expectedDigest.isEmpty) {
      throw const GitHubGistException('Gist 备份清单缺少必要字段');
    }
    final builder = StringBuffer();
    for (var index = 0; index < chunkCount; index++) {
      final content = await _readGistFile(files, _chunkFileName(index));
      if (content.isEmpty) {
        throw GitHubGistException('Gist 缺少备份分片 ${index + 1}');
      }
      builder.write(content);
    }
    final Uint8List bytes;
    try {
      bytes = Uint8List.fromList(base64Decode(builder.toString()));
    } catch (_) {
      throw const GitHubGistException('Gist 备份分片已损坏');
    }
    if (bytes.length != byteLength ||
        sha256.convert(bytes).toString() != expectedDigest) {
      throw const GitHubGistException('Gist 备份校验失败，请重新上传');
    }
    return bytes;
  }

  Future<void> disconnect() async {
    _accessTokenOverride = null;
    final prefs = await _prefs;
    await prefs.remove(accessTokenKey);
    await prefs.remove(refreshTokenKey);
    await prefs.remove(accessExpiresAtKey);
    await prefs.remove(refreshExpiresAtKey);
  }

  Future<void> _saveTokens(Map<String, dynamic> data) async {
    final accessToken = data['access_token']?.toString().trim() ?? '';
    if (accessToken.isEmpty) {
      throw const GitHubGistException('GitHub 未返回访问令牌');
    }
    final refreshToken = data['refresh_token']?.toString().trim() ?? '';
    final expiresIn = _asInt(data['expires_in']);
    final refreshExpiresIn = _asInt(data['refresh_token_expires_in']);
    final prefs = await _prefs;
    await prefs.setString(accessTokenKey, obfuscateCredential(accessToken));
    _accessTokenOverride = accessToken;
    if (refreshToken.isEmpty) {
      await prefs.remove(refreshTokenKey);
    } else {
      await prefs.setString(refreshTokenKey, obfuscateCredential(refreshToken));
    }
    if (expiresIn > 0) {
      await prefs.setDouble(
        accessExpiresAtKey,
        DateTime.now().millisecondsSinceEpoch / 1000 + expiresIn,
      );
    } else {
      await prefs.remove(accessExpiresAtKey);
    }
    if (refreshExpiresIn > 0) {
      await prefs.setDouble(
        refreshExpiresAtKey,
        DateTime.now().millisecondsSinceEpoch / 1000 + refreshExpiresIn,
      );
    } else {
      await prefs.remove(refreshExpiresAtKey);
    }
  }

  Future<String> _accessToken() async {
    final override = _accessTokenOverride?.trim() ?? '';
    if (override.isNotEmpty) return override;
    final prefs = await _prefs;
    var accessToken =
        deobfuscateCredential(prefs.getString(accessTokenKey)) ?? '';
    final expiresAt = prefs.getDouble(accessExpiresAtKey) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch / 1000;
    if (accessToken.isEmpty || (expiresAt > 0 && expiresAt <= now + 120)) {
      accessToken = await _refreshAccessToken();
    }
    if (accessToken.isEmpty) {
      throw const GitHubGistException('请先连接 GitHub');
    }
    return accessToken;
  }

  Future<String> _refreshAccessToken() async {
    final prefs = await _prefs;
    final refreshToken =
        deobfuscateCredential(prefs.getString(refreshTokenKey)) ?? '';
    if (refreshToken.isEmpty) {
      await disconnect();
      throw const GitHubGistException('GitHub 授权已过期，请重新连接');
    }
    final data = await _tokenRequest({
      'client_id': _clientId,
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
    }, operation: '刷新 GitHub 授权');
    final error = data['error']?.toString() ?? '';
    if (error.isNotEmpty) {
      await disconnect();
      throw const GitHubGistException('GitHub 授权已过期，请重新连接');
    }
    await _saveTokens(data);
    return data['access_token']?.toString().trim() ?? '';
  }

  Future<Map<String, dynamic>> _tokenRequest(
    Map<String, String> fields, {
    required String operation,
    bool deviceCode = false,
  }) async {
    final response = await _client.post(
      deviceCode ? _deviceCodeUri : _accessTokenUri,
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': _userAgent,
      },
      body: Uri(queryParameters: fields).query,
    );
    final data = _decodeMap(response.bodyBytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GitHubGistException(
        '$operation失败（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
    return data;
  }

  Future<Object?> _requestJson(
    String method,
    Uri uri, {
    required String operation,
    Object? body,
  }) async {
    final token = await _accessToken();
    final response = await _client
        .send(
          http.Request(method, uri)
            ..headers.addAll({
              'Accept': 'application/vnd.github+json',
              'Authorization': 'Bearer $token',
              'X-GitHub-Api-Version': _apiVersion,
              'User-Agent': _userAgent,
              if (body != null) 'Content-Type': 'application/json',
            })
            ..body = body == null ? '' : jsonEncode(body),
        )
        .then(http.Response.fromStream);
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    final Object? decoded;
    try {
      decoded = text.trim().isEmpty ? null : jsonDecode(text);
    } catch (_) {
      throw GitHubGistException(
        '$operation失败（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map
          ? decoded['message']?.toString().trim() ?? ''
          : '';
      if (response.statusCode == 401) {
        throw const GitHubGistException('GitHub 授权无效或已过期');
      }
      if (response.statusCode == 404) {
        throw const GitHubGistException('GitHub App 缺少 Gists 权限，或 Gist 不存在');
      }
      throw GitHubGistException(
        message.isEmpty ? '$operation失败（HTTP ${response.statusCode}）' : message,
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  Future<String> _readGistFile(Map files, String name) async {
    final raw = files[name];
    if (raw is! Map) return '';
    if (raw['truncated'] != true) {
      return raw['content']?.toString() ?? '';
    }
    final rawUrl = raw['raw_url']?.toString().trim() ?? '';
    if (rawUrl.isEmpty) {
      throw GitHubGistException('Gist 文件 $name 被截断且没有原始地址');
    }
    final token = await _accessToken();
    final response = await _client.get(
      Uri.parse(rawUrl),
      headers: {'Authorization': 'Bearer $token', 'User-Agent': _userAgent},
    );
    if (response.statusCode != 200) {
      throw GitHubGistException('读取 Gist 文件 $name 失败');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  GitHubGistVersion? _versionFromGist(Object? raw) {
    if (raw is! Map) return null;
    final description = raw['description']?.toString().trim() ?? '';
    if (!description.startsWith(descriptionPrefix)) return null;
    final fields = description.split('|');
    if (fields.length < 5) return null;
    final createdAt =
        DateTime.tryParse(fields[2]) ??
        DateTime.tryParse(raw['created_at']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final updatedAt =
        DateTime.tryParse(raw['updated_at']?.toString() ?? '') ?? createdAt;
    final files = raw['files'];
    var size = 0;
    if (files is Map) {
      for (final value in files.values) {
        if (value is Map) {
          size += int.tryParse(value['size']?.toString() ?? '') ?? 0;
        }
      }
    }
    return GitHubGistVersion(
      id: raw['id']?.toString() ?? '',
      fileName: fields[3].trim(),
      createdAt: createdAt,
      updatedAt: updatedAt,
      passwordProtected: fields[4].trim() == '1',
      size: size,
    );
  }

  static String _descriptionFor({
    required String fileName,
    required DateTime createdAt,
    required bool passwordProtected,
  }) {
    return '$descriptionPrefix${createdAt.toIso8601String()}'
        '|$fileName|${passwordProtected ? '1' : '0'}';
  }

  static String _chunkFileName(int index) {
    return 'LiKeCheng.part${(index + 1).toString().padLeft(3, '0')}.b64';
  }
}

Map<String, dynamic> _decodeMap(List<int> bytes) {
  final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
  if (decoded is! Map) {
    throw const GitHubGistException('GitHub 返回了无效的 JSON');
  }
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
