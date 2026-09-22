import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'diagnostic_log.dart';
import 'session_cookie_jar.dart';

class NjustSession {
  NjustSession({HttpClient? client, DiagnosticLog? diagnostics})
    : _client = client ?? HttpClient(),
      _diagnostics = diagnostics;

  final HttpClient _client;
  final SessionCookieJar _cookies = SessionCookieJar();
  final DiagnosticLog? _diagnostics;

  bool get hasActiveLogin => _cookies.hasSession;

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
  }) {
    return sendBytes(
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
    final requestHeaders = <String, String>{
      ...headers,
      HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
    };

    return sendBytes(
      'POST',
      uri,
      headers: requestHeaders,
      bodyBytes: utf8.encode(Uri(queryParameters: fields).query),
      followRedirects: followRedirects,
      label: label,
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
  }) async {
    final stopwatch = Stopwatch()..start();
    final request = await _client.openUrl(method, uri);
    request.followRedirects = false;
    request.maxRedirects = 5;
    request.persistentConnection = true;

    for (final header in headers.entries) {
      request.headers.set(header.key, header.value);
    }
    request.cookies.addAll(_cookies.forUri(uri));

    if (bodyBytes != null) request.add(bodyBytes);

    final response = await request.close();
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
      requestBody: bodyBytes == null
          ? ''
          : utf8.decode(bodyBytes, allowMalformed: true),
      responseHeaders: responseHeaders,
      responseBytes: bytes,
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
      durationMs: stopwatch.elapsedMilliseconds,
      label: label,
    );

    final location = response.headers.value(HttpHeaders.locationHeader);
    if (followRedirects &&
        location != null &&
        [301, 302, 303, 307, 308].contains(response.statusCode)) {
      if (redirectCount >= 15) throw HttpException('重定向次数过多', uri: uri);
      final nextUri = uri.resolve(location);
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
      );
    }

    return http.Response.bytes(
      bytes,
      response.statusCode,
      headers: responseHeaders,
      reasonPhrase: response.reasonPhrase,
    );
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
}
