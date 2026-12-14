import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

import 'credential_obfuscation.dart';
import 'preferences_service.dart';

class GitHubBackupException implements Exception {
  const GitHubBackupException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class GitHubBackupUser {
  const GitHubBackupUser({
    required this.login,
    required this.name,
    required this.avatarUrl,
  });

  final String login;
  final String name;
  final String avatarUrl;

  String get displayName => name.isEmpty ? login : name;
}

class GitHubBackupRepository {
  const GitHubBackupRepository({
    required this.id,
    required this.owner,
    required this.name,
    required this.private,
    required this.defaultBranch,
  });

  final int id;
  final String owner;
  final String name;
  final bool private;
  final String defaultBranch;

  String get fullName => '$owner/$name';

  Map<String, Object?> toJson() => {
    'id': id,
    'owner': owner,
    'name': name,
    'private': private,
    'default_branch': defaultBranch,
  };

  static GitHubBackupRepository? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _asInt(raw['id']);
    final ownerRaw = raw['owner'];
    final owner = ownerRaw is Map
        ? ownerRaw['login']?.toString().trim() ?? ''
        : ownerRaw?.toString().trim() ?? '';
    final name = raw['name']?.toString().trim() ?? '';
    if (id <= 0 || owner.isEmpty || name.isEmpty) return null;
    return GitHubBackupRepository(
      id: id,
      owner: owner,
      name: name,
      private: raw['private'] == true,
      defaultBranch: raw['default_branch']?.toString().trim() ?? '',
    );
  }
}

class GitHubBackupVersion {
  const GitHubBackupVersion({
    required this.releaseId,
    required this.assetId,
    required this.tagName,
    required this.fileName,
    required this.createdAt,
    required this.passwordProtected,
    required this.size,
    required this.digest,
  });

  final int releaseId;
  final int assetId;
  final String tagName;
  final String fileName;
  final DateTime createdAt;
  final bool passwordProtected;
  final int size;
  final String digest;
}

/// 将梨课程完整备份存入用户选择的 GitHub 私有仓库 Release。
///
/// OAuth 使用梨课程网关完成浏览器授权和 PKCE 换票；仓库访问依赖用户把 GitHub
/// App 安装到目标私有仓库，并授予 Contents 读写权限。
class GitHubReleaseBackupService {
  GitHubReleaseBackupService({
    http.Client? client,
    PreferencesService? storage,
    String? gatewayUrl,
  }) : _client =
           client ?? managedHttpClient(lane: 'transfer', label: 'GitHub 备份'),
       _storage = storage ?? SharedPreferencesService(),
       _gatewayUrl = _normalizeGatewayUrl(gatewayUrl ?? defaultGatewayUrl);

  static const String defaultGatewayUrl = String.fromEnvironment(
    'GITHUB_OAUTH_GATEWAY_URL',
    defaultValue: 'https://oauth-gateway.njust.wiki/',
  );
  static const String accessTokenKey = 'github_release_access_token';
  static const String refreshTokenKey = 'github_release_refresh_token';
  static const String accessExpiresAtKey = 'github_release_access_expires_at';
  static const String refreshExpiresAtKey = 'github_release_refresh_expires_at';
  static const String oauthStateKey = 'github_release_oauth_state';
  static const String oauthVerifierKey = 'github_release_oauth_verifier';
  static const String selectedRepositoryKey =
      'github_release_selected_repository';
  static const String releaseMarkerPrefix = 'LiKeCheng release backup|v1|';
  static const String defaultRepositoryName = 'likecheng-backup';
  static const int maxBackupBytes = 100 * 1024 * 1024;
  static const String _apiVersion = '2026-03-10';
  static const String _userAgent = 'LiKeCheng';
  static final Uri _apiBase = Uri.https('api.github.com', '/');

  final http.Client _client;
  final PreferencesService _storage;
  final String _gatewayUrl;
  String? _accessTokenOverride;

  bool get isConfigured => _gatewayUrl.isNotEmpty;

  Future<PreferencesService> get _prefs => _storage.open();

  Future<bool> hasSavedAuthorization() async {
    if ((_accessTokenOverride?.trim() ?? '').isNotEmpty) return true;
    final prefs = await _prefs;
    return [
      prefs.getString(accessTokenKey),
      prefs.getString(refreshTokenKey),
    ].any((value) => deobfuscateCredential(value)?.isNotEmpty ?? false);
  }

