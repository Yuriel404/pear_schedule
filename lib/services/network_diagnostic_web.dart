import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

import 'app_user_agent.dart';
import 'network_diagnostic_types.dart';

/// Web 端的网络可达性探测。
///
/// 浏览器不允许脚本直接做 DNS 解析、TCP 连接或 TLS 握手，因此 Web 上
/// **无法真实地分层检测**。这里不做任何模拟：只请求目标的真实业务地址，
/// DNS / 连接阶段的字段保持为 `null`，详情页会明确提示该环境不支持分层检测。
///
/// 判断标准仍然是"是否收到服务器响应"：收到任意状态码 → 网络可达。
/// 收到 3xx 时会自己跟一遍跳转链路（不交给浏览器静默跟），把最终落点记下来。
class NetworkDiagnosticService {
  NetworkDiagnosticService({
    this.httpTimeout = const Duration(seconds: 8),
    this.concurrency = 2,
  });

  final Duration httpTimeout;
  final int concurrency;

  /// 跳转跟随上限：避免重定向环把诊断拖住。
  static const _maxRedirectHops = 3;

  /// 与教务 / IDS 请求完全一致的 User-Agent。
  ///
  /// 诊断要复现 App 访问学校站点时的真实链路，UA 与业务请求保持一致，
  /// 网关按 UA 分流时结论才可信。
  static final String _userAgent = AppUserAgent.desktop;

  Future<List<NetworkDiagnosticResult>> diagnoseAll(
    List<NetworkDiagnosticTarget> targets, {
    void Function(NetworkDiagnosticTarget target)? onStart,
    void Function(NetworkDiagnosticResult result)? onResult,
  }) {
    return runNetworkDiagnostic(
      targets,
      diagnostic,
      concurrency: concurrency,
      onStart: onStart,
      onResult: onResult,
    );
  }

  /// 浏览器不能直接建立原始 TCP 连接，端口矩阵明确标记为平台不支持。
  Future<List<NetworkPortResult>> diagnosePorts(
    List<NetworkPortTarget> targets, {
    void Function(NetworkPortTarget target, int port)? onStart,
    void Function(NetworkPortResult result)? onResult,
  }) {
    final results = <NetworkPortResult>[
      for (final target in targets)
        for (final port in target.ports)
          NetworkPortResult(
            target: target,
            port: port,
            status: NetworkPortStatus.unsupported,
          ),
    ];
    for (final result in results) {
      onStart?.call(result.target, result.port);
      onResult?.call(result);
    }
    return Future.value(results);
  }

  Future<NetworkDiagnosticResult> diagnostic(
    NetworkDiagnosticTarget target,
  ) async {
    final stopwatch = Stopwatch()..start();
    final client = managedHttpClient(lane: 'diagnostic', label: '网络诊断');
    var method = 'HEAD';
    try {
      final uri = target.uri;
      var response = await _send(client, method, uri);
      if (response.statusCode == 405 || response.statusCode == 501) {
        method = 'GET';
        response = await _send(client, method, uri);
      }
      final statusCode = response.statusCode;
      final location = response.headers['location'];

      var finalStatus = statusCode;
      var redirects = 0;
      String? finalUri;
      if (_isRedirect(statusCode) && (location ?? '').isNotEmpty) {
        var current = uri.resolve(location!);
        finalUri = current.toString();
        try {
          for (var hop = 1; hop <= _maxRedirectHops; hop++) {
            final next = await _send(client, method, current);
            redirects = hop;
            finalStatus = next.statusCode;
            finalUri = current.toString();
            final nextLocation = next.headers['location'];
            if (!_isRedirect(next.statusCode) || (nextLocation ?? '').isEmpty) {
              break;
            }
            current = current.resolve(nextLocation!);
          }
        } catch (_) {
          // 跳转目标不可达：保留首个响应与跳转目标，结论仍是"可达"。
        }
      }

      stopwatch.stop();
      return NetworkDiagnosticResult(
        target: target,
        status: NetworkDiagnosticStatus.reachable,
        totalMs: stopwatch.elapsedMilliseconds,
        http: HttpDiagnosticInfo(
          gotResponse: true,
          method: method,
          statusCode: finalStatus,
          durationMs: stopwatch.elapsedMilliseconds,
          redirects: redirects,
          finalUri: finalUri,
        ),
      );
    } catch (error) {
      stopwatch.stop();
      final timedOut = looksLikeNetworkTimeout(error);
      return NetworkDiagnosticResult(
        target: target,
        // 浏览器隐藏了失败发生在哪一层，不臆测：统一记为"检测失败"，超时除外。
        status: timedOut
            ? NetworkDiagnosticStatus.timeout
            : NetworkDiagnosticStatus.unknownFailure,
        totalMs: stopwatch.elapsedMilliseconds,
        http: HttpDiagnosticInfo(
          gotResponse: false,
          method: method,
          durationMs: stopwatch.elapsedMilliseconds,
          timedOut: timedOut,
          errorType: error.runtimeType.toString(),
          errorMessage: error.toString(),
        ),
        errorType: error.runtimeType.toString(),
        errorMessage: error.toString(),
      );
    } finally {
      client.close();
    }
  }

  /// 只读请求：自己控制跳转，带上最小 UA，不携带任何凭据。
  Future<http.Response> _send(http.Client client, String method, Uri uri) {
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['User-Agent'] = _userAgent;
    return client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(httpTimeout);
  }

  static bool _isRedirect(int statusCode) =>
      statusCode >= 300 && statusCode < 400;
}
