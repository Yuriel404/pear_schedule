import 'dart:async';
import 'dart:io';

import 'network_request_manager.dart';

import 'app_user_agent.dart';
import 'network_diagnostic_types.dart';

/// 分层网络可达性探测（移动端 / 桌面端）。
///
/// 严格区分四个阶段，避免用一次 `HttpClient.getUrl` 把 DNS 与连接过程
/// 一起封装掉：
///
/// ```
/// InternetAddress.lookup  →  DNS
/// Socket.connect          →  TCP
/// SecureSocket.secure     →  TLS（复用上一步的 TCP 连接）
/// HttpClient HEAD/GET     →  HTTP
/// ```
///
/// 所有请求都是只读探测：不携带任何 Cookie / Authorization，不提交表单、
/// 不执行登录、不访问需要业务权限的接口。目的只是确认网络路径是否可达。
class NetworkDiagnosticService {
  NetworkDiagnosticService({
    this.dnsTimeout = const Duration(seconds: 5),
    this.connectTimeout = const Duration(seconds: 6),
    this.tlsTimeout = const Duration(seconds: 6),
    this.httpTimeout = const Duration(seconds: 8),
    this.retryDelay = const Duration(milliseconds: 400),
    this.port = 443,
    this.concurrency = 2,
    this.portTimeout = const Duration(seconds: 3),
    this.portConcurrency = 4,
  });

  /// DNS 解析超时。
  final Duration dnsTimeout;

  /// TCP 连接超时。
  final Duration connectTimeout;

  /// TLS 握手超时。
  final Duration tlsTimeout;

  /// HTTP 请求超时。
  final Duration httpTimeout;

  /// 网络层临时失败时，重试前等待的时间（只重试一次）。
  final Duration retryDelay;

  /// 探测端口。四个目标都是 HTTPS，固定 443。
  final int port;

  /// 并发上限：避免诊断本身同时发起大量连接。
  final int concurrency;

  /// 单个 TCP 端口连接的超时时间。
  final Duration portTimeout;

  /// 端口矩阵的并发上限（仅 TCP 连接，不含 TLS/HTTP）。
  final int portConcurrency;

  /// 与教务 / IDS 请求完全一致的 User-Agent。
  ///
  /// 诊断的目的是「复现 App 访问学校站点时的真实链路」：UA 若与业务请求不同，
  /// 网关按 UA 分流或拦截时，诊断结论就代表不了 App 的真实处境。
  static final String _userAgent = AppUserAgent.desktop;

  /// 跳转跟随上限：避免重定向环把诊断拖住。
  static const _maxRedirectHops = 3;

  /// 依次检测全部目标，结果顺序与入参一致。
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

  /// 检测一组目标的常用 TCP 端口；只做三次握手，不发送业务数据。
  Future<List<NetworkPortResult>> diagnosePorts(
    List<NetworkPortTarget> targets, {
    void Function(NetworkPortTarget target, int port)? onStart,
    void Function(NetworkPortResult result)? onResult,
  }) {
    return runNetworkPortDiagnostic(
      targets,
      _probePort,
      concurrency: portConcurrency,
      onStart: onStart,
      onResult: onResult,
    );
  }

