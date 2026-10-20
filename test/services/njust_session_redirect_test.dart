import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/njust_session_io.dart';

/// 用两个本机 HTTP 服务模拟“允许的站点”和“不允许的站点”（端口不同即来源不同），
/// 走真实 HttpClient，验证 [NjustSession.sendBytes] 的跳转策略。
void main() {
  late HttpServer allowed;
  late HttpServer forbidden;
  late NjustSession session;
  var forbiddenHits = 0;

  bool onlyAllowedOrigin(Uri uri) =>
      uri.isScheme('http') && uri.origin == 'http://127.0.0.1:${allowed.port}';

  setUp(() async {
    forbiddenHits = 0;
    forbidden = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    forbidden.listen((request) async {
      forbiddenHits++;
      request.response.write('SECRET');
      await request.response.close();
    });

    allowed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    allowed.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/to-forbidden':
          response.statusCode = HttpStatus.found;
          response.headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${forbidden.port}/secret',
          );
        case '/to-allowed':
          response.statusCode = HttpStatus.found;
          response.headers.set(HttpHeaders.locationHeader, '/final');
        case '/final':
          response.write('FINAL');
        default:
          response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });

    session = NjustSession();
  });

  tearDown(() async {
    session.close();
    await allowed.close(force: true);
    await forbidden.close(force: true);
  });

  Uri at(String path) => Uri.parse('http://127.0.0.1:${allowed.port}$path');

  test('302 to a non-allowlisted origin is rejected before any request', () async {
    await expectLater(
      session.sendBytes(
        'GET',
        at('/to-forbidden'),
        headers: const {},
        followRedirects: true,
        redirectPolicy: onlyAllowedOrigin,
      ),
      throwsA(
        isA<RedirectNotAllowedException>().having(
          (e) => e.target.port,
          'target port',
          forbidden.port,
        ),
      ),
    );
    expect(forbiddenHits, 0);
  });

  test('302 to an allowlisted origin is followed', () async {
    final response = await session.sendBytes(
      'GET',
      at('/to-allowed'),
      headers: const {},
      followRedirects: true,
      redirectPolicy: onlyAllowedOrigin,
    );
    expect(response.statusCode, HttpStatus.ok);
    expect(response.body, 'FINAL');
  });

  test('without a policy (native app) redirects are followed as before', () async {
    final response = await session.sendBytes(
      'GET',
      at('/to-forbidden'),
      headers: const {},
      followRedirects: true,
    );
    expect(response.body, 'SECRET');
    expect(forbiddenHits, 1);
  });
}
