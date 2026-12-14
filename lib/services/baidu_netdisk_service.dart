import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

import 'credential_obfuscation.dart';
import 'preferences_service.dart';

Map<String, Object?> _hashBaiduUpload(Uint8List bytes) {
  final blocks = <String>[];
  for (
    var offset = 0;
    offset < bytes.length;
    offset += BaiduNetdiskService.chunkSize
  ) {
    final end = min(offset + BaiduNetdiskService.chunkSize, bytes.length);
    blocks.add(
      md5.convert(Uint8List.sublistView(bytes, offset, end)).toString(),
    );
  }
  final sliceLength = min(bytes.length, 256 * 1024);
  return {
    'blocks': blocks,
    'whole': md5.convert(bytes).toString(),
    'slice': md5
        .convert(Uint8List.sublistView(bytes, 0, sliceLength))
        .toString(),
  };
}

class BaiduNetdiskException implements Exception {
  const BaiduNetdiskException(this.message, {this.errno});

  final String message;
  final int? errno;

  @override
  String toString() => message;
}

class BaiduNetdiskAuthException extends BaiduNetdiskException {
  const BaiduNetdiskAuthException(super.message, {super.errno});
}

class BaiduNetdiskConfig {
  const BaiduNetdiskConfig({required this.gatewayUrl, required this.appName});

  final String gatewayUrl;
  final String appName;

  String get rootPath => '/apps/$appName';
}

class BaiduNetdiskAccount {
  const BaiduNetdiskAccount({
    required this.name,
    required this.uk,
    required this.avatarUrl,
    required this.vipType,
    required this.totalBytes,
    required this.usedBytes,
    required this.freeBytes,
  });

  final String name;
  final int uk;
  final String avatarUrl;
  final int vipType;
  final int totalBytes;
  final int usedBytes;
  final int freeBytes;
}

enum BaiduCloudFileType { backup, background, metadata }

class BaiduCloudFile {
  const BaiduCloudFile({
    required this.fsId,
    required this.name,
    required this.path,
    required this.size,
    required this.modifiedAt,
    required this.type,
    this.thumbnailUrl = '',
  });

  final int fsId;
  final String name;
  final String path;
  final int size;
  final DateTime modifiedAt;
  final BaiduCloudFileType type;
  final String thumbnailUrl;
}

class BaiduBackupMetadata {
  const BaiduBackupMetadata({
    required this.appVersion,
    required this.createdAt,
    required this.hasBackground,
    required this.passwordProtected,
    required this.backgroundFile,
  });

  final String appVersion;
  final DateTime createdAt;
  final bool hasBackground;
  final bool passwordProtected;
  final String backgroundFile;

  factory BaiduBackupMetadata.fromJson(Map<String, dynamic> json) {
    return BaiduBackupMetadata(
      appVersion: json['app_version']?.toString().trim() ?? '',
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      hasBackground: json['has_background'] == true,
      passwordProtected: json['password_protected'] == true,
      backgroundFile: json['background_file']?.toString().trim() ?? '',
    );
  }
}

/// 云端 `.meta.json` 的最小字段集合。
///
/// 这里刻意不接受姓名、学号、网盘名称或 UK：元数据始终明文保存，只应包含
/// 恢复列表需要的技术信息。当前网盘账号由授权后的 `uinfo` 在线读取。
Map<String, Object?> buildBaiduBackupMetadata({
  required String appVersion,
  required DateTime createdAt,
  required bool hasBackground,
  required bool passwordProtected,
  required String backgroundFile,
}) {
  return {
    'app_version': appVersion,
    'created_at': createdAt.toIso8601String(),
    'has_background': hasBackground,
    'background_file': backgroundFile,
    'password_protected': passwordProtected,
  };
}

class BaiduBackupVersion {
  const BaiduBackupVersion({
    required this.file,
    required this.metadata,
    this.background,
  });

  final BaiduCloudFile file;
  final BaiduBackupMetadata? metadata;
  final BaiduCloudFile? background;
}

class BaiduRestoreCatalog {
  const BaiduRestoreCatalog({
    required this.versions,
    required this.backgrounds,
  });

