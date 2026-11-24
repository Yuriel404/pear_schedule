/// `NjustSession` 写诊断日志所需的最小接口。
///
/// 只依赖 Dart 核心库：`tool/web_server.dart` 用纯 Dart（`dart run`）运行，
/// 不能经由 `DiagnosticLog` 间接引入 Flutter / dart:ui。
abstract interface class DiagnosticSink {
  void add({required String step, required String detail, bool isError = false});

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
    String label = '',
    // 非空时用这段说明整体替换响应正文：个别接口响应夹带他人联系方式
    // （如 PC 端咨询列表的 LXFS），正文不能落盘。
    String? responseNote,
  });
}
