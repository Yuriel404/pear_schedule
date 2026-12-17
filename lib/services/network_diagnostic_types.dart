/// 「网络诊断」的数据模型与纯逻辑。
///
/// 这一层刻意不依赖 `dart:io`，因此可以同时被 IO 实现与 Web 实现复用，
/// 也方便在单元测试里直接构造结果对象。
///
/// 设计前提：本功能只回答「当前设备能否通过网络访问这个目标域名」，
/// **不**判断教务系统是否正常、账号是否有效、页面是否为错误页。
/// 因此只要收到了服务器的 HTTP 响应（无论状态码是 200 还是 500），
/// 就一律视为「网络可达」。
library;

import 'dart:async';

/// 一个检测目标：显示名称 + 域名 + 真实业务路径。
///
/// DNS / TCP / TLS 按 [host] 检测；HTTP 阶段请求的是 [uri]
/// ——即 App 实际访问的那条业务地址，而不是根路径 `/`。
/// 请求根路径容易被网关、端口占位页或劫持页返回一个与业务无关的 3xx，
/// 拿它判断"可达"证据不足；请求真实业务地址才是在问"这个服务通不通"。
class NetworkDiagnosticTarget {
  const NetworkDiagnosticTarget({
    required this.name,
    required this.host,
    this.path = '/',
  });

  final String name;
  final String host;

  /// 真实业务路径（可含查询串）。
  final String path;

  /// HTTP 阶段实际请求的地址。
  Uri get uri => Uri.parse('https://$host$path');
}

/// 梨课程依赖的服务。第一版固定为这四个，顺序即界面展示顺序。
///
/// 路径全部取自 App 自己使用的真实业务地址（见 `njust_jwc_service.dart`
/// 与 `remote_content_service.dart`），不额外构造新的请求。
const List<NetworkDiagnosticTarget> kNetworkDiagnosticTargets = [
  NetworkDiagnosticTarget(
    name: '南京理工大学认证系统',
    host: 'ids.njust.edu.cn',
    // App 登录时请求的统一身份认证入口。
    path: '/authserver/login?service=https%3A%2F%2Fehall2.njust.edu.cn%2Flogin',
  ),
  NetworkDiagnosticTarget(
    name: '本科教务系统',
    host: 'bkjw.njust.edu.cn',
    // App 拉取课表时请求的地址。
    path: '/njlgdx/xskb/xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL',
  ),
  NetworkDiagnosticTarget(
    name: '研究生系统',
    host: 'yjs.njust.edu.cn',
    // 研究生门户的菜单基地址（未登录时由服务端 302 到统一身份认证）。
    path: '/Gstudent/',
  ),
  NetworkDiagnosticTarget(
    name: '梨课程网络资源',
    host: 'course-cdn.njust.store',
    // 云端校历 / 公告 / 更新信息所在的静态资源。
    path: '/NJUSTSchedule/package_info.json',
  ),
];

/// 需要检测的一组 TCP 端口。
///
/// 服务可达性（DNS/TLS/HTTPS）与端口开放性是两件事：80/8080/8443 没开
/// 并不代表 443 上的业务不可用。因此端口结果单独展示，不参与整体可达性判定。
class NetworkPortTarget {
  const NetworkPortTarget({
    required this.name,
    required this.host,
    required this.ports,
  });

  final String name;
  final String host;
  final List<int> ports;
}

/// 梨课程会接触到的学校服务及其常见 Web 端口。
///
/// 除了业务主入口的 443，额外覆盖 HTTP 跳转口（80）、备用 HTTP/HTTPS
/// 端口（8080/8443）。不同网络环境下开放情况不同，关闭的端口属于正常信息。
const List<NetworkPortTarget> kNetworkDiagnosticPortTargets = [
  NetworkPortTarget(
    name: '统一身份认证',
    host: 'ids.njust.edu.cn',
    ports: [443, 80, 8443, 8080],
  ),
  NetworkPortTarget(
    name: '本科教务系统',
    host: 'bkjw.njust.edu.cn',
    ports: [443, 80, 8443, 8080],
  ),
  NetworkPortTarget(
    name: '研究生系统',
    host: 'yjs.njust.edu.cn',
    ports: [443, 80, 8080],
  ),
  NetworkPortTarget(
    name: '一站式门户',
    host: 'ehall2.njust.edu.cn',
    ports: [443, 80, 8443, 8080],
  ),
  NetworkPortTarget(
    name: 'WebVPN 网关',
    host: 'webvpn.njust.edu.cn',
    ports: [443, 80, 8443, 8080],
  ),
  NetworkPortTarget(
    name: '梨课程网络资源',
    host: 'course-cdn.njust.store',
    ports: [443, 80, 8080],
  ),
];

/// 单个 TCP 端口的检测结论。
enum NetworkPortStatus {
  open,
  closed,
  timeout,
  unreachable,
  unsupported;

