import 'dart:async';
import 'dart:io';

import 'diagnostic_log.dart';
import 'network_dns_io.dart';

/// 自定义 `HttpClient.connectionFactory`：接管**TCP 连接的建立**。
///
/// 只做三件事：解析得到多个 IP → 择优排序 → 多 IP 竞速（per-IP 独立超时、
/// 失败熔断）。HTTP 报文、TLS 握手（含 SNI 与严格证书校验）仍在 `HttpClient`
/// 里完成，不是自己实现 HTTP。
///
/// 竞速的落败连接会被 cancel，只把获胜的那个 `ConnectionTask` 交回
/// HttpClient（`ConnectionTask` 是 final class，无法自己实现，只能复用
/// `Socket.startConnect` 产出的实例）。
class NetworkSocketFactory {
  NetworkSocketFactory({
    required IoDnsResolver resolver,
    DiagnosticLog? diagnostics,
  }) : _resolver = resolver,
       _diagnostics = diagnostics;

  final IoDnsResolver _resolver;
  final DiagnosticLog? _diagnostics;

  /// `HttpClient.connectionFactory` 的签名。
  Future<ConnectionTask<Socket>> call(
    Uri url,
    String? proxyHost,
    int? proxyPort,
  ) async {
    final host = url.host;
    final port = url.hasPort ? url.port : (url.scheme == 'https' ? 443 : 80);

    // 走代理时不自选 IP：与代理服务器的连接由 HttpClient 自己建立。
    if (proxyHost != null) {
      return Socket.startConnect(proxyHost, proxyPort ?? 80);
    }

    // 关键（踩过的坑）：一旦设置了 connectionFactory，dart:io 的 HttpClient
    // **不会**再做 TLS 升级（见 dart-sdk lib/_http/http_impl.dart：只有非工厂
    // 分支才走 SecureSocket.startConnect）。https 必须在这里就拿到安全连接，
    // 否则浏览器/服务端会收到明文 HTTP —— 表现为
    // “400 The plain HTTP request was sent to HTTPS port”。
    if (url.scheme == 'https' && proxyHost == null) {
      // ConnectionTask 是 final class，无法把「自选 IP + 自己升级的 TLS」
      // 包装成 ConnectionTask 交回去，所以 https 只能按主机名建连：
      // SNI 与严格证书校验都在，只是不走自选 IP。
      return SecureSocket.startConnect(url.host, port);
    }

    final config = _resolver.config;
    final answers = await _resolver.resolve(host);
    final order = _resolver
        .candidateAddresses(host, answers)
        .take(config.maxParallelAttempts)
        .toList();
    if (order.isEmpty) {
      throw SocketException('无法解析主机：$host');
    }

    final completer = Completer<ConnectionTask<Socket>>();
    final tasks = <ConnectionTask<Socket>>[];
    final stopwatch = Stopwatch()..start();
    var started = 0;
    var finished = 0;
    var cancelled = false;
    Object? lastError;

    Future<void> attempt(String address) async {
      try {
        final task = await Socket.startConnect(address, port);
        tasks.add(task);
        // 关键：超时按单个 IP 计（`startConnect` 本身没有 timeout 参数），
        // 黑洞 IP 只浪费这一份预算，不再拖死整个请求。
        final socket = await task.socket.timeout(
          config.perIpConnectTimeout,
          onTimeout: () {
            task.cancel();
            throw TimeoutException(
              '连接 $address:$port 超时',
              config.perIpConnectTimeout,
            );
          },
        );
        if (cancelled || completer.isCompleted) {
          socket.destroy();
          return;
        }
        final elapsed = stopwatch.elapsedMilliseconds;
        _resolver.reportSuccess(host, address, elapsed);
        _diagnostics?.addAction(
          '网络连接',
          detail: '$host 选中 $address，用时 ${elapsed}ms',
        );
        completer.complete(task);
      } catch (error) {
        // 单个 IP 失败：熔断它 + 作废解析缓存（服务器换 IP 时靠后者自愈）。
        _resolver.reportFailure(host, address);
        lastError = error;
        _diagnostics?.addAction(
          '网络连接失败',
          detail: '$host 经 $address 失败：$error',
          isError: true,
        );
      } finally {
        finished++;
        if (finished >= order.length && !completer.isCompleted) {
          completer.completeError(
            lastError ?? SocketException('无法连接到主机：$host'),
          );
        }
      }
    }

    void scheduleNext() {
      if (cancelled || completer.isCompleted || started >= order.length) return;
      unawaited(attempt(order[started++]));
      if (started < order.length) {
        // 首选迟迟连不上时并发发起下一个（Happy Eyeballs 风格）。
        Timer(config.raceDelay, scheduleNext);
      }
    }

    scheduleNext();

    final winner = await completer.future;
    cancelled = true;
    for (final task in tasks) {
      if (!identical(task, winner)) {
        task.cancel();
      }
    }
    return winner;
  }
}
