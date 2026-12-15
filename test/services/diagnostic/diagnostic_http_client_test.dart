import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/diagnostic_http_client.dart';
import 'package:njust_schedule/services/diagnostic_sink.dart';

class _RecordingSink implements DiagnosticSink {
  final List<Map<String, Object?>> httpRecords = [];

  @override
  void add({required String step, required String detail, bool isError = false}) {}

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
    httpRecords.add({
      'method': method,
      'url': url,
      'requestHeaders': requestHeaders,
      'requestBody': requestBody,
      'responseHeaders': responseHeaders,
      'responseBytes': responseBytes,
      'statusCode': statusCode,
      'reasonPhrase': reasonPhrase,
      'durationMs': durationMs,
      'label': label,
      'error': error,
    });
  }
}

void main() {
  test('完整记录请求与响应（含正文、请求体与头部），不截断', () async {
    final sink = _RecordingSink();
    final body = '应答正文 ${'内容' * 30000}';
    final inner = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.headers['x-test'], 'yes');
      expect(request.body, 'field=值');
      return http.Response.bytes(
        utf8.encode(body),
        201,
        headers: {'content-type': 'text/plain; charset=utf-8', 'x-resp': 'ok'},
        reasonPhrase: 'Created',
      );
    });
    final client = DiagnosticHttpClient(
      inner: inner,
      sink: sink,
      label: '测试请求',
    );

    final response = await client.post(
      Uri.parse('https://example.test/a?b=1'),
      headers: {'x-test': 'yes'},
      body: utf8.encode('field=值'),
    );

    expect(response.statusCode, 201);
    expect(response.body, body);
    expect(sink.httpRecords, hasLength(1));
    final record = sink.httpRecords.single;
    expect(record['method'], 'POST');
    expect(record['url'], 'https://example.test/a?b=1');
    expect(record['label'], '测试请求');
    expect(record['requestHeaders'], containsPair('x-test', 'yes'));
    expect(record['requestBody'], 'field=值');
    expect(record['statusCode'], 201);
    expect(record['reasonPhrase'], 'Created');
    expect(utf8.decode(record['responseBytes']! as List<int>), body);
    expect(record['durationMs'], isNotNull);
  });

  test('请求失败也写一条带异常原文的 HTTP 记录', () async {
    final sink = _RecordingSink();
    final client = DiagnosticHttpClient(
      inner: MockClient((_) async => throw http.ClientException('boom')),
      sink: sink,
      label: '失败请求',
    );

    await expectLater(
      client.get(Uri.parse('https://example.test/fail')),
      throwsA(isA<http.ClientException>()),
    );

    expect(sink.httpRecords, hasLength(1));
    expect(sink.httpRecords.single['error'].toString(), contains('boom'));
    expect(sink.httpRecords.single['statusCode'], isNull);
  });
}
