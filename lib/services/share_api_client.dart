import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'diagnostic_http_client.dart';
import 'managed_http_client.dart';
import 'share_client_id.dart';
import 'share_service_base.dart';

/// 分享服务的 HTTP 底座。
///
/// 分享码、日历短链、房间都打同一个服务，错误处理与超时策略必须一致，
/// 所以集中在这里。界面层只关心 [ShareCodeException] 的消息。
class ShareApiClient {
  ShareApiClient({http.Client? client, String? baseUrl})
    : _client =
          client ??
          managedHttpClient(
            lane: 'content',
            label: '分享服务',
            inner: DiagnosticHttpClient(label: '分享服务'),
          ),
      _baseUrl = (baseUrl ?? ShareServiceEndpoints.baseUrl).trim();

  final http.Client _client;
  final String _baseUrl;

  static const Duration _timeout = Duration(seconds: 30);

  bool get isAvailable => _baseUrl.isNotEmpty;

  Uri _uri(String path) {
    if (_baseUrl.isEmpty) {
      throw const ShareCodeException('分享服务未配置，暂时无法使用');
    }
    final normalized = _baseUrl.endsWith('/') ? _baseUrl : '$_baseUrl/';
    return Uri.parse(
      normalized,
    ).resolve(path.startsWith('/') ? path.substring(1) : path);
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? headers,
  }) => _send('GET', path, headers: headers);

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) =>
      _send('POST', path, body: body);

  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) =>
      _send('PUT', path, body: body);

  Future<Map<String, dynamic>> delete(String path, Map<String, dynamic> body) =>
      _send('DELETE', path, body: body);

  /// 用预签名 POST 凭证直接上传到对象存储，不经过分享服务域名。
  Future<void> uploadToPresignedPost(
    Uri url,
    Map<String, String> fields,
    List<int> bytes,
  ) async {
    final request = http.MultipartRequest('POST', url);
    request.fields.addAll(fields);
    request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: 'upload'));
    final response = await _sendExternal(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ShareCodeException('上传内容失败（${response.statusCode}）');
    }
  }

  /// 直接 GET 预签名对象存储地址上的 JSON，不经过分享服务域名。
  Future<Map<String, dynamic>> getJsonFromUrl(Uri url) async {
    final response = await _sendExternal(http.Request('GET', url));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ShareCodeException('下载内容失败（${response.statusCode}）');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const ShareCodeException('内容存储返回内容异常');
    }
    return decoded;
  }

  Future<http.Response> _sendExternal(http.BaseRequest request) async {
    try {
      final streamed = await _client.send(request).timeout(_timeout);
      return await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ShareCodeException('内容存储请求超时，请检查网络后重试');
    } on ShareCodeException {
      rethrow;
    } catch (error) {
      debugPrint('内容存储请求失败：$error');
      throw const ShareCodeException('连接内容存储失败，请检查网络');
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
  }) async {
    late http.Response response;
    try {
      final request = http.Request(method, _uri(path));
      request.headers['Content-Type'] = 'application/json';
      if (headers != null) request.headers.addAll(headers);
      // 仅用于限流分摊；服务端缺失或格式不合法时回退到按 IP 限流。
      request.headers['X-Client-Id'] = shareClientId;
      final tokenProvider = ShareServiceEndpoints.authEnabled
          ? ShareServiceEndpoints.accessTokenProvider
          : null;
      if (tokenProvider != null) {
        try {
          final token = (await tokenProvider())?.trim() ?? '';
          if (token.isNotEmpty) {
            request.headers['Authorization'] = 'Bearer $token';
          }
        } catch (_) {
          // 账号中心读取/刷新失败时仍发出请求，让服务端返回统一的登录提示。
        }
      }
      if (body != null) {
        request.body = jsonEncode(body);
      }
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed);
    } on ShareCodeException {
      // 配置缺失这类本地错误要原样抛出，不能被兜底覆盖成网络错误。
      rethrow;
    } on TimeoutException {
      throw const ShareCodeException('请求超时，请检查网络后重试');
    } catch (error) {
      debugPrint('分享服务请求失败：$error');
      throw const ShareCodeException('无法连接分享服务，请检查网络');
    }
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic>? body;
    if (response.body.trim().isNotEmpty) {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        body = decoded;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (body == null) {
        throw const ShareCodeException('服务返回内容异常');
      }
      return body;
    }
    final error = body?['error'];
    if (error is Map<String, dynamic>) {
      throw ShareCodeException(
        error['message']?.toString() ?? '请求失败',
        code: error['code']?.toString() ?? '',
      );
    }
    throw ShareCodeException('请求失败（${response.statusCode}）');
  }

  void dispose() => _client.close();
}