  Future<Uri> authorizationUri() async {
    if (!isConfigured) {
      throw const GitHubBackupException('GitHub 授权网关尚未配置');
    }
    final state = _randomToken(32);
    final verifier = _randomToken(64);
    final challenge = base64Url
        .encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    final prefs = await _prefs;
    await prefs.setString(oauthStateKey, state);
    await prefs.setString(oauthVerifierKey, verifier);
    return Uri.parse(_gatewayUrl)
        .resolve('github/authorize')
        .replace(
          queryParameters: {'state': state, 'code_challenge': challenge},
        );
  }

  Future<GitHubBackupUser> completeBrowserAuthorization(Uri callback) async {
    final code = callback.queryParameters['code']?.trim() ?? '';
    final state = callback.queryParameters['state']?.trim() ?? '';
    if (code.isEmpty) {
      throw const GitHubBackupException('GitHub 未返回授权码');
    }
    final prefs = await _prefs;
    final expectedState = prefs.getString(oauthStateKey) ?? '';
    final verifier = prefs.getString(oauthVerifierKey) ?? '';
    if (expectedState.isEmpty || state != expectedState || verifier.isEmpty) {
      throw const GitHubBackupException('GitHub 授权状态校验失败，请重新连接');
    }
    final data = await _gatewayTokenRequest({
      'provider': 'github',
      'grant_type': 'authorization_code',
      'code': code,
      'code_verifier': verifier,
    }, operation: '完成 GitHub 授权');
    await _saveTokens(data);
    await prefs.remove(oauthStateKey);
    await prefs.remove(oauthVerifierKey);
    return fetchUser();
  }

  Future<GitHubBackupUser> fetchUser() async {
    final data = await _requestJson(
      'GET',
      _apiUri('user'),
      operation: '读取 GitHub 用户',
    );
    if (data is! Map) {
      throw const GitHubBackupException('GitHub 返回了无效的用户信息');
    }
    return GitHubBackupUser(
      login: data['login']?.toString().trim() ?? '',
      name: data['name']?.toString().trim() ?? '',
      avatarUrl: data['avatar_url']?.toString().trim() ?? '',
    );
  }