  final List<BaiduBackupVersion> versions;
  final List<BaiduCloudFile> backgrounds;
}

class BaiduUploadProgress {
  const BaiduUploadProgress(this.label, this.fraction);

  final String label;
  final double? fraction;
}

typedef BaiduUploadProgressCallback =
    void Function(BaiduUploadProgress progress);

/// 百度网盘加密备份。
///
/// OAuth 的 client_secret 只在用户的 serverless 网关中存在；App 只接收
/// access_token / refresh_token。网盘文件 API 按官方文档直接调用。
class BaiduNetdiskService {
  BaiduNetdiskService({http.Client? client, PreferencesService? storage})
    : _client = client ?? managedHttpClient(lane: 'transfer', label: '百度网盘'),
      _storage = storage ?? SharedPreferencesService();

  static const String defaultGatewayUrl = String.fromEnvironment(
    'BAIDU_NETDISK_GATEWAY_URL',
    defaultValue: 'https://oauth-gateway.njust.wiki/',
  );
  static const int chunkSize = 4 * 1024 * 1024;
  static const String _userAgent = 'pan.baidu.com';

  static const String _gatewayKey = 'baidu_netdisk_gateway_url';
  static const String _appNameKey = 'baidu_netdisk_app_name';
  static const String _accessTokenKey = 'baidu_netdisk_access_token';
  static const String _refreshTokenKey = 'baidu_netdisk_refresh_token';
  static const String _expiresAtKey = 'baidu_netdisk_expires_at';
  static const String _oauthStateKey = 'baidu_netdisk_oauth_state';

  final http.Client _client;
  final PreferencesService _storage;
  String? _gatewayOverride;

  Future<PreferencesService> get _prefs => _storage.open();

  Future<String?> savedGatewayUrl() async {
    final override = _gatewayOverride?.trim() ?? '';
    if (override.isNotEmpty) return override;
    if (defaultGatewayUrl.trim().isNotEmpty) {
      return defaultGatewayUrl.trim();
    }
    final prefs = await _prefs;
    final stored = prefs.getString(_gatewayKey)?.trim() ?? '';
    return stored.isEmpty ? null : stored;
  }

  Future<bool> hasSavedAuthorization() async {
    final prefs = await _prefs;
    return [
      prefs.getString(_accessTokenKey),
      prefs.getString(_refreshTokenKey),
    ].any((value) => deobfuscateCredential(value)?.isNotEmpty ?? false);
  }

  Future<BaiduNetdiskConfig> configureGateway(String rawUrl) async {
    final normalized = _normalizeGatewayUrl(rawUrl);
    _gatewayOverride = normalized;
    final prefs = await _prefs;
    await prefs.setString(_gatewayKey, normalized);
    final config = await _fetchGatewayConfig(normalized);
    await prefs.setString(_appNameKey, config.appName);
    return config;
  }

  /// 生成一次性的 OAuth state，并返回网关授权入口。
  Future<Uri> authorizationUri() async {
    final gateway = await savedGatewayUrl();
    if (gateway == null || gateway.isEmpty) {
      throw const BaiduNetdiskException('请先配置百度网盘授权网关');
    }
    final config = await _fetchGatewayConfig(gateway);
    final state = _randomToken(24);
    final prefs = await _prefs;
    await prefs.setString(_oauthStateKey, state);
    await prefs.setString(_appNameKey, config.appName);
    return _gatewayUri(gateway, action: 'authorize', extra: {'state': state});
  }

  Future<void> completeAuthorization(Uri callback) async {
    final prefs = await _prefs;
    final expectedState = prefs.getString(_oauthStateKey) ?? '';
    final state = callback.queryParameters['state'] ?? '';
    final code = callback.queryParameters['code'] ?? '';
    if (code.isEmpty) {
      throw const BaiduNetdiskException('百度网盘未返回授权码');
    }
    if (expectedState.isEmpty || state != expectedState) {
      throw const BaiduNetdiskException('百度网盘授权状态校验失败，请重新连接');
    }
    final gateway = await savedGatewayUrl();
    if (gateway == null || gateway.isEmpty) {
      throw const BaiduNetdiskException('百度网盘授权网关已丢失，请重新配置');
    }
    await _exchangeToken(gateway, {
      'grant_type': 'authorization_code',
      'code': code,
    });
    await prefs.remove(_oauthStateKey);
  }

