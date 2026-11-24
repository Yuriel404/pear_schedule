import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'diagnostic_sink.dart';
import 'form_encoding.dart';
import 'network_retry.dart';
import 'session_cookie_jar.dart';

/// 跳转目标是否允许继续跟随；返回 false 时 [NjustSession.sendBytes] 抛出
/// [RedirectNotAllowedException]，不会向该地址发出请求。
typedef RedirectPolicy = bool Function(Uri target);

/// 跟随跳转时，下一跳被 [RedirectPolicy] 拒绝。
class RedirectNotAllowedException implements Exception {
  const RedirectNotAllowedException(this.from, this.target);

  final Uri from;
  final Uri target;

  @override
  String toString() => 'RedirectNotAllowedException: $from -> $target';
}

class NjustSession {
  NjustSession({HttpClient? client, DiagnosticSink? diagnostics})
    : _client = client ?? HttpClient(),
      _diagnostics = diagnostics;

  final HttpClient _client;
  final SessionCookieJar _cookies = SessionCookieJar();
  final DiagnosticSink? _diagnostics;

  bool get hasActiveLogin => _cookies.hasSession;

  /// 指定地址作用域下是否已有某个 Cookie。
  ///
  /// 用于判断 ehall 的 CAS 会话（MOD_AUTH_CAS）是否已经建立，避免每次请求
  /// 都多走一次统一身份认证跳转。
  bool hasCookieFor(Uri uri, String name) =>
      _cookies.forUri(uri).any((c) => c.name == name && c.value.isNotEmpty);

  /// 探测「本地 CookieJar 是否已有登录态」。
  ///
  /// io 端的会话只能来自 [importSessionCookies]（落盘文件），而新建的实例默认是
  /// 空的，因此这里必然是 false——保留同名方法只为让两端（条件导入）对上层
  /// 暴露同一套接口，[NjustJwcService] 无需区分平台。
  Future<bool> probeExistingLogin() async => hasActiveLogin;

  /// 导出当前会话 Cookie，供下次启动免重复登录（见 [NjustJwcService]）。
  List<Map<String, dynamic>> exportSessionCookies() => _cookies.toJson();

