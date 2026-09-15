import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'session_cookie_jar.dart';

class NjustSession {
  NjustSession({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;
  final SessionCookieJar _cookies = SessionCookieJar();

  bool get hasActiveLogin => _cookies.hasSession;

  Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
  }) {
    return sendBytes(
      'GET',
      uri,
      headers: headers,
      followRedirects: followRedirects,
    );
  }

  Future<http.Response> postForm(
    Uri uri, {
    Map<String, String> headers = const {},
    Map<String, String> fields = const {},
    bool followRedirects = true,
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
    );
  }

  Future<http.Response> sendBytes(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    int redirectCount = 0,
    required bool followRedirects,
  }) async {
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