  Future<BaiduNetdiskAccount> fetchAccount() {
    return _withToken((token) async {
      final user = await _getJson(
        Uri.https('pan.baidu.com', '/rest/2.0/xpan/nas', {
          'method': 'uinfo',
          'access_token': token,
          'vip_version': 'v2',
        }),
        operation: '读取百度网盘账号',
      );
      final quota = await _getJson(
        Uri.https('pan.baidu.com', '/api/quota', {
          'access_token': token,
          'checkfree': '1',
          'checkexpire': '1',
        }),
        operation: '读取百度网盘容量',
      );
      final netdiskName = user['netdisk_name']?.toString().trim() ?? '';
      final baiduName = user['baidu_name']?.toString().trim() ?? '';
      final name = netdiskName.isNotEmpty ? netdiskName : baiduName;
      return BaiduNetdiskAccount(
        name: name.isEmpty ? '百度网盘用户' : name,
        uk: _asInt(user['uk']),
        avatarUrl: user['avatar_url']?.toString().trim() ?? '',
        vipType: _asInt(user['vip_type']),
        totalBytes: _asInt(quota['total']),
        usedBytes: _asInt(quota['used']),
        freeBytes: _asInt(quota['free']),
      );
    });
  }

  Future<String> uploadBackup({
    required Uint8List bytes,
    required String fileName,
    BaiduUploadProgressCallback? onProgress,
  }) => _uploadCloudFile(
    bytes: bytes,
    fileName: fileName,
    onProgress: onProgress,
  );

  Future<String> uploadBackground({
    required Uint8List bytes,
    required String fileName,
    BaiduUploadProgressCallback? onProgress,
  }) => _uploadCloudFile(
    bytes: bytes,
    fileName: fileName,
    onProgress: onProgress,
  );

  Future<String> uploadBackupMetadata({
    required String backupFileName,
    required Map<String, Object?> metadata,
  }) {
    return _uploadCloudFile(
      bytes: Uint8List.fromList(utf8.encode(jsonEncode(metadata))),
      fileName: '$backupFileName.meta.json',
    );
  }

  Future<String> _uploadCloudFile({
    required Uint8List bytes,
    required String fileName,
    BaiduUploadProgressCallback? onProgress,
  }) {
    if (bytes.isEmpty) {
      throw const BaiduNetdiskException('备份内容为空，无法上传');
    }
    return _withToken((token) async {
      final config = await _loadConfig();
      final safeName = fileName
          .replaceAll(RegExp(r'[/\\]'), '_')
          .replaceAll(RegExp(r'[\x00-\x1f]'), '')
          .trim();
      if (safeName.isEmpty) {
        throw const BaiduNetdiskException('备份文件名无效');
      }
      final path = '${config.rootPath}/$safeName';
      onProgress?.call(const BaiduUploadProgress('正在准备网盘目录', 0.02));
      await _ensureRootDirectory(config.rootPath, token);
      await _uploadFile(
        token: token,
        path: path,
        bytes: bytes,
        onProgress: onProgress,
      );
      return path;
    });
  }