  Future<NetworkPortResult> _probePort(
    NetworkPortTarget target,
    int port,
  ) async {
    final stopwatch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        target.host,
        port,
        timeout: portTimeout,
      );
      socket.destroy();
      stopwatch.stop();
      return NetworkPortResult(
        target: target,
        port: port,
        status: NetworkPortStatus.open,
        durationMs: stopwatch.elapsedMilliseconds,
      );
    } catch (error) {
      stopwatch.stop();
      final message = error.toString().toLowerCase();
      final NetworkPortStatus status;
      if (looksLikeNetworkTimeout(error)) {
        status = NetworkPortStatus.timeout;
      } else if (message.contains('refused') ||
          message.contains('rejected') ||
          message.contains('actively denied')) {
        status = NetworkPortStatus.closed;
      } else {
        status = NetworkPortStatus.unreachable;
      }
      return NetworkPortResult(
        target: target,
        port: port,
        status: status,
        durationMs: stopwatch.elapsedMilliseconds,
        errorType: error.runtimeType.toString(),
        errorMessage: error.toString(),
      );
    }
  }

  /// 检测单个目标。
  Future<NetworkDiagnosticResult> diagnostic(
    NetworkDiagnosticTarget target,
  ) async {
    final stopwatch = Stopwatch()..start();

    // DNS 失败时后续 TCP / TLS / HTTP 一律不再执行。
    final dns = await _probeDns(target.host);
    if (!dns.success) {
      stopwatch.stop();
      return NetworkDiagnosticResult(
        target: target,
        status: NetworkDiagnosticStatus.dnsFailure,
        totalMs: stopwatch.elapsedMilliseconds,
        dns: dns,
        errorType: dns.errorType,
        errorMessage: dns.errorMessage,
      );
    }

    final connection = await _probeConnection(target.host);
    if (!connection.tcpSuccess || !connection.tlsSuccess) {
      stopwatch.stop();
      return NetworkDiagnosticResult(
        target: target,
        status: statusForConnection(
          tcpSuccess: connection.tcpSuccess,
          tlsSuccess: connection.tlsSuccess,
          timedOut: connection.timedOut,
        ),
        totalMs: stopwatch.elapsedMilliseconds,
        dns: dns,
        connection: connection,
        errorType: connection.errorType,
        errorMessage: connection.errorMessage,
      );
    }

    final http = await RequestManager.instance.run(
      lane: 'diagnostic',
      label: 'HTTP 探测 ${target.uri.host}',
      task: () => _probeHttp(target.uri),
    );
    stopwatch.stop();
    return NetworkDiagnosticResult(
      target: target,
      status: statusForHttp(
        gotResponse: http.gotResponse,
        timedOut: http.timedOut,
      ),
      totalMs: stopwatch.elapsedMilliseconds,
      dns: dns,
      connection: connection,
      http: http,
      errorType: http.gotResponse ? null : http.errorType,
      errorMessage: http.gotResponse ? null : http.errorMessage,
    );
  }

  Future<DnsDiagnosticInfo> _probeDns(String host) async {
    final stopwatch = Stopwatch()..start();
    try {
      final addresses = await InternetAddress.lookup(host).timeout(dnsTimeout);
      stopwatch.stop();
      if (addresses.isEmpty) {
        return DnsDiagnosticInfo(
          success: false,
          durationMs: stopwatch.elapsedMilliseconds,
          errorType: 'SocketException',
          errorMessage: 'DNS 未返回任何地址：$host',
        );
      }
      return DnsDiagnosticInfo(
        success: true,
        durationMs: stopwatch.elapsedMilliseconds,
        addresses: addresses
            .map((address) => address.address)
            .toSet()
            .toList(growable: false),
      );
    } catch (error) {
      stopwatch.stop();
      return DnsDiagnosticInfo(
        success: false,
        durationMs: stopwatch.elapsedMilliseconds,
        errorType: error.runtimeType.toString(),
        errorMessage: error.toString(),
      );
    }
  }

  /// 先 TCP 再 TLS；临时失败只重试一次，超时不重试（避免用户久等）。
  Future<ConnectionDiagnosticInfo> _probeConnection(String host) async {
    final first = await _attemptConnection(host);
    if ((first.tcpSuccess && first.tlsSuccess) || first.timedOut) return first;
    await Future<void>.delayed(retryDelay);
    return _attemptConnection(host);
  }

  Future<ConnectionDiagnosticInfo> _attemptConnection(String host) async {
    final stopwatch = Stopwatch()..start();

    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: connectTimeout);
    } catch (error) {
      stopwatch.stop();
      return ConnectionDiagnosticInfo(
        tcpSuccess: false,
        tlsSuccess: false,
        durationMs: stopwatch.elapsedMilliseconds,
        timedOut: looksLikeNetworkTimeout(error),
        errorType: error.runtimeType.toString(),
        errorMessage: error.toString(),
      );
    }

    final tcpMs = stopwatch.elapsedMilliseconds;
    try {
      // 复用已建立的 TCP 连接做 TLS 握手，避免为分层检测重复建连。
      final secure = await SecureSocket.secure(
        socket,
        host: host,
      ).timeout(tlsTimeout);
      secure.destroy();
      stopwatch.stop();
      return ConnectionDiagnosticInfo(
        tcpSuccess: true,
        tlsSuccess: true,
        durationMs: stopwatch.elapsedMilliseconds,
        tcpDurationMs: tcpMs,
        tlsDurationMs: stopwatch.elapsedMilliseconds - tcpMs,
      );
    } catch (error) {
      socket.destroy();
      stopwatch.stop();
      return ConnectionDiagnosticInfo(
        tcpSuccess: true,
        tlsSuccess: false,
        durationMs: stopwatch.elapsedMilliseconds,
        tcpDurationMs: tcpMs,
        tlsDurationMs: stopwatch.elapsedMilliseconds - tcpMs,
        timedOut: looksLikeNetworkTimeout(error),
        errorType: error.runtimeType.toString(),
        errorMessage: error.toString(),
      );
    }
  }

  /// 发送一次只读的 HTTP 请求：优先 HEAD，服务端不支持时退回 GET。
  ///
  /// 请求的是目标的**真实业务地址**（不是根路径 `/`），只要拿到响应头即视为
  /// 可达——**不读取正文，不解析 HTML，不判断状态码含义**。
  ///
  /// 收到 3xx 时不会把裸状态码当成最终结论：会顺带跟一遍跳转链路，把最终
  /// 落点记录下来，避免"302 到底是真的跳登录、还是网关/劫持"这种歧义。
  /// 跟丢了也不影响结论——真实业务地址本身已经响应过。
  Future<HttpDiagnosticInfo> _probeHttp(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = httpTimeout
      ..autoUncompress = false;
    final stopwatch = Stopwatch()..start();
    var method = 'HEAD';

    try {
      var response = await _open(client, method, uri);
      if (response.statusCode == HttpStatus.methodNotAllowed ||
          response.statusCode == HttpStatus.notImplemented) {
        await _discard(response);
        method = 'GET';
        response = await _open(client, method, uri);
      }
      final statusCode = response.statusCode;
      final location = response.headers.value(HttpHeaders.locationHeader);
      await _discard(response);

      var finalStatus = statusCode;
      var redirects = 0;
      String? finalUri;
      if (_isRedirect(statusCode) && (location ?? '').isNotEmpty) {
        final redirectTarget = uri.resolve(location!);
        finalUri = redirectTarget.toString();
        try {
          final followed = await _followRedirects(
            client,
            method,
            redirectTarget,
          );
          finalStatus = followed.statusCode;
          redirects = followed.hops;
          finalUri = followed.uri.toString();
        } catch (_) {
          // 跳转目标不可达：保留首个响应与跳转目标，结论仍是"可达"。
        }
      }

      stopwatch.stop();
      return HttpDiagnosticInfo(
        gotResponse: true,
        method: method,
        statusCode: finalStatus,
        durationMs: stopwatch.elapsedMilliseconds,
        redirects: redirects,
        finalUri: finalUri,
      );
    } catch (error) {
      stopwatch.stop();
      return HttpDiagnosticInfo(
        gotResponse: false,
        method: method,
        durationMs: stopwatch.elapsedMilliseconds,
        timedOut: looksLikeNetworkTimeout(error),
        errorType: error.runtimeType.toString(),
        errorMessage: error.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// 跟随跳转链路，返回最终落点与跳转次数。超过上限即停，避免死循环。
  Future<_RedirectResult> _followRedirects(
    HttpClient client,
    String method,
    Uri first,
  ) async {
    var current = first;
    var status = 0;
    var hops = 0;
    while (hops < _maxRedirectHops) {
      final response = await _open(client, method, current);
      hops++;
      status = response.statusCode;
      final location = response.headers.value(HttpHeaders.locationHeader);
      await _discard(response);
      if (!_isRedirect(status) || (location ?? '').isEmpty) break;
      current = current.resolve(location!);
    }
    return _RedirectResult(uri: current, statusCode: status, hops: hops);
  }

  Future<HttpClientResponse> _open(
    HttpClient client,
    String method,
    Uri uri,
  ) async {
    final request = await client.openUrl(method, uri).timeout(httpTimeout);
    // 自己控制跳转（见 _followRedirects），不交给 HttpClient 静默追。
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    return request.close().timeout(httpTimeout);
  }

  /// 丢弃响应正文：正文内容与"网络可达性"无关，不下载、不分析。
  Future<void> _discard(HttpClientResponse response) async {
    try {
      await response.drain<void>().timeout(httpTimeout);
    } catch (_) {
      // 正文读取失败不影响结论：响应头已经拿到，可达性已确认。
    }
  }

  static bool _isRedirect(int statusCode) =>
      statusCode >= 300 && statusCode < 400;
}

/// 一次跳转跟随的结果。
class _RedirectResult {
  const _RedirectResult({
    required this.uri,
    required this.statusCode,
    required this.hops,
  });

  /// 最后一跳请求的地址。
  final Uri uri;
  final int statusCode;
  final int hops;
}
