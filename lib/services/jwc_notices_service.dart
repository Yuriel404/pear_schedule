import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/jwc_notice.dart';
import 'diagnostic_http_client.dart';
import 'diagnostic_log.dart';
import 'managed_http_client.dart';
import 'remote_endpoints.dart';

/// 教务通知接口的业务异常；[message] 可直接展示给用户。
class JwcNoticesApiException implements Exception {
  const JwcNoticesApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// 读取 `tools/njust-mirrors` 提供的教务通知只读 JSON 接口。
///
/// 默认基址来自 [RemoteEndpoints.jwcNoticesBaseUrl]（正式部署为
/// `https://jwc-info.njust.store`），本地联调时用
/// `--dart-define=JWC_NOTICES_BASE_URL=http://127.0.0.1:8787` 覆盖。
class JwcNoticesService {
  JwcNoticesService({
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 8),
    DiagnosticLog? diagnostics,
  }) : _client = client,
       baseUrl = _normalizeBaseUrl(
         baseUrl ?? RemoteEndpoints.jwcNoticesBaseUrl,
       ),
       _diagnostics = diagnostics;

  static const String sourceId = 'jwc-notices';

  final http.Client? _client;
  final String baseUrl;
  final Duration timeout;
  final DiagnosticLog? _diagnostics;

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    final value = trimmed.isEmpty ? 'http://127.0.0.1:8787' : trimmed;
    return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$baseUrl$path');
    return query == null || query.isEmpty
        ? uri
        : uri.replace(queryParameters: query);
  }

  /// 数据源目录与栏目列表。
  ///
  /// [cacheBuster] 写成 `_t` 查询参数，用于获取最新 `generated_at` 版本；
  /// 业务数据请求使用版本参数 `v`。
  Future<JwcNoticesSource> fetchSource({String? cacheBuster}) async {
    final buster = cacheBuster?.trim() ?? '';
    final json = await _getJson(
      '/api/sources/$sourceId',
      buster.isEmpty ? null : {'_t': buster},
    );
    try {
      return JwcNoticesSource.fromJson(json);
    } catch (error) {
      _log('解析目录失败', '$error');
      throw const JwcNoticesApiException('教务通知目录格式不正确');
    }
  }

  /// 查询通知列表（摘要）。[group] 为空表示全部栏目；服务端按栏目成员关系筛选。
  ///
  /// [version] 是服务端 `generated_at`，非空时写成 `v` 查询参数：同一版本
  /// 共享缓存，版本更新后自动创建新的 CDN 缓存 key。
  Future<JwcNoticePage> fetchItems({
    String group = '',
    String query = '',
    int limit = 20,
    int offset = 0,
    String sort = 'date_desc',
    String version = '',
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      'sort': sort,
    };
    final trimmedGroup = group.trim();
    if (trimmedGroup.isNotEmpty) params['group'] = trimmedGroup;
    final trimmedQuery = query.trim();
    if (trimmedQuery.isNotEmpty) params['q'] = trimmedQuery;
    final trimmedVersion = version.trim();
    if (trimmedVersion.isNotEmpty) params['v'] = trimmedVersion;
    final json = await _getJson('/api/sources/$sourceId/items', params);
    try {
      return JwcNoticePage.fromJson(json);
    } catch (error) {
      _log('解析列表失败', '$error');
      throw const JwcNoticesApiException('教务通知列表格式不正确');
    }
  }

  /// 按通知 ID 读取完整详情。
  Future<JwcNoticeDetail> fetchDetail(String id, {String version = ''}) async {
    final encodedId = Uri.encodeComponent(id.trim());
    final trimmedVersion = version.trim();
    final json = await _getJson(
      '/api/sources/$sourceId/items/$encodedId',
      trimmedVersion.isEmpty ? null : {'v': trimmedVersion},
    );
    final rawItem = json['item'];
    if (rawItem is! Map) {
      throw const JwcNoticesApiException('没有找到这条通知');
    }
    try {
      return JwcNoticeDetail.fromJson(Map<String, dynamic>.from(rawItem));
    } catch (error) {
      _log('解析详情失败', '$error');
      throw const JwcNoticesApiException('教务通知详情格式不正确');
    }
  }

  /// 附件实际可打开的地址：服务端提供本地副本时优先本地文件，否则用原站地址。
  String attachmentUrl(JwcNoticeAttachment attachment) {
    if (attachment.file.isNotEmpty) {
      return '$baseUrl/api/sources/$sourceId/files/${Uri.encodeComponent(attachment.file)}';
    }
    return attachment.url;
  }

  Future<Map<String, dynamic>> _getJson(
    String path, [
    Map<String, String>? query,
  ]) async {
    final client =
        _client ??
        managedHttpClient(
          lane: 'content',
          label: '教务通知',
          inner: DiagnosticHttpClient(sink: _diagnostics, label: '教务通知接口'),
        );
    final ownsClient = _client == null;
    final uri = _uri(path, query);
    try {
      final response = await client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(timeout);
      if (response.statusCode != 200) {
        String? serverError;
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map && decoded['error'] is String) {
            serverError = (decoded['error'] as String).trim();
          }
        } catch (_) {
          // 错误响应不是 JSON 时只用状态码提示。
        }
        final message = (serverError != null && serverError.isNotEmpty)
            ? serverError
            : '教务通知服务返回 HTTP ${response.statusCode}';
        _log('请求失败', '${response.statusCode} $uri');
        throw JwcNoticesApiException(message, statusCode: response.statusCode);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const JwcNoticesApiException('教务通知接口返回格式不正确');
      }
      return Map<String, dynamic>.from(decoded);
    } on JwcNoticesApiException {
      rethrow;
    } on TimeoutException {
      _log('请求超时', '$uri');
      throw const JwcNoticesApiException('教务通知服务响应超时，请稍后重试');
    } on http.ClientException catch (error) {
      _log('连接失败', '${error.message} $uri');
      throw const JwcNoticesApiException('无法连接教务通知服务，请确认服务已启动或稍后重试');
    } on FormatException {
      _log('响应解码失败', '$uri');
      throw const JwcNoticesApiException('教务通知接口返回的数据格式不正确');
    } catch (error) {
      _log('请求异常', '$error $uri');
      throw const JwcNoticesApiException('教务通知服务暂时不可用，请稍后重试');
    } finally {
      if (ownsClient) client.close();
    }
  }

  void _log(String step, String detail) {
    _diagnostics?.add(step: '教务通知$step', detail: detail);
  }
}