  Future<List<BaiduCloudFile>> listCloudFiles() {
    return _withToken((token) async {
      final config = await _loadConfig();
      final data = await _getJson(
        Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
          'method': 'list',
          'access_token': token,
          'dir': config.rootPath,
          'order': 'time',
          'desc': '1',
          'start': '0',
          'limit': '100',
          'folder': '0',
          'web': '1',
        }),
        operation: '读取云端备份列表',
        allowMissingPath: true,
      );
      final list = data['list'];
      if (list is! List) return const <BaiduCloudFile>[];
      final backups = <BaiduCloudFile>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        if (_asInt(raw['isdir']) != 0) continue;
        final name = (raw['server_filename'] ?? raw['filename'] ?? '')
            .toString()
            .trim();
        final lower = name.toLowerCase();
        final isBackup =
            lower.endsWith('.likecheng') || lower.endsWith('.licourse');
        final isMetadata = lower.endsWith('.likecheng.meta.json');
        final isBackground =
            lower.startsWith('likecheng-background-') &&
            (lower.endsWith('.png') ||
                lower.endsWith('.jpg') ||
                lower.endsWith('.jpeg') ||
                lower.endsWith('.webp'));
        if (!isBackup && !isBackground && !isMetadata) {
          continue;
        }
        final path = raw['path']?.toString() ?? '${config.rootPath}/$name';
        final thumbs = raw['thumbs'];
        final thumbMap = thumbs is Map ? thumbs : const {};
        final thumbnailUrl =
            (thumbMap['url2'] ??
                    thumbMap['url1'] ??
                    thumbMap['url3'] ??
                    thumbMap['icon'] ??
                    '')
                .toString()
                .trim();
        backups.add(
          BaiduCloudFile(
            fsId: _asInt(raw['fs_id']),
            name: name,
            path: path,
            size: _asInt(raw['size']),
            modifiedAt: DateTime.fromMillisecondsSinceEpoch(
              _asInt(raw['server_mtime']) * 1000,
            ),
            type: isBackup
                ? BaiduCloudFileType.backup
                : isBackground
                ? BaiduCloudFileType.background
                : BaiduCloudFileType.metadata,
            thumbnailUrl: thumbnailUrl,
          ),
        );
      }
      backups.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      return backups;
    });
  }

  Future<List<BaiduBackupVersion>> listBackupVersions() async {
    return (await listRestoreCatalog()).versions;
  }

  Future<BaiduRestoreCatalog> listRestoreCatalog() async {
    final files = await listCloudFiles();
    final metadataFiles = <String, BaiduCloudFile>{
      for (final file in files)
        if (file.type == BaiduCloudFileType.metadata) file.path: file,
    };
    final backgroundFiles = <String, BaiduCloudFile>{
      for (final file in files)
        if (file.type == BaiduCloudFileType.background) file.name: file,
    };
    final versions = <BaiduBackupVersion>[];
    for (final file in files) {
      if (file.type != BaiduCloudFileType.backup) continue;
      BaiduBackupMetadata? metadata;
      final metadataFile = metadataFiles['${file.path}.meta.json'];
      if (metadataFile != null) {
        try {
          final raw = await downloadFile(metadataFile);
          metadata = BaiduBackupMetadata.fromJson(_decodeMap(raw));
        } catch (_) {
          // 元数据损坏时仍允许恢复备份本体。
        }
      }
      versions.add(
        BaiduBackupVersion(
          file: file,
          metadata: metadata,
          background: metadata?.backgroundFile.isEmpty ?? true
              ? null
              : backgroundFiles[metadata!.backgroundFile],
        ),
      );
    }
    return BaiduRestoreCatalog(
      versions: versions,
      backgrounds: [
        for (final file in files)
          if (file.type == BaiduCloudFileType.background) file,
      ],
    );
  }

  Future<Uint8List> downloadFile(BaiduCloudFile backup) {
    return _withToken((token) async {
      final dlink = await _resolveDownloadLink(token, backup);
      final uri = Uri.parse(dlink).replace(
        queryParameters: {
          ...Uri.parse(dlink).queryParameters,
          'access_token': token,
        },
      );
      final response = await _client.get(
        uri,
        headers: const {'User-Agent': _userAgent},
      );
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw BaiduNetdiskException('下载云端备份失败（HTTP ${response.statusCode}）');
      }
      final type = response.headers['content-type'] ?? '';
      if (type.contains('application/json')) {
        final data = _decodeMap(response.bodyBytes);
        _ensureApiOk(data, operation: '下载云端备份');
        throw const BaiduNetdiskException('百度网盘返回了非备份内容');
      }
      return response.bodyBytes;
    });
  }

  Future<String> _resolveDownloadLink(
    String token,
    BaiduCloudFile backup,
  ) async {
    final failures = <String>[];

    Future<String?> tryResolve(
      Future<Map<String, dynamic>> Function() load,
    ) async {
      try {
        final data = await load();
        final dlink = _findDlink(data);
        return dlink.isEmpty ? null : dlink;
      } on BaiduNetdiskAuthException {
        rethrow;
      } on BaiduNetdiskException catch (error) {
        failures.add(error.message);
        return null;
      }
    }

    final metaLink = await tryResolve(
      () => _getJson(
        Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
          'method': 'meta',
          'access_token': token,
          'path': backup.path,
          'dlink': '1',
        }),
        operation: '获取备份下载地址',
      ),
    );
    if (metaLink != null) return metaLink;

    final pathLink = await tryResolve(
      () => _postFormJson(
        Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
          'method': 'filemetas',
          'access_token': token,
        }),
        fields: {
          'target': jsonEncode([backup.path]),
          'dlink': '1',
          'blocks': '0',
          'media': '0',
        },
        operation: '按路径获取备份下载地址',
      ),
    );
    if (pathLink != null) return pathLink;

    if (backup.fsId > 0) {
      final fsidLink = await tryResolve(
        () => _getJson(
          Uri.https('pan.baidu.com', '/rest/2.0/xpan/multimedia', {
            'method': 'filemetas',
            'access_token': token,
            'fsids': jsonEncode([backup.fsId]),
            'dlink': '1',
          }),
          operation: '按文件 ID 获取备份下载地址',
        ),
      );
      if (fsidLink != null) return fsidLink;
    }

    throw BaiduNetdiskException(
      failures.isEmpty
          ? '百度网盘没有返回下载地址'
          : '百度网盘没有返回下载地址：${failures.toSet().join('；')}',
    );
  }

  String _findDlink(Object? value, [int depth = 0]) {
    if (depth > 5 || value == null) return '';
    if (value is Map) {
      final raw = value['dlink']?.toString().trim() ?? '';
      if (raw.isNotEmpty) {
        return raw.replaceAll(r'\u0026', '&').replaceAll('&amp;', '&');
      }
      for (final item in value.values) {
        final found = _findDlink(item, depth + 1);
        if (found.isNotEmpty) return found;
      }
    } else if (value is List) {
      for (final item in value) {
        final found = _findDlink(item, depth + 1);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  Future<void> disconnect() async {
    final prefs = await _prefs;
    await prefs.remove(_accessTokenKey);
    await prefs.remove(_refreshTokenKey);
    await prefs.remove(_expiresAtKey);
    await prefs.remove(_oauthStateKey);
  }

  Future<void> _uploadFile({
    required String token,
    required String path,
    required Uint8List bytes,
    BaiduUploadProgressCallback? onProgress,
  }) async {
    final blocks = _splitBlocks(bytes);
    onProgress?.call(const BaiduUploadProgress('正在校验备份内容', null));
    final hashes = await compute(_hashBaiduUpload, bytes);
    final blockMd5 = (hashes['blocks'] as List).cast<String>();
    final wholeMd5 = hashes['whole'] as String;
    final sliceMd5 = hashes['slice'] as String;
    onProgress?.call(const BaiduUploadProgress('正在创建上传任务', 0.1));
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final precreate = await _postFormJson(
      Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
        'method': 'precreate',
        'access_token': token,
      }),
      fields: {
        'path': path,
        'size': bytes.length.toString(),
        'isdir': '0',
        'autoinit': '1',
        'rtype': '3',
        'block_list': jsonEncode(blockMd5),
        'content-md5': wholeMd5,
        'slice-md5': sliceMd5,
        'local_ctime': now.toString(),
        'local_mtime': now.toString(),
      },
      operation: '创建百度网盘上传任务',
    );
    final uploadId = precreate['uploadid']?.toString() ?? '';
    if (uploadId.isEmpty) {
      throw const BaiduNetdiskException('百度网盘未返回上传任务 ID');
    }

    final locate = await _getJson(
      Uri.https('d.pcs.baidu.com', '/rest/2.0/pcs/file', {
        'method': 'locateupload',
        'appid': '250528',
        'access_token': token,
        'path': path,
        'uploadid': uploadId,
        'upload_version': '2.0',
      }),
      operation: '获取百度网盘上传域名',
    );
    final host = _pickUploadHost(locate);
    final required = _requiredBlockIndexes(
      precreate['block_list'],
      blocks.length,
    );
    onProgress?.call(const BaiduUploadProgress('正在获取上传节点', 0.16));
    for (var position = 0; position < required.length; position++) {
      final index = required[position];
      final fraction = 0.2 + 0.72 * (position / required.length);
      onProgress?.call(
        BaiduUploadProgress(
          '正在上传分片 ${position + 1}/${required.length}',
          fraction,
        ),
      );
      await _uploadBlock(
        token: token,
        host: host,
        path: path,
        uploadId: uploadId,
        index: index,
        bytes: blocks[index],
      );
      onProgress?.call(
        BaiduUploadProgress(
          '已上传分片 ${position + 1}/${required.length}',
          0.2 + 0.72 * ((position + 1) / required.length),
        ),
      );
    }

    onProgress?.call(const BaiduUploadProgress('正在完成云端备份', 0.96));
    final created = await _postFormJson(
      Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
        'method': 'create',
        'access_token': token,
      }),
      fields: {
        'path': path,
        'size': bytes.length.toString(),
        'isdir': '0',
        'rtype': '3',
        'uploadid': uploadId,
        'block_list': jsonEncode(blockMd5),
        'local_ctime': now.toString(),
        'local_mtime': now.toString(),
      },
      operation: '完成百度网盘备份上传',
    );
    _ensureApiOk(created, operation: '完成百度网盘备份上传');
    onProgress?.call(const BaiduUploadProgress('云端备份已完成', 1));
  }

  Future<void> _uploadBlock({
    required String token,
    required Uri host,
    required String path,
    required String uploadId,
    required int index,
    required Uint8List bytes,
  }) async {
    final uri = host.replace(
      path: '/rest/2.0/pcs/superfile2',
      queryParameters: {
        'method': 'upload',
        'access_token': token,
        'type': 'tmpfile',
        'path': path,
        'uploadid': uploadId,
        'partseq': '$index',
      },
    );
    final request = http.MultipartRequest('POST', uri)
      ..headers['User-Agent'] = _userAgent
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: 'part-$index'),
      );
    final response = await http.Response.fromStream(
      await _client.send(request),
    );
    final data = _decodeMap(response.bodyBytes);
    if (response.statusCode != 200) {
      throw BaiduNetdiskException(
        '备份分片 ${index + 1} 上传失败（HTTP ${response.statusCode}）',
      );
    }
    _ensureApiOk(data, operation: '上传百度网盘备份分片');
  }

  Future<void> _ensureRootDirectory(String path, String token) async {
    // rtype 必须为 0：百度网盘建目录时 rtype=1 不返回冲突，而是静默建一个
    // 带时间戳的同级目录（如 `/apps/梨课程_20261119_175223`）。目录本来就在，
    // 上传仍写回 `/apps/{应用名}`，那个多出来的目录就一直空着。
    await _postFormJson(
      Uri.https('pan.baidu.com', '/rest/2.0/xpan/file', {
        'method': 'create',
        'access_token': token,
      }),
      fields: {'path': path, 'size': '0', 'isdir': '1', 'rtype': '0'},
      operation: '创建百度网盘备份目录',
      acceptAlreadyExists: true,
    );
  }

  Future<T> _withToken<T>(Future<T> Function(String token) action) async {
    var token = await _accessToken();
    try {
      return await action(token);
    } on BaiduNetdiskAuthException {
      await _refreshAccessToken();
      token = await _accessToken();
      return action(token);
    }
  }

  Future<String> _accessToken() async {
    final prefs = await _prefs;
    var token = deobfuscateCredential(prefs.getString(_accessTokenKey)) ?? '';
    final expiresAt = prefs.getDouble(_expiresAtKey) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch / 1000;
    if (token.isEmpty || expiresAt <= now + 120) {
      await _refreshAccessToken();
      token =
          deobfuscateCredential((await _prefs).getString(_accessTokenKey)) ??
          '';
    }
    if (token.isEmpty) {
      throw const BaiduNetdiskAuthException('请先连接百度网盘');
    }
    return token;
  }

  Future<void> _refreshAccessToken() async {
    final prefs = await _prefs;
    final refreshToken =
        deobfuscateCredential(prefs.getString(_refreshTokenKey)) ?? '';
    if (refreshToken.isEmpty) {
      await disconnect();
      throw const BaiduNetdiskAuthException('百度网盘授权已过期，请重新连接');
    }
    final gateway = await savedGatewayUrl();
    if (gateway == null || gateway.isEmpty) {
      throw const BaiduNetdiskException('百度网盘授权网关已丢失，请重新配置');
    }
    try {
      await _exchangeToken(gateway, {
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      });
    } catch (_) {
      await disconnect();
      throw const BaiduNetdiskAuthException('百度网盘授权已过期，请重新连接');
    }
  }

  Future<void> _exchangeToken(String gateway, Map<String, Object?> body) async {
    final response = await _client.post(
      _gatewayUri(gateway),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final data = _decodeMap(response.bodyBytes);
    if (response.statusCode != 200 || data['success'] != true) {
      final error = data['error']?.toString().trim();
      throw BaiduNetdiskException(
        error?.isNotEmpty == true ? error! : '百度网盘授权失败',
      );
    }
    final accessToken = data['access_token']?.toString() ?? '';
    final refreshToken = data['refresh_token']?.toString() ?? '';
    final expiresIn = _asInt(data['expires_in']);
    if (accessToken.isEmpty || refreshToken.isEmpty || expiresIn <= 0) {
      throw const BaiduNetdiskException('百度网盘授权响应不完整');
    }
    final prefs = await _prefs;
    await prefs.setString(_accessTokenKey, obfuscateCredential(accessToken));
    await prefs.setString(_refreshTokenKey, obfuscateCredential(refreshToken));
    await prefs.setDouble(
      _expiresAtKey,
      DateTime.now().millisecondsSinceEpoch / 1000 + expiresIn,
    );
  }

  Future<BaiduNetdiskConfig> _loadConfig() async {
    final prefs = await _prefs;
    final gateway = await savedGatewayUrl();
    final appName = prefs.getString(_appNameKey)?.trim() ?? '';
    if (gateway == null || gateway.isEmpty) {
      throw const BaiduNetdiskException('请先配置百度网盘授权网关');
    }
    if (appName.isNotEmpty) {
      return BaiduNetdiskConfig(gatewayUrl: gateway, appName: appName);
    }
    final config = await _fetchGatewayConfig(gateway);
    await prefs.setString(_appNameKey, config.appName);
    return config;
  }

  Future<BaiduNetdiskConfig> _fetchGatewayConfig(String gateway) async {
    final response = await _client.get(
      _gatewayUri(gateway, action: 'config'),
      headers: const {'Accept': 'application/json'},
    );
    final data = _decodeMap(response.bodyBytes);
    if (response.statusCode != 200 || data['success'] != true) {
      final error = data['error']?.toString().trim();
      if (error == null || error.isEmpty) {
        throw const BaiduNetdiskException('云备份服务版本过旧，请重新部署工具目录中的百度网盘网关');
      }
      throw BaiduNetdiskException(error);
    }
    final appName = data['app_name']?.toString().trim() ?? '';
    if (appName.isEmpty) {
      throw const BaiduNetdiskException('百度网盘网关缺少 BAIDU_APP_NAME，请更新服务端配置');
    }
    return BaiduNetdiskConfig(gatewayUrl: gateway, appName: appName);
  }

  Future<Map<String, dynamic>> _getJson(
    Uri uri, {
    required String operation,
    bool allowMissingPath = false,
    Map<String, String>? headers,
  }) async {
    final response = await _client.get(
      uri,
      headers: {'User-Agent': _userAgent, ...?headers},
    );
    final data = _decodeMap(response.bodyBytes);
    if (response.statusCode != 200) {
      throw BaiduNetdiskException('$operation失败（HTTP ${response.statusCode}）');
    }
    _ensureApiOk(
      data,
      operation: operation,
      acceptMissingPath: allowMissingPath,
    );
    return data;
  }

  Future<Map<String, dynamic>> _postFormJson(
    Uri uri, {
    required Map<String, String> fields,
    required String operation,
    bool acceptAlreadyExists = false,
  }) async {
    final response = await _client.post(
      uri,
      headers: const {
        'User-Agent': _userAgent,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: Uri(queryParameters: fields).query,
    );
    final data = _decodeMap(response.bodyBytes);
    if (response.statusCode != 200) {
      throw BaiduNetdiskException('$operation失败（HTTP ${response.statusCode}）');
    }
    _ensureApiOk(
      data,
      operation: operation,
      acceptAlreadyExists: acceptAlreadyExists,
    );
    return data;
  }

  void _ensureApiOk(
    Map<String, dynamic> data, {
    required String operation,
    bool acceptMissingPath = false,
    bool acceptAlreadyExists = false,
  }) {
    final errno = _asInt(data['errno']);
    if (errno == 0) return;
    if (acceptAlreadyExists && errno == -8) return;
    if (acceptMissingPath && errno == -9) return;
    if (errno == -6 || errno == 31045) {
      throw BaiduNetdiskAuthException('$operation失败：百度网盘授权已失效', errno: errno);
    }
    final message =
        (data['show_msg'] ?? data['errmsg'] ?? data['error_msg'] ?? '')
            .toString()
            .trim();
    throw BaiduNetdiskException(
      message.isEmpty ? '$operation失败（错误码 $errno）' : '$operation失败：$message',
      errno: errno,
    );
  }

  Uri _gatewayUri(
    String gateway, {
    String? action,
    Map<String, String> extra = const {},
  }) {
    final base = Uri.parse(gateway);
    final queryParameters = <String, String>{...base.queryParameters, ...extra};
    if (action != null) queryParameters['action'] = action;
    return base.replace(queryParameters: queryParameters);
  }

  String _normalizeGatewayUrl(String rawUrl) {
    final raw = rawUrl.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !uri.hasScheme ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                const {
                  'localhost',
                  '127.0.0.1',
                  '10.0.2.2',
                }.contains(uri.host)))) {
      throw const BaiduNetdiskException(
        '网关地址必须是 HTTPS；本机调试可使用 localhost 或 10.0.2.2',
      );
    }
    return uri.replace(query: '', fragment: '').toString();
  }

  List<Uint8List> _splitBlocks(Uint8List bytes) {
    final blocks = <Uint8List>[];
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final end = min(offset + chunkSize, bytes.length);
      blocks.add(Uint8List.sublistView(bytes, offset, end));
    }
    return blocks;
  }

  List<int> _requiredBlockIndexes(Object? raw, int blockCount) {
    if (raw is! List || raw.isEmpty) return [0];
    final indexes = <int>[];
    for (final value in raw) {
      final index = _asInt(value);
      if (index >= 0 && index < blockCount) indexes.add(index);
    }
    return indexes.isEmpty ? [0] : indexes;
  }

  Uri _pickUploadHost(Map<String, dynamic> data) {
    final servers = data['servers'];
    String raw = '';
    if (servers is List) {
      for (final item in servers) {
        final value = item is Map ? item['server']?.toString() ?? '' : '';
        if (value.startsWith('https://')) {
          raw = value;
          break;
        }
      }
    }
    if (raw.isEmpty) raw = data['host']?.toString().trim() ?? '';
    if (raw.isEmpty) {
      throw const BaiduNetdiskException('百度网盘没有返回可用上传域名');
    }
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      raw = 'https://$raw';
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority) {
      throw const BaiduNetdiskException('百度网盘上传域名格式异常');
    }
    return uri;
  }

  Map<String, dynamic> _decodeMap(List<int> bytes) {
    if (bytes.isEmpty) return <String, dynamic>{};
    try {
      final value = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      return value is Map<String, dynamic>
          ? value
          : value is Map
          ? Map<String, dynamic>.from(value)
          : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _randomToken(int byteCount) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteCount, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
