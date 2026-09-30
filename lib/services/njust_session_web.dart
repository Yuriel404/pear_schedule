import 'dart:convert';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

import 'diagnostic_log.dart';
import 'network_retry.dart';
import 'web_proxy_config.dart';
import 'web_network_options.dart';

class NjustSession {
  NjustSession({BrowserClient? client, DiagnosticLog? diagnostics})
    : _client = client ?? BrowserClient(),
      _diagnostics = diagnostics {
    _client.withCredentials = true;
  }

  final BrowserClient _client;
  final DiagnosticLog? _diagnostics;
  bool _hasActiveLogin = false;
  bool _didInitializeProxySession = false;

  bool get hasActiveLogin => _hasActiveLogin;

  /// Web 端 Cookie 由浏览器维护，应用侧无法导出，冷启动复用不适用。
  List<Map<String, dynamic>> exportSessionCookies() => const [];

  /// 同上：Web 端不支持导入会话。
  bool importSessionCookies(List<Map<String, dynamic>> cookies) => false;

  Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
    String label = '',
  }) {
    return _send(
      'GET',
      uri,
      headers: headers,
      followRedirects: followRedirects,
      label: label,
    );
  }

  Future<http.Response> postForm(
    Uri uri, {
    Map<String, String> headers = const {},
    Map<String, String> fields = const {},
    bool followRedirects = true,
    String label = '',
  }) {
    return _send(
      'POST',
      uri,
      headers: {
        ...headers,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: Uri(queryParameters: fields).query,
      followRedirects: followRedirects,
      label: label,
    );
  }

  /// 浏览器抛出的是 `NetworkError` / `XMLHttpRequest` 这类前端错误，无法判断
  /// 请求到底有没有被服务端处理过，因此**只有幂等的 GET 会自动重放**，
  /// POST（登录提交）宁可让学生再点一次，也不冒险重复提交。
  ///
  /// 全程静默：重试不打扰用户；重试耗尽后原样抛出原始异常。
  Future<http.Response> _send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
    required bool followRedirects,
    String label = '',
  }) async {
    final canAutoRetry = method.toUpperCase() == 'GET';
    var attempts = 1;
    final result = await runWithNetworkRetry(
      () => _sendOnce(
        method,
        uri,
        headers: headers,
        body: body,
        followRedirects: followRedirects,
        label: label,
      ),
      attempts: canAutoRetry ? defaultNetworkAttempts : 1,
      shouldRetry: isTransientNetworkError,
      onRetry: (error, attempt, delay) {
        attempts = attempt + 1;
        _diagnostics?.add(
          step: '网络请求重试',
          detail: '$method ${uri.toString()} · 第 ${attempt + 1} 次尝试'
              '（${delay.inMilliseconds}ms 后）：$error',
        );
      },
    );
    if (attempts > 1) {
      _diagnostics?.add(
        step: '网络请求重试后成功',
        detail: '$method ${uri.toString()} · 第 $attempts 次尝试',
      );
    }
    return result;
  }

  Future<http.Response> _sendOnce(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
    required bool followRedirects,
    String label = '',
  }) async {
    final stopwatch = Stopwatch()..start();
    // 暂停代理转发，直接访问原始学校 URL；原代理实现保留供恢复。
    if (!useWebProxy) {
      final response = await _sendDirect(
        method,
        uri,
        headers: headers,
        body: body,
      );
      _record(
        method: method,
        uri: uri,
        headers: headers,
        body: body,
        response: response,
        stopwatch: stopwatch,
        label: label,
      );
      return response;
    }
    await _ensureProxySession();
    final proxyConfig = await getWebProxyConfig();

    final response = await _client.post(
      proxyConfig.requestUri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'method': method,
        'url': uri.toString(),
        'headers': headers,
        'bodyBase64': body == null ? null : base64Encode(utf8.encode(body)),
        'followRedirects': followRedirects,
      }),
    );

    if (response.statusCode != 200) {
      final message = _extractProxyErrorMessage(response.body);
      throw Exception(message);
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final statusCode = (data['statusCode'] as num?)?.toInt() ?? 500;
    final reasonPhrase = data['reasonPhrase']?.toString();
    final responseHeaders = <String, String>{
      for (final entry
          in (data['headers'] as Map<String, dynamic>? ?? const {}).entries)
        entry.key: entry.value.toString(),
    };
    final bodyBase64 = data['bodyBase64']?.toString() ?? '';
    _hasActiveLogin = data['hasActiveLogin'] == true;

    final targetResponse = http.Response.bytes(
      bodyBase64.isEmpty ? const [] : base64Decode(bodyBase64),
      statusCode,
      headers: responseHeaders,
      reasonPhrase: reasonPhrase,
    );
    _record(
      method: method,
      uri: uri,
      headers: headers,
      body: body,
      response: targetResponse,
      stopwatch: stopwatch,
      label: label,
    );
    return targetResponse;
  }

  void _record({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    required String? body,
    required http.Response response,
    required Stopwatch stopwatch,
    required String label,
  }) {
    _diagnostics?.addHttp(
      method: method,
      url: uri.toString(),
      requestHeaders: headers,
      requestBody: body ?? '',
      responseHeaders: response.headers,
      responseBytes: response.bodyBytes,
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
      durationMs: stopwatch.elapsedMilliseconds,
      label: label,
    );
  }

  Future<http.Response> _sendDirect(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
  }) async {
    // Cookie、Origin、Referer 等交给浏览器；避免手动设置受限请求头。
    const browserManagedHeaders = {
      'host',
      'connection',
      'cookie',
      'origin',
      'referer',
      'user-agent',
      'content-length',
      'accept-encoding',
    };
    final request = http.Request(method, uri)
      ..headers.addEntries(
        headers.entries.where(
          (entry) => !browserManagedHeaders.contains(entry.key.toLowerCase()),
        ),
      )
      // BrowserClient 无法手动读取跨域 302；让浏览器完成跳转。
      ..followRedirects = true;
    if (body != null) request.body = body;
    return http.Response.fromStream(await _client.send(request));
  }

  Future<void> _ensureProxySession() async {
    if (_didInitializeProxySession) {
      return;
    }
    final proxyConfig = await getWebProxyConfig();
    final response = await _client.post(
      proxyConfig.sessionUri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'reset': true}),
    );
    if (response.statusCode != 200) {
      final message = _extractProxyErrorMessage(response.body);
      throw Exception(message);
    }
    _didInitializeProxySession = true;
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    _hasActiveLogin = data['hasActiveLogin'] == true;
  }

  String _extractProxyErrorMessage(String rawBody) {
    try {
      final data = jsonDecode(rawBody) as Map<String, dynamic>;
      final error = data['error']?.toString().trim() ?? '';
      if (error.isNotEmpty) {
        return error;
      }
    } catch (_) {}
    return '网页代理请求失败';
  }

  void close() {
    _hasActiveLogin = false;
    _didInitializeProxySession = false;
    _client.close();
  }
}