  Future<List<GitHubBackupRepository>> listPrivateRepositories() async {
    final installations = await _requestJson(
      'GET',
      _apiUri('user/installations', {'per_page': '100'}),
      operation: '读取 GitHub App 安装',
    );
    if (installations is! Map) return const [];
    final rawInstallations = installations['installations'];
    if (rawInstallations is! List) return const [];
    final repositories = <int, GitHubBackupRepository>{};
    for (final rawInstallation in rawInstallations) {
      if (rawInstallation is! Map) continue;
      final installationId = _asInt(rawInstallation['id']);
      if (installationId <= 0) continue;
      final data = await _requestJson(
        'GET',
        _apiUri('user/installations/$installationId/repositories', {
          'per_page': '100',
        }),
        operation: '读取 GitHub 私有仓库',
      );
      if (data is! Map || data['repositories'] is! List) continue;
      for (final raw in data['repositories'] as List) {
        final repository = GitHubBackupRepository.fromJson(raw);
        if (repository == null || !repository.private) continue;
        repositories[repository.id] = repository;
      }
    }
    final result = repositories.values.toList()
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );
    return result;
  }

  Future<GitHubBackupRepository?> selectedRepository() async {
    final prefs = await _prefs;
    final raw = prefs.getString(selectedRepositoryKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return GitHubBackupRepository.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> selectRepository(GitHubBackupRepository repository) async {
    if (!repository.private) {
      throw const GitHubBackupException('备份仓库必须是私有仓库');
    }
    final prefs = await _prefs;
    await prefs.setString(
      selectedRepositoryKey,
      jsonEncode(repository.toJson()),
    );
  }

  Future<GitHubBackupRepository> createPrivateRepository({
    required String ownerLogin,
    String name = defaultRepositoryName,
  }) async {
    final normalizedName = name.trim();
    if (!RegExp(r'^[A-Za-z0-9._-]{1,100}$').hasMatch(normalizedName)) {
      throw const GitHubBackupException('GitHub 仓库名称格式不正确');
    }
    try {
      final data = await _requestJson(
        'POST',
        _apiUri('user/repos'),
        operation: '创建 GitHub 私有仓库',
        body: {
          'name': normalizedName,
          'description': 'LiKeCheng private backup repository',
          'private': true,
          'auto_init': true,
          'has_issues': false,
          'has_projects': false,
          'has_wiki': false,
          'has_discussions': false,
        },
      );
      final repository = GitHubBackupRepository.fromJson(data);
      if (repository == null || !repository.private) {
        throw const GitHubBackupException('GitHub 未返回有效的私有仓库信息');
      }
      return repository;
    } on GitHubBackupException catch (error) {
      if (error.statusCode == 403) {
        throw GitHubBackupException(
          '${error.message}\n'
          '请在 GitHub App 安装设置中批准最新权限，然后重新连接梨课程再创建仓库',
          statusCode: 403,
        );
      }
      if (error.statusCode != 422) rethrow;
      final repositories = await listPrivateRepositories();
      for (final repository in repositories) {
        if (repository.name.toLowerCase() == normalizedName.toLowerCase() &&
            repository.owner.toLowerCase() == ownerLogin.toLowerCase()) {
          return repository;
        }
      }
      throw const GitHubBackupException(
        '同名仓库已存在，但当前 GitHub App 无权访问；请把 App 安装到该仓库后重试',
        statusCode: 422,
      );
    }
  }

  Future<Uri?> installationUri() async {
    final configUri = Uri.parse(
      _gatewayUrl,
    ).replace(queryParameters: {'action': 'github_config'});
    final response = await _client.get(
      configUri,
      headers: const {'Accept': 'application/json', 'User-Agent': _userAgent},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    final data = _decodeMap(response.bodyBytes);
    final raw = data['install_url']?.toString().trim() ?? '';
    return raw.isEmpty ? null : Uri.tryParse(raw);
  }

  Future<GitHubBackupVersion> uploadBackup({
    required Uint8List bytes,
    required String fileName,
    required bool passwordProtected,
  }) async {
    if (bytes.isEmpty) {
      throw const GitHubBackupException('备份内容为空');
    }
    if (bytes.length > maxBackupBytes) {
      throw const GitHubBackupException('备份超过 100 MB，无法上传到 GitHub Release');
    }
    final repository = await _requiredRepository();
    final now = DateTime.now().toUtc();
    final tag = _releaseTag(now);
    final release = await _requestJson(
      'POST',
      _repoUri(repository, 'releases'),
      operation: '创建 GitHub Release',
      body: {
        'tag_name': tag,
        'name': '梨课程备份 ${_displayTime(now)}',
        'body': _releaseBody(
          createdAt: now,
          passwordProtected: passwordProtected,
        ),
        'draft': true,
        'prerelease': false,
      },
    );
    if (release is! Map) {
      throw const GitHubBackupException('GitHub 未返回有效的 Release');
    }
    final releaseId = _asInt(release['id']);
    final uploadUrl = release['upload_url']?.toString().trim() ?? '';
    if (releaseId <= 0 || uploadUrl.isEmpty) {
      throw const GitHubBackupException('GitHub Release 缺少上传地址');
    }
    final asset = await _uploadAsset(
      repository: repository,
      releaseId: releaseId,
      uploadUrl: uploadUrl,
      fileName: fileName,
      bytes: bytes,
    );
    final published = await _requestJson(
      'PATCH',
      _repoUri(repository, 'releases/$releaseId'),
      operation: '发布 GitHub Release',
      body: {'draft': false},
    );
    final resultRelease = published is Map ? published : release;
    final version = _versionFromRelease({
      ...resultRelease,
      'assets': [asset],
    });
    if (version == null) {
      throw const GitHubBackupException('GitHub Release 上传后缺少备份资产');
    }
    return version;
  }

  Future<List<GitHubBackupVersion>> listBackups() async {
    final repository = await _requiredRepository();
    final data = await _requestJson(
      'GET',
      _repoUri(repository, 'releases', {'per_page': '30'}),
      operation: '读取 GitHub Release 备份',
    );
    if (data is! List) return const [];
    final versions = <GitHubBackupVersion>[];
    for (final raw in data) {
      final version = _versionFromRelease(raw);
      if (version != null) versions.add(version);
    }
    versions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return versions;
  }

  Future<Uint8List> downloadBackup(GitHubBackupVersion version) async {
    final repository = await _requiredRepository();
    final token = await _accessToken();
    final request =
        http.Request(
            'GET',
            _repoUri(repository, 'releases/assets/${version.assetId}'),
          )
          ..followRedirects = false
          ..headers.addAll({
            'Accept': 'application/octet-stream',
            'Authorization': 'Bearer $token',
            'X-GitHub-Api-Version': _apiVersion,
            'User-Agent': _userAgent,
          });
    final response = await _client.send(request);
    final Uint8List bytes;
    if (response.statusCode == 302) {
      final location = response.headers['location'] ?? '';
      final uri = Uri.tryParse(location);
      if (uri == null) {
        throw const GitHubBackupException('GitHub 下载地址无效');
      }
      final download = await _client.get(uri);
      if (download.statusCode != 200) {
        throw GitHubBackupException(
          'GitHub 备份下载失败（HTTP ${download.statusCode}）',
          statusCode: download.statusCode,
        );
      }
      bytes = download.bodyBytes;
    } else if (response.statusCode == 200) {
      bytes = await response.stream.toBytes();
    } else {
      throw GitHubBackupException(
        'GitHub 备份下载失败（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
    if (version.size > 0 && bytes.length != version.size) {
      throw const GitHubBackupException('GitHub 备份长度校验失败');
    }
    final expectedDigest = _normalizeDigest(version.digest);
    if (expectedDigest.isNotEmpty &&
        sha256.convert(bytes).toString() != expectedDigest) {
      throw const GitHubBackupException('GitHub 备份 SHA-256 校验失败');
    }
    return bytes;
  }

  Future<void> disconnect() async {
    _accessTokenOverride = null;
    final prefs = await _prefs;
    for (final key in [
      accessTokenKey,
      refreshTokenKey,
      accessExpiresAtKey,
      refreshExpiresAtKey,
      oauthStateKey,
      oauthVerifierKey,
      selectedRepositoryKey,
    ]) {
      await prefs.remove(key);
    }
  }

  Future<GitHubBackupRepository> _requiredRepository() async {
    final repository = await selectedRepository();
    if (repository == null) {
      throw const GitHubBackupException('请先选择 GitHub 私有备份仓库');
    }
    return repository;
  }

  Future<Map<String, dynamic>> _uploadAsset({
    required GitHubBackupRepository repository,
    required int releaseId,
    required String uploadUrl,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final token = await _accessToken();
    final base = Uri.parse(uploadUrl.split('{').first);
    final uri = base.replace(queryParameters: {'name': fileName});
    final request = http.Request('POST', uri)
      ..headers.addAll({
        'Accept': 'application/vnd.github+json',
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/octet-stream',
        'X-GitHub-Api-Version': _apiVersion,
        'User-Agent': _userAgent,
      })
      ..bodyBytes = bytes;
    final response = await http.Response.fromStream(
      await _client.send(request),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GitHubBackupException(
        _errorMessage(response, '上传 GitHub Release 备份资产'),
        statusCode: response.statusCode,
      );
    }
    return _decodeMap(response.bodyBytes);
  }

  Future<Map<String, dynamic>> _gatewayTokenRequest(
    Map<String, Object?> fields, {
    required String operation,
  }) async {
    final response = await _client.post(
      Uri.parse(_gatewayUrl),
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'User-Agent': _userAgent,
      },
      body: jsonEncode(fields),
    );
    final data = _decodeMap(response.bodyBytes);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data['success'] == false) {
      final message = data['error']?.toString().trim() ?? '';
      throw GitHubBackupException(
        message.isEmpty ? '$operation失败（HTTP ${response.statusCode}）' : message,
        statusCode: response.statusCode,
      );
    }
    return data;
  }

  Future<void> _saveTokens(Map<String, dynamic> data) async {
    final accessToken = data['access_token']?.toString().trim() ?? '';
    if (accessToken.isEmpty) {
      throw const GitHubBackupException('GitHub 未返回访问令牌');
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
      throw const GitHubBackupException('请先连接 GitHub');
    }
    return accessToken;
  }

  Future<String> _refreshAccessToken() async {
    final prefs = await _prefs;
    final refreshToken =
        deobfuscateCredential(prefs.getString(refreshTokenKey)) ?? '';
    if (refreshToken.isEmpty) {
      await disconnect();
      throw const GitHubBackupException('GitHub 授权已过期，请重新连接');
    }
    final data = await _gatewayTokenRequest({
      'provider': 'github',
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
    }, operation: '刷新 GitHub 授权');
    await _saveTokens(data);
    return data['access_token']?.toString().trim() ?? '';
  }

  Future<Object?> _requestJson(
    String method,
    Uri uri, {
    required String operation,
    Object? body,
  }) async {
    final token = await _accessToken();
    final request = http.Request(method, uri)
      ..headers.addAll({
        'Accept': 'application/vnd.github+json',
        'Authorization': 'Bearer $token',
        'X-GitHub-Api-Version': _apiVersion,
        'User-Agent': _userAgent,
        if (body != null) 'Content-Type': 'application/json',
      })
      ..body = body == null ? '' : jsonEncode(body);
    final response = await http.Response.fromStream(
      await _client.send(request),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GitHubBackupException(
        _errorMessage(response, operation),
        statusCode: response.statusCode,
      );
    }
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      throw GitHubBackupException('$operation返回了无效的 JSON');
    }
  }

  GitHubBackupVersion? _versionFromRelease(Object? raw) {
    if (raw is! Map) return null;
    final body = raw['body']?.toString().trim() ?? '';
    if (!body.startsWith(releaseMarkerPrefix)) return null;
    final fields = body.split('|');
    if (fields.length < 4) return null;
    final createdAt =
        DateTime.tryParse(fields[2]) ??
        DateTime.tryParse(
          raw['published_at']?.toString() ??
              raw['created_at']?.toString() ??
              '',
        ) ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final passwordProtected = fields[3].trim() == '1';
    final assets = raw['assets'];
    if (assets is! List) return null;
    for (final rawAsset in assets) {
      if (rawAsset is! Map) continue;
      final name = rawAsset['name']?.toString().trim() ?? '';
      if (!name.endsWith('.likecheng')) continue;
      final releaseId = _asInt(raw['id']);
      final assetId = _asInt(rawAsset['id']);
      if (releaseId <= 0 || assetId <= 0) continue;
      final size = _asInt(rawAsset['size']);
      final digest = rawAsset['digest']?.toString().trim() ?? '';
      return GitHubBackupVersion(
        releaseId: releaseId,
        assetId: assetId,
        tagName: raw['tag_name']?.toString().trim() ?? '',
        fileName: name,
        createdAt: createdAt,
        passwordProtected: passwordProtected,
        size: size,
        digest: digest,
      );
    }
    return null;
  }

  Uri _apiUri(String path, [Map<String, String>? query]) {
    final uri = _apiBase.resolve(path);
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Uri _repoUri(
    GitHubBackupRepository repository,
    String suffix, [
    Map<String, String>? query,
  ]) {
    final path = 'repos/${repository.owner}/${repository.name}/$suffix';
    return _apiUri(path, query);
  }

  static String _releaseBody({
    required DateTime createdAt,
    required bool passwordProtected,
  }) {
    return '$releaseMarkerPrefix${createdAt.toIso8601String()}'
        '|${passwordProtected ? '1' : '0'}';
  }

  static String _normalizeDigest(String digest) {
    final value = digest.trim().toLowerCase();
    return value.startsWith('sha256:') ? value.substring(7) : value;
  }

  static String _releaseTag(DateTime now) {
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return 'likecheng-backup-$stamp-${_randomToken(6).toLowerCase()}';
  }

  static String _displayTime(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}';
  }

  static String _normalizeGatewayUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '';
    return value.endsWith('/') ? value : '$value/';
  }

  static String _randomToken(int length) {
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => alphabet[random.nextInt(alphabet.length)],
      growable: false,
    ).join();
  }

  static String _errorMessage(http.Response response, String operation) {
    var message = '';
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) message = decoded['message']?.toString().trim() ?? '';
    } catch (_) {}
    if (response.statusCode == 401) return 'GitHub 授权无效或已过期';
    if (response.statusCode == 403) {
      return message.isEmpty ? 'GitHub 拒绝访问（HTTP 403）' : 'GitHub 拒绝访问：$message';
    }
    if (response.statusCode == 404) {
      return 'GitHub 私有仓库不存在，或 App 未安装到该仓库';
    }
    return message.isEmpty
        ? '$operation失败（HTTP ${response.statusCode}）'
        : message;
  }
}

Map<String, dynamic> _decodeMap(List<int> bytes) {
  final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
  if (decoded is! Map) {
    throw const GitHubBackupException('GitHub 返回了无效的 JSON');
  }
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
