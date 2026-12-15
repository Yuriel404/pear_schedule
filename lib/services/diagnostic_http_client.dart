import 'dart:convert';

import 'package:http/http.dart' as http;

import 'diagnostic_sink.dart';

/// 把每一次 HTTP 请求与响应原样写进诊断日志的客户端包装。
///
/// 应用里除了 [NjustSession] 之外还有不少直接使用 `package:http` 的链路
/// （远端公告、课程大纲、导师目录、分享码、账号中心等）。它们以前只打一条
/// 失败摘要，甚至完全没有记录，排查时看不到真实请求与响应。这个包装在
/// 生产默认客户端的位置使用，把完整的请求头、请求体、响应头与响应正文交给
/// [DiagnosticSink.addHttp]。
///
/// 不脱敏、不截断：诊断日志默认关闭，是否导出由用户自己决定。
class DiagnosticHttpClient extends http.BaseClient {
  DiagnosticHttpClient({
    http.Client? inner,
    DiagnosticSink? sink,
    this.label = '',
  }) : _inner = inner ?? http.Client(),
       _sink = sink;

  final http.Client _inner;

  /// 显式传入的诊断日志；为空时回落到全局 [activeDiagnosticSink]。
  final DiagnosticSink? _sink;
  final String label;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final sink = _sink ?? activeDiagnosticSink;
    if (sink == null) return _inner.send(request);

    final stopwatch = Stopwatch()..start();
    final requestHeaders = Map<String, String>.from(request.headers);
    // 先把请求体读出来：原始请求发完后无法再读取；后面用等价的 http.Request
    // 重放，保证调用方看到的仍是同一份请求。
    List<int> requestBytes;
    try {
      requestBytes = await request.finalize().toBytes();
    } catch (error) {
      sink.addHttp(
        method: request.method,
        url: request.url.toString(),
        requestHeaders: requestHeaders,
        label: label,
        error: '读取请求体失败：$error',
      );
      rethrow;
    }
    final requestBody = requestBytes.isEmpty
        ? ''
        : utf8.decode(requestBytes, allowMalformed: true);

    final replay = http.Request(request.method, request.url)
      ..headers.addAll(requestHeaders)
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection;
    if (requestBytes.isNotEmpty) {
      replay.bodyBytes = requestBytes;
    }

    http.StreamedResponse? response;
    try {
      response = await _inner.send(replay);
      final bytes = await response.stream.toBytes();
      sink.addHttp(
        method: request.method,
        url: request.url.toString(),
        requestHeaders: requestHeaders,
        requestBody: requestBody,
        responseHeaders: response.headers,
        responseBytes: bytes,
        statusCode: response.statusCode,
        reasonPhrase: response.reasonPhrase,
        durationMs: stopwatch.elapsedMilliseconds,
        label: label,
      );
      return http.StreamedResponse(
        Stream<List<int>>.value(bytes),
        response.statusCode,
        contentLength: response.contentLength ?? bytes.length,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    } catch (error) {
      sink.addHttp(
        method: request.method,
        url: request.url.toString(),
        requestHeaders: requestHeaders,
        requestBody: requestBody,
        responseHeaders: response?.headers ?? const {},
        statusCode: response?.statusCode,
        reasonPhrase: response?.reasonPhrase,
        durationMs: stopwatch.elapsedMilliseconds,
        label: label,
        error: error.toString(),
      );
      rethrow;
    }
  }

  @override
  void close() => _inner.close();
}
