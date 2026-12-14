import 'package:http/http.dart' as http;

import 'network_request_manager.dart';

/// 把任意 `http.Client` 包进统一请求管理器的车道。
///
/// 只包 [http.BaseClient.send]：`get` / `post` / `send` 都会经过它，服务代码
/// 不需要逐个改请求点。响应正文的流式读取仍由调用方负责；需要覆盖下载正文的
/// 服务应在自己的读取循环外再用管理器包一层。
///
/// 测试注入的 fake client 可以继续直接传；只有服务在“没有注入”时自建的
/// 客户端才走管理器，避免测试依赖全局调度。
class ManagedHttpClient extends http.BaseClient {
  ManagedHttpClient(
    this._inner, {
    required this.lane,
    RequestManager? requests,
    this.label = '',
  }) : _requests = requests ?? RequestManager.instance;

  final http.Client _inner;
  final RequestManager _requests;
  final String lane;
  final String label;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return _requests.run<http.StreamedResponse>(
      lane: lane,
      label: label.isEmpty ? '${request.method} ${request.url.host}' : label,
      // 熔断按目标 host 隔离：一个 CDN 挂了不影响同一车道里的其它站点。
      circuitKey: request.url.host,
      task: () => _inner.send(request),
    );
  }

  @override
  void close() {
    _inner.close();
  }
}

/// 服务自建客户端时的统一入口。
http.Client managedHttpClient({
  required String lane,
  http.Client? inner,
  RequestManager? requests,
  String label = '',
}) {
  return ManagedHttpClient(
    inner ?? http.Client(),
    lane: lane,
    requests: requests,
    label: label,
  );
}