  String get label => switch (this) {
    NetworkPortStatus.open => '开放',
    NetworkPortStatus.closed => '已关闭',
    NetworkPortStatus.timeout => '超时',
    NetworkPortStatus.unreachable => '不可达',
    NetworkPortStatus.unsupported => '不支持',
  };

  bool get isOpen => this == NetworkPortStatus.open;
}

/// 单个端口的结果。
class NetworkPortResult {
  const NetworkPortResult({
    required this.target,
    required this.port,
    required this.status,
    this.durationMs,
    this.errorType,
    this.errorMessage,
  });

  final NetworkPortTarget target;
  final int port;
  final NetworkPortStatus status;
  final int? durationMs;
  final String? errorType;
  final String? errorMessage;
}

typedef NetworkPortProbe =
    Future<NetworkPortResult> Function(NetworkPortTarget target, int port);

/// 以受限并发执行端口探测，结果顺序与目标/端口顺序一致。
Future<List<NetworkPortResult>> runNetworkPortDiagnostic(
  List<NetworkPortTarget> targets,
  NetworkPortProbe probe, {
  int concurrency = 4,
  void Function(NetworkPortTarget target, int port)? onStart,
  void Function(NetworkPortResult result)? onResult,
}) async {
  final tasks = <({NetworkPortTarget target, int port})>[
    for (final target in targets)
      for (final port in target.ports) (target: target, port: port),
  ];
  if (tasks.isEmpty) return const [];
  final results = List<NetworkPortResult?>.filled(tasks.length, null);
  var cursor = 0;

  Future<void> worker() async {
    while (true) {
      final index = cursor++;
      if (index >= tasks.length) return;
      final task = tasks[index];
      onStart?.call(task.target, task.port);
      final result = await probe(task.target, task.port);
      results[index] = result;
      onResult?.call(result);
    }
  }

  final workers = concurrency.clamp(1, tasks.length);
  await Future.wait(List<Future<void>>.generate(workers, (_) => worker()));
  return [for (final result in results) ?result];
}

/// 单个目标的检测结论。
///
/// 状态只描述「网络是否可达」，不含任何业务含义。
enum NetworkDiagnosticStatus {
  /// 已完成 DNS / 连接 / 请求并收到服务器回应（任意 HTTP 状态码）。
  reachable,

  /// DNS 解析失败。后续步骤不再执行。
  dnsFailure,

  /// DNS 成功但无法建立 TCP 连接。
  connectFailure,

  /// 连接或请求超时。
  timeout,

  /// TLS/HTTPS 握手失败。
  tlsFailure,

  /// 其它未知错误。
  unknownFailure;

  /// 面向普通用户的状态名（原始异常只在详情里展示）。
  String get label => switch (this) {
    NetworkDiagnosticStatus.reachable => '网络可达',
    NetworkDiagnosticStatus.dnsFailure => '无法解析',
    NetworkDiagnosticStatus.connectFailure => '无法连接',
    NetworkDiagnosticStatus.timeout => '连接超时',
    NetworkDiagnosticStatus.tlsFailure => '安全连接失败',
    NetworkDiagnosticStatus.unknownFailure => '检测失败',
  };

  bool get isReachable => this == NetworkDiagnosticStatus.reachable;
}

/// DNS 阶段的结果。
class DnsDiagnosticInfo {
  const DnsDiagnosticInfo({
    required this.success,
    this.durationMs,
    this.addresses = const [],
    this.errorType,
    this.errorMessage,
  });

  final bool success;
  final int? durationMs;

  /// 解析到的地址；拿不到时为空列表（不伪造）。
  final List<String> addresses;
  final String? errorType;
  final String? errorMessage;
}

/// TCP + TLS 阶段的结果。
class ConnectionDiagnosticInfo {
  const ConnectionDiagnosticInfo({
    required this.tcpSuccess,
    required this.tlsSuccess,
    this.durationMs,
    this.tcpDurationMs,
    this.tlsDurationMs,
    this.timedOut = false,
    this.errorType,
    this.errorMessage,
  });

  final bool tcpSuccess;
  final bool tlsSuccess;

  /// 连接阶段（TCP+TLS）总耗时。
  final int? durationMs;
  final int? tcpDurationMs;
  final int? tlsDurationMs;
  final bool timedOut;
  final String? errorType;
  final String? errorMessage;
}

/// HTTP 阶段的结果。
class HttpDiagnosticInfo {
  const HttpDiagnosticInfo({
    required this.gotResponse,
    this.method = '',
    this.statusCode,
    this.durationMs,
    this.timedOut = false,
    this.redirects = 0,
    this.finalUri,
    this.errorType,
    this.errorMessage,
  });

  /// 是否收到了服务器的 HTTP 响应。**任何状态码都算收到响应。**
  final bool gotResponse;
  final String method;

  /// 最终状态码：跟随重定向后取最后一跳的状态码。
  final int? statusCode;
  final int? durationMs;
  final bool timedOut;

  /// 成功跟随的跳转次数。
  final int redirects;

