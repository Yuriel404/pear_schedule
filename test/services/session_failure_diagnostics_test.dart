import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic_sink.dart';
import 'package:njust_schedule/services/njust_session_io.dart';
import 'package:njust_schedule/services/session_cookie_jar.dart';

/// 记录写入的每条诊断记录，供断言使用。
class _RecordingSink implements DiagnosticSink {
  final List<String> steps = [];
  final List<String> details = [];
  final List<bool> errors = [];
  final List<Map<String, Object?>> http = [];

  @override
  void add({required String step, required String detail, bool isError = false}) {
    steps.add(step);
    details.add(detail);
    errors.add(isError);
  }

  @override
  void addHttp({
    required String method,
    required String url,
    Map<String, String> requestHeaders = const {},
    String requestBody = '',
    Map<String, String> responseHeaders = const {},
    List<int> responseBytes = const [],
    int? statusCode,
    String? reasonPhrase,
    int? durationMs,
    int? connectMs,
    int? ttfbMs,
    int? downloadMs,
    int redirectCount = 0,
    String label = '',
    String? responseNote,
    String error = '',
  }) {
    http.add({
      'method': method,
      'url': url,
      'label': label,
      'statusCode': statusCode,
      'durationMs': durationMs,
      'connectMs': connectMs,
      'error': error,
    });
  }
}

void main() {
  group('失败请求也要留下诊断记录', () {
    test('连接被拒绝时写一条带异常原文的 HTTP 记录', () async {
      final sink = _RecordingSink();
      final session = NjustSession(diagnostics: sink);
      // 端口 1 上不会有服务，必然连接失败。
      await expectLater(
        session.get(Uri.parse('http://127.0.0.1:1/probe'), label: '探针'),
        throwsA(anything),
      );
      session.close();

      expect(sink.http, hasLength(1));
      final record = sink.http.single;
      expect(record['label'], '探针');
      expect(record['statusCode'], isNull);
      expect(record['error'].toString(), isNotEmpty);
      expect(record['error'].toString(), contains('127.0.0.1'));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('等不到响应时按超时失败，并记录上限', () async {
      // 收到请求后不回，模拟「TCP 连上但不吐数据」。
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final held = <HttpRequest>[];
      server.listen((request) => held.add(request));

      final sink = _RecordingSink();
      final session = NjustSession(diagnostics: sink);
      final uri = Uri.parse('http://127.0.0.1:${server.port}/stall');

      await expectLater(
        session.get(
          uri,
          label: '挂起探针',
          timeout: const Duration(milliseconds: 200),
        ),
        throwsA(isA<TimeoutException>()),
      );

      expect(sink.http, hasLength(1));
      final reason = sink.http.single['error'].toString();
      expect(reason, contains('请求超时'));
      expect(reason, contains('200ms'));

      session.close();
      for (final request in held) {
        await request.response.close();
      }
      await server.close(force: true);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('成功时记录分阶段耗时', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.write('{"ok":true}');
        await request.response.close();
      });

      final sink = _RecordingSink();
      final session = NjustSession(diagnostics: sink);
      final response = await session.get(
        Uri.parse('http://127.0.0.1:${server.port}/ok'),
        label: '正常探针',
      );

      expect(response.statusCode, 200);
      expect(sink.http, hasLength(1));
      expect(sink.http.single['connectMs'], isNotNull);
      expect(sink.http.single['durationMs'], isNotNull);

      session.close();
      await server.close(force: true);
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('丢弃失效凭据', () {
    test('只删指定作用域的 Cookie，不误伤别的域', () {
      final jar = SessionCookieJar()
        ..store(Uri.parse('https://ehall.njust.edu.cn/a'), [
          Cookie('MOD_AUTH_CAS', 'stale'),
          Cookie('_WEU', 'weu'),
        ])
        ..store(Uri.parse('https://bkjw.njust.edu.cn/b'), [
          Cookie('JSESSIONID', 'jwc'),
        ]);

      expect(
        jar.forUri(Uri.parse('https://ehall.njust.edu.cn/')).map((c) => c.name),
        containsAll(<String>['MOD_AUTH_CAS', '_WEU']),
      );

      jar.removeFor(
        Uri.parse('https://ehall.njust.edu.cn/'),
        name: 'MOD_AUTH_CAS',
      );
      final ehall = jar
          .forUri(Uri.parse('https://ehall.njust.edu.cn/'))
          .map((c) => c.name)
          .toList();
      expect(ehall, contains('_WEU'));
      expect(ehall, isNot(contains('MOD_AUTH_CAS')));
      // 教务的会话不能被顺手清掉。
      expect(
        jar.forUri(Uri.parse('https://bkjw.njust.edu.cn/')).map((c) => c.name),
        contains('JSESSIONID'),
      );
    });

    test('name 为空时清掉整个域的 Cookie', () {
      final jar = SessionCookieJar()
        ..store(Uri.parse('https://ehall.njust.edu.cn/a'), [
          Cookie('MOD_AUTH_CAS', 'stale'),
          Cookie('_WEU', 'weu'),
        ])
        ..store(Uri.parse('https://ids.njust.edu.cn/'), [
          Cookie('CASTGC', 'cas'),
        ]);

      jar.removeFor(Uri.parse('https://ehall.njust.edu.cn/'));

      expect(
        jar.forUri(Uri.parse('https://ehall.njust.edu.cn/')),
        isEmpty,
      );
      expect(
        jar.forUri(Uri.parse('https://ids.njust.edu.cn/')).map((c) => c.name),
        contains('CASTGC'),
      );
    });
  });
}