  /// 恢复会话 Cookie；返回是否恢复了可用登录态。
  bool importSessionCookies(List<Map<String, dynamic>> cookies) =>
      cookies.isEmpty ? false : _cookies.loadFrom(cookies);

  Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
  }) {
    return sendBytes(
      'GET',
      uri,
      headers: headers,
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
    );
  }

  Future<http.Response> postForm(
    Uri uri, {
    Map<String, String> headers = const {},
    Map<String, String> fields = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
  }) {
    final requestHeaders = <String, String>{
      ...headers,
      HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
    };

    return sendBytes(
      'POST',
      uri,
      headers: requestHeaders,
      bodyBytes: utf8.encode(encodeFormFields(fields)),
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
    );
  }

  Future<http.Response> sendBytes(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    int redirectCount = 0,
    required bool followRedirects,
    String label = '',
    // 为 null 时不限制跳转目标（原生 App）；Web 服务器内置代理用它限定学校域名。
    RedirectPolicy? redirectPolicy,
    // 响应正文含他人联系方式时不落盘（见诊断日志 addHttp 的 responseNote）。
    bool redactResponse = false,
    // 登录密码等敏感字段不写入诊断日志。
    bool redactRequestBody = false,
  }) async {
    final stopwatch = Stopwatch()..start();

    // 只有"响应头都还没拿到"的失败才重试：这种时候服务端多半还没处理这次请求，
    // 重放不会有副作用。响应体读了一半才断的情况不重试——请求已经被处理过了。
    //
    // 全程静默：重试不产生任何用户可见反馈；重试耗尽后原样抛出原始异常，
    // 由上层按既有方式处理。
    var attempts = 1;
    final response = await runWithNetworkRetry(
      () => _openResponse(method, uri, headers: headers, bodyBytes: bodyBytes),
      shouldRetry: isTransientNetworkError,
      onRetry: (error, attempt, delay) {
        attempts = attempt + 1;
        _diagnostics?.add(
          step: '网络请求重试',
          detail:
              '$method ${uri.toString()}  第 ${attempt + 1} 次尝试'
              '（${delay.inMilliseconds}ms 后）：$error',
        );
      },
    );
    if (attempts > 1) {
      _diagnostics?.add(
        step: '网络请求重试后成功',
        detail: '$method ${uri.toString()}  第 $attempts 次尝试',
      );
    }
    _cookies.store(uri, response.cookies);

    final bytes = await _readAllBytes(response);
    final responseHeaders = <String, String>{};
    response.headers.forEach((name, values) {
      responseHeaders[name] = values.join(',');
    });

    // 逐跳记录，跳转的 Location 与状态码都会留在日志里。
    _diagnostics?.addHttp(
      method: method,
      url: uri.toString(),
      requestHeaders: headers,
      requestBody: redactRequestBody
          ? '（请求体已脱敏：不记录账号密码表单）'
          : bodyBytes == null
          ? ''
          : utf8.decode(bodyBytes, allowMalformed: true),
      responseHeaders: responseHeaders,
      responseBytes: bytes,
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
      durationMs: stopwatch.elapsedMilliseconds,
      label: label,
      responseNote: redactResponse ? '（响应正文已脱敏：该接口响应可能包含他人联系方式，不记录原文）' : null,
    );

    final location = response.headers.value(HttpHeaders.locationHeader);
    if (followRedirects &&
        location != null &&
        [301, 302, 303, 307, 308].contains(response.statusCode)) {
      if (redirectCount >= 15) throw HttpException('重定向次数过多', uri: uri);
      final nextUri = uri.resolve(location);
      if (redirectPolicy != null && !redirectPolicy(nextUri)) {
        throw RedirectNotAllowedException(uri, nextUri);
      }
      final nextHeaders = Map<String, String>.from(headers);
      if (nextUri.origin != uri.origin) {
        nextHeaders.removeWhere(
          (key, _) =>
              ['authorization', 'cookie', 'host'].contains(key.toLowerCase()),
        );
      }
      final toGet =
          response.statusCode == 303 ||
          (method == 'POST' && [301, 302].contains(response.statusCode));
      return sendBytes(
        toGet ? 'GET' : method,
        nextUri,
        headers: nextHeaders,
        bodyBytes: toGet ? null : bodyBytes,
        followRedirects: true,
        redirectCount: redirectCount + 1,
        label: label,
        redirectPolicy: redirectPolicy,
        redactResponse: redactResponse,
        redactRequestBody: redactRequestBody,
      );
    }

    return http.Response.bytes(
      bytes,
      response.statusCode,
      headers: responseHeaders,
      reasonPhrase: response.reasonPhrase,
    );
  }

  /// 建连接 → 发请求体 → 等响应头。这一段的失败才允许重来。
  Future<HttpClientResponse> _openResponse(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
  }) async {
    final request = await _client.openUrl(method, uri);
    request.followRedirects = false;
    request.maxRedirects = 5;
    request.persistentConnection = true;

    for (final header in headers.entries) {
      request.headers.set(header.key, header.value);
    }
    request.cookies.addAll(_cookies.forUri(uri));

    // 显式给 Content-Length：不设的话 Dart 会改用 chunked。WebVPN 网关
    // （nginx/wengine）对分块表单体（尤其带大段 __VIEWSTATE 的 POST）处理不稳，
    // 有把 POST 当空表单转发的风险——研讨室登录页这时只会回一句
    // 「请输入用户名！」，排查难度极高（该提示与"账号不存在""密码错误"完全一样）。
    // 注：2026-11-19 用 requests 复测分块传输是成功的，所以这更像防御性写法，
    // 而不是每次必现的故障点。
    if (bodyBytes != null) {
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);
    }

    return request.close();
  }

  Future<List<int>> _readAllBytes(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  void close() {
    _cookies.clear();
    _client.close(force: true);
  }

  /// Web 端专用：那边的登录态保存在代理服务端，换号时需要显式复位。
  ///
  /// io 端的 CookieJar 就在本地，[close] 已经把它清空了，无需额外动作；这里保留
  /// 同名空实现，是为了让两端（条件导入）对上层暴露同一套接口。
  static void requestProxySessionReset() {}
}