  /// 跳转落点：跟随成功时为最终地址，未能跟随时为首个跳转目标。
  /// 没有发生跳转时为 null。
  final String? finalUri;
  final String? errorType;
  final String? errorMessage;
}

/// 一个目标的完整检测结果。
class NetworkDiagnosticResult {
  const NetworkDiagnosticResult({
    required this.target,
    required this.status,
    this.totalMs,
    this.dns,
    this.connection,
    this.http,
    this.errorType,
    this.errorMessage,
  });

  final NetworkDiagnosticTarget target;
  final NetworkDiagnosticStatus status;

  /// 该目标从开始检测到得出结论的总耗时。
  final int? totalMs;

  /// DNS 阶段；Web 等无法分层检测的环境为 null（不做模拟）。
  final DnsDiagnosticInfo? dns;

  /// 连接阶段；Web 等无法分层检测的环境为 null（不做模拟）。
  final ConnectionDiagnosticInfo? connection;

  /// HTTP 阶段。
  final HttpDiagnosticInfo? http;

  /// 导致最终结论的原始异常类型与信息（原文保留，供详情展示）。
  final String? errorType;
  final String? errorMessage;
}

/// 整页的整体结论。
enum NetworkDiagnosticOverall {
  idle,
  running,
  allReachable,
  partial,
  noneReachable,
}

extension NetworkDiagnosticOverallLabel on NetworkDiagnosticOverall {
  String get label => switch (this) {
    NetworkDiagnosticOverall.idle => '尚未检测',
    NetworkDiagnosticOverall.running => '正在检测…',
    NetworkDiagnosticOverall.allReachable => '网络连接正常',
    NetworkDiagnosticOverall.partial => '部分服务无法访问',
    NetworkDiagnosticOverall.noneReachable => '当前网络可能无法访问梨课程相关服务',
  };
}

/// 由连接阶段的结果推导状态（此时 DNS 已成功）。
///
/// 只有当 TCP 与 TLS 都成功时才算「可达」——后续还需要 HTTP 阶段确认。
NetworkDiagnosticStatus statusForConnection({
  required bool tcpSuccess,
  required bool tlsSuccess,
  required bool timedOut,
}) {
  if (tcpSuccess && tlsSuccess) return NetworkDiagnosticStatus.reachable;
  if (timedOut) return NetworkDiagnosticStatus.timeout;
  if (!tcpSuccess) return NetworkDiagnosticStatus.connectFailure;
  return NetworkDiagnosticStatus.tlsFailure;
}

/// 由 HTTP 阶段的结果推导状态。
///
/// 收到任意 HTTP 响应都算「网络可达」，不区分状态码。
NetworkDiagnosticStatus statusForHttp({
  required bool gotResponse,
  required bool timedOut,
}) {
  if (gotResponse) return NetworkDiagnosticStatus.reachable;
  if (timedOut) return NetworkDiagnosticStatus.timeout;
  return NetworkDiagnosticStatus.unknownFailure;
}

/// 汇总整体结论。
NetworkDiagnosticOverall summarizeNetworkDiagnostic(
  List<NetworkDiagnosticResult> results,
) {
  if (results.isEmpty) return NetworkDiagnosticOverall.idle;
  final reachable = results.where((result) => result.status.isReachable).length;
  if (reachable == results.length) return NetworkDiagnosticOverall.allReachable;
  if (reachable == 0) return NetworkDiagnosticOverall.noneReachable;
  return NetworkDiagnosticOverall.partial;
}

/// 是否是「超时」类错误。各平台抛出的异常类型不一致，这里统一兜底判断。
bool looksLikeNetworkTimeout(Object error) {
  if (error is TimeoutException) return true;
  final text = error.toString().toLowerCase();
  return text.contains('timed out') || text.contains('timeout');
}

/// 单个目标的探测函数。
typedef NetworkDiagnosticProbe =
    Future<NetworkDiagnosticResult> Function(NetworkDiagnosticTarget target);

/// 以受限并发执行全部目标，避免诊断本身制造大量并发请求。
///
/// [concurrency] 会被夹在 `1..targets.length` 之间；结果顺序与 [targets] 一致。
Future<List<NetworkDiagnosticResult>> runNetworkDiagnostic(
  List<NetworkDiagnosticTarget> targets,
  NetworkDiagnosticProbe probe, {
  int concurrency = 2,
  void Function(NetworkDiagnosticTarget target)? onStart,
  void Function(NetworkDiagnosticResult result)? onResult,
}) async {
  if (targets.isEmpty) return const [];
  final results = List<NetworkDiagnosticResult?>.filled(targets.length, null);
  var cursor = 0;

  Future<void> worker() async {
    while (true) {
      final index = cursor++;
      if (index >= targets.length) return;
      final target = targets[index];
      onStart?.call(target);
      final result = await probe(target);
      results[index] = result;
      onResult?.call(result);
    }
  }

  final workers = concurrency.clamp(1, targets.length);
  await Future.wait(List<Future<void>>.generate(workers, (_) => worker()));
  return [for (final result in results) ?result];
}
