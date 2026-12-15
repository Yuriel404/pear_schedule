/// `NjustSession` 写诊断日志所需的最小接口。
///
/// 只依赖 Dart 核心库：`tool/web_server.dart` 用纯 Dart（`dart run`）运行，
/// 不能经由 `DiagnosticLog` 间接引入 Flutter / dart:ui。
/// 当前 App 里活跃的诊断日志实例（可空）。
///
/// 有些直接使用 `package:http` 的服务（CDN、课程大纲镜像、导师目录等）在构造
/// 时不持有日志对象；[DiagnosticHttpClient] 在未显式传入 sink 时会回落到这里，
/// 保证这些“旁路”请求也被完整记录。
DiagnosticSink? activeDiagnosticSink;

abstract interface class DiagnosticSink {
  void add({
    required String step,
    required String detail,
    bool isError = false,
  });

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
    // 分阶段耗时：卡在"建连接"还是"等响应"还是"读正文"，靠这三段区分。
    int? connectMs,
    int? ttfbMs,
    int? downloadMs,
    int redirectCount = 0,
    String label = '',
    // 非空时用这段说明整体替换响应正文：个别接口响应夹带他人联系方式
    // （如 PC 端咨询列表的 LXFS），正文不能落盘。
    String? responseNote,
    // 请求失败（没拿到响应）时的异常原文。statusCode 为空 + error 非空
    // 表示这次请求根本没走完，而不是服务端返回了错误码。
    String error = '',
  });
}
