import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

/// 请求导师镜像失败。消息可直接展示给用户。
class MentorMirrorException implements Exception {
  const MentorMirrorException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一次 JSON 请求的结果。
///
/// [json] 为 null 且 [notModified] 为假，表示镜像上没有这份数据：站点开了
/// SPA 兜底，不存在的 JSON 路径返回的是 200 加首页 HTML，不能当作有数据。
class MentorPayload {
  const MentorPayload.data(this.json, {this.etag}) : notModified = false;

  /// 条件请求命中 304：本地那份仍是最新的。
  const MentorPayload.unchanged()
    : json = null,
      etag = null,
      notModified = true;

  final Map<String, Object?>? json;
  final String? etag;
  final bool notModified;

  bool get hasData => json != null;
}

/// 导师信息镜像的取数入口。
///
/// 基址 `https://njust-supervisor.njust.store`，只读静态文件，无鉴权。数据由
/// 服务端每周日抓取并生成，边缘缓存七天，所以客户端拿到的内容最多滞后一周。
///
/// 三条约定都来自镜像仓库的接入说明（`API.md`），改这里之前先对照它：
/// - 不存在的路径返回 200 加首页，判定「真的取到 JSON」必须同时满足状态码 200、
///   `content-type` 以 `application/json` 开头、响应体能被 JSON 解析；
/// - 照片同理，只认 `image/*`，无照片时返回的是 HTML 兜底页；
/// - 不要手动设置 `accept-encoding`，`http` 包会自己声明 gzip 并解压。
class MentorMirrorService {
  MentorMirrorService({
    http.Client? client,
    String? baseUrl,
    Duration timeout = const Duration(seconds: 20),
  }) : _client = client ?? managedHttpClient(lane: 'content', label: '导师信息镜像'),
       baseUrl = _normalizeBase(baseUrl ?? _defaultBase),
       _timeout = timeout;

  /// 线上基址。Web 端跨域受限时用 `--dart-define=MENTOR_MIRROR_BASE=` 指向自建代理。
  static const String _defaultBase = 'https://njust-supervisor.njust.store';

  static const String _overrideBase = String.fromEnvironment(
    'MENTOR_MIRROR_BASE',
  );

  /// 总索引：学院清单加全站导师扁平索引，一份就够做目录与搜索。
  static const String indexPath = '/data/index.json';

  final String baseUrl;
  final http.Client _client;
  final Duration _timeout;

  /// 取总索引。[etag] 是上次响应的 `ETag`，命中时返回 [MentorPayload.unchanged]。
  Future<MentorPayload> fetchIndex({String? etag}) =>
      _getJson(indexPath, etag: etag);

  /// 取一个学院的名单。[yxsh] 是三位数字的学院编号。
  Future<MentorPayload> fetchRoster(String yxsh) {
    final code = _segment(yxsh);
    if (code == null) {
      return Future<MentorPayload>.value(const MentorPayload.data(null));
    }
    return _getJson('/data/roster/$code.json');
  }

  /// 取一份导师档案。[key] 是档案地址的 SHA-1，四十位十六进制。
  Future<MentorPayload> fetchProfile(String key) {
    final id = _segment(key);
    if (id == null) {
      return Future<MentorPayload>.value(const MentorPayload.data(null));
    }
    return _getJson('/data/profile/$id.json');
  }

  /// 取照片。没有照片时返回 null，不抛异常。
  Future<Uint8List?> fetchPhoto(String key) async {
    final id = _segment(key);
    if (id == null) return null;

    final response = await _send('$baseUrl/data/photo/$id.webp');
    if (response.statusCode != 200) return null;
    // 无照片的档案命中的是首页兜底，状态码同样是 200，只能按类型判定。
    final type = (response.headers['content-type'] ?? '').toLowerCase();
    if (!type.startsWith('image/')) return null;
    return response.bodyBytes;
  }

  Future<MentorPayload> _getJson(String path, {String? etag}) async {
    final response = await _send(
      '$baseUrl$path',
      headers: {if (etag != null && etag.isNotEmpty) 'if-none-match': etag},
    );
    if (response.statusCode == 304) {
      return const MentorPayload.unchanged();
    }
    if (response.statusCode != 200) {
      throw MentorMirrorException('导师数据返回 HTTP ${response.statusCode}');
    }
    final type = (response.headers['content-type'] ?? '').toLowerCase();
    if (!type.startsWith('application/json')) {
      // 命中 SPA 兜底：路径不存在，不是网络故障。
      return const MentorPayload.data(null);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return const MentorPayload.data(null);
    }
    if (decoded is! Map) return const MentorPayload.data(null);
    return MentorPayload.data(
      Map<String, Object?>.from(decoded),
      etag: response.headers['etag'],
    );
  }

  /// 发一次 GET，超时与网络异常统一翻译成 [MentorMirrorException]。
  Future<http.Response> _send(
    String url, {
    Map<String, String>? headers,
  }) async {
    try {
      return await _client
          .get(Uri.parse(url), headers: headers)
          .timeout(_timeout);
    } on TimeoutException {
      throw const MentorMirrorException('请求超时，请检查网络后重试');
    } catch (error) {
      throw MentorMirrorException('网络请求失败：$error');
    }
  }

  /// 路径片段只允许字母、数字、下划线与连字符，避免拼出意外的地址。
  static String? _segment(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 64) return null;
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(trimmed)) return null;
    return trimmed;
  }

  static String _normalizeBase(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return _defaultBase;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  /// 默认基址：编译期没给覆盖值时用线上地址。
  static String get defaultBaseUrl =>
      _overrideBase.isEmpty ? _defaultBase : _overrideBase;
}
