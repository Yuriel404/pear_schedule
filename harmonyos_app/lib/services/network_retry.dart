import 'dart:async';
import 'dart:io';

/// 网络请求的静默重试。
///
/// 校园网、宿舍 Wi-Fi、蜂窝数据在认证跳转上经常会"抖一下"：连接被提前关闭
/// （`HttpConnection closed before full header was received`）、DNS 拿不到、
/// 握手失败、超时……这些都不是学生的错，一次抖动也不该惊动他。
///
/// 因此这里只做一件事：[runWithNetworkRetry] 按退避重发**同一**个请求，
/// 全程用户无感；重试耗尽后把**原始异常原样上抛**，
/// 由上层按既有方式处理与展示——不做任何文案改写。
///
/// 重试的取舍见 [isTransientNetworkError]：只对连接层面的失败重来，
/// 业务层面的失败（账密、验证码）一次就够，避免触发学校风控。

/// 一次请求默认的尝试次数（含首次）。
const int defaultNetworkAttempts = 3;

/// 默认退避：两次尝试之间的等待。等得比"抖一下"久一点，比"用户以为卡死"短一点。
const List<Duration> defaultNetworkRetryDelays = [
  Duration(milliseconds: 600),
  Duration(milliseconds: 1800),
];

/// 是否是**值得重试**的瞬时错误。
///
/// 只认"连接层面"的失败：连接被重置/提前关闭、握手失败、超时、DNS 失败。
/// 业务层面的失败（账号密码错误、验证码错误、页面改版）返回 false——
/// 重放登录请求不仅没有意义，还可能触发学校风控。
bool isTransientNetworkError(Object error) {
  if (error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is TlsException) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return _transientMarkers.any(text.contains);
}

/// 各种平台/包写法下的"网络抖了一下"标记（已转小写比较）。
const List<String> _transientMarkers = [
  // Dart 原生最常见的两种：headers 没读完就断了。
  'httpconnection closed before full header',
  'connection closed before full header',
  'unexpected end of file',
  'connection reset',
  'connection refused',
  'connection failed',
  'connection aborted',
  'software caused connection abort',
  'failed host lookup',
  'network is unreachable',
  'no address associated with hostname',
  'nodename nor servname provided',
  'timed out',
  'networkerror',
  // package:http 抛出的是 ClientException（例如 `Connection closed before ...`）。
  'clientexception',
  // Web 端由浏览器抛出的网络错误。
  'xmlhttprequest',
];

/// 带退避的静默重试执行器。
///
/// [action] 必须是可以安全重跑的动作（例如"重新发起一次连接"）；
/// 是否重试由 [shouldRetry] 决定，默认 [isTransientNetworkError]。
/// 重试耗尽后**原样抛出最后一次的异常**，不做任何改写。
/// [onRetry] 只用于写日志，不产生用户可见反馈。
Future<T> runWithNetworkRetry<T>(
  Future<T> Function() action, {
  int attempts = defaultNetworkAttempts,
  List<Duration> delays = defaultNetworkRetryDelays,
  bool Function(Object error)? shouldRetry,
  void Function(Object error, int attempt, Duration delay)? onRetry,
}) async {
  final decideRetry = shouldRetry ?? isTransientNetworkError;
  Object? lastError;
  for (var attempt = 1; attempt <= attempts; attempt++) {
    try {
      return await action();
    } catch (error) {
      lastError = error;
      final canRetry = attempt < attempts && decideRetry(error);
      if (!canRetry) rethrow;
      final index = (attempt - 1).clamp(0, delays.length - 1);
      final delay = delays[index];
      onRetry?.call(error, attempt, delay);
      await Future<void>.delayed(delay);
    }
  }
  // 循环里要么 return，要么 rethrow；走到这里只是为了让分析器安心。
  throw lastError ?? StateError('网络重试意外结束');
}
