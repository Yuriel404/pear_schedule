import 'dart:async';

import 'package:http/http.dart' as http;

import 'njust_session.dart';
import 'session_exception.dart';
import 'webvpn_channel.dart';

/// 通道自检里单个步骤的结论。
enum ChannelProbeOutcome {
  /// 达到预期。
  ok,

  /// 通了，但结果不完整（例如站点可达、登录态已失效）。
  warning,

  /// 这一步失败。
  failed,

  /// 当前设置下这一步不适用。
  skipped,
}

/// 一个步骤的结果。
///
/// [detail] 是给用户直接看的一句话，不带技术堆栈；失败原因只保留一句可核对的
/// 描述（超时多少秒、HTTP 状态码），完整异常已经进诊断日志。
class ChannelProbeStep {
  const ChannelProbeStep({
    required this.title,
    required this.outcome,
    required this.detail,
    this.durationMs,
  });

  final String title;
  final ChannelProbeOutcome outcome;
  final String detail;
  final int? durationMs;
}

/// 一次通道自检的完整报告。
class ChannelProbeReport {
  const ChannelProbeReport({
    required this.mode,
    required this.steps,
    required this.finishedAt,
  });

  /// 自检时的通道设置，用于显示「按哪种方式测的」。
  final NetworkChannel mode;

  final List<ChannelProbeStep> steps;
  final DateTime finishedAt;

  /// 没有任何步骤失败。
  bool get ok =>
      !steps.any((step) => step.outcome == ChannelProbeOutcome.failed);
}

/// 网络通道自检。
///
/// 只做 GET 请求，不改登录态、不写业务缓存。三步各自独立报告结果，这样用户
/// 能分清「网不通」「换不出票」「站点拒绝」三种不同的失败：
///
/// 1. 直连：忽略通道设置，直接访问目标站。
/// 2. WebVPN 门票：通道模式才需要，用本地 `CASTGC` 静默换票。
/// 3. 校内站点：按当前设置访问目标站，报告实际走的是哪条路。
class NetworkChannelProbe {
  NetworkChannelProbe(this._session);

  final NjustSession _session;

  /// 探针目标：教务系统首页。它是应用依赖最重的站点，512 字节级的探测页
  /// 说明不了问题。
  static final Uri target = Uri.parse('https://bkjw.njust.edu.cn/');

  /// 单步上限。通道与直连各试一次，最坏要等两轮，取 12 秒让整个自检留在
  /// 半分钟内。
  static const Duration stepTimeout = Duration(seconds: 12);

  /// 教务首页里「已登录」的标记。
  ///
  /// 纯 ASCII，因此不必关心 GBK 解码；用字节匹配可以避开 `response.body`
  /// 按错误字符集解码把内容弄坏的问题。
  static const String _loggedInMarker = 'Top1_divLoginName';

  Future<ChannelProbeReport> run() async {
    final mode = WebVpnChannel.mode;
    final steps = <ChannelProbeStep>[];

    steps.add(await _probeDirect());

    if (mode == NetworkChannel.direct) {
      steps.add(
        const ChannelProbeStep(
          title: 'WebVPN 门票',
          outcome: ChannelProbeOutcome.skipped,
          detail: '当前为直连，不需要门票',
        ),
      );
      steps.add(
        const ChannelProbeStep(
          title: '校内站点',
          outcome: ChannelProbeOutcome.skipped,
          detail: '当前为直连，结果见上一条',
        ),
      );
    } else {
      steps.add(await _probeTicket());
      steps.add(await _probeTarget());
    }

    return ChannelProbeReport(
      mode: mode,
      steps: List<ChannelProbeStep>.unmodifiable(steps),
      finishedAt: DateTime.now(),
    );
  }

  Future<ChannelProbeStep> _probeDirect() async {
    final watch = Stopwatch()..start();
    try {
      final response = await _session.get(
        target,
        bypassChannel: true,
        timeout: stepTimeout,
        label: '通道自检/直连',
      );
      watch.stop();
      return _describeResponse(
        title: '直连',
        route: '直连',
        response: response,
        elapsedMs: watch.elapsedMilliseconds,
      );
    } catch (error) {
      watch.stop();
      return ChannelProbeStep(
        title: '直连',
        outcome: ChannelProbeOutcome.failed,
        detail: '直连不可用：${_describeError(error)}',
        durationMs: watch.elapsedMilliseconds,
      );
    }
  }

  Future<ChannelProbeStep> _probeTicket() async {
    final watch = Stopwatch()..start();
    try {
      await _session.ensureWebVpnTicket();
      watch.stop();
      return ChannelProbeStep(
        title: 'WebVPN 门票',
        outcome: ChannelProbeOutcome.ok,
        detail: '已用统一身份认证凭据换到门票',
        durationMs: watch.elapsedMilliseconds,
      );
    } on SessionExpiredException catch (error) {
      watch.stop();
      return ChannelProbeStep(
        title: 'WebVPN 门票',
        outcome: ChannelProbeOutcome.failed,
        detail: error.message,
        durationMs: watch.elapsedMilliseconds,
      );
    } catch (error) {
      watch.stop();
      return ChannelProbeStep(
        title: 'WebVPN 门票',
        outcome: ChannelProbeOutcome.failed,
        detail: '换票失败：${_describeError(error)}',
        durationMs: watch.elapsedMilliseconds,
      );
    }
  }

  Future<ChannelProbeStep> _probeTarget() async {
    // 请求发出去之前先记下「按当前设置会不会走通道」；自动模式下这个标记
    // 只在直连失败之后才会翻转，所以要等请求回来再读一次。
    final watch = Stopwatch()..start();
    try {
      final response = await _session.get(
        target,
        timeout: stepTimeout,
        label: '通道自检/目标',
      );
      watch.stop();
      final viaChannel =
          WebVpnChannel.shouldWrap(target) ||
          WebVpnChannel.hasAutoFallback(target);
      return _describeResponse(
        title: '校内站点',
        route: viaChannel ? '经 WebVPN' : '经直连',
        response: response,
        elapsedMs: watch.elapsedMilliseconds,
      );
    } catch (error) {
      watch.stop();
      return ChannelProbeStep(
        title: '校内站点',
        outcome: ChannelProbeOutcome.failed,
        detail: '访问教务系统失败：${_describeError(error)}',
        durationMs: watch.elapsedMilliseconds,
      );
    }
  }

  ChannelProbeStep _describeResponse({
    required String title,
    required String route,
    required http.Response response,
    required int elapsedMs,
  }) {
    if (response.statusCode != 200) {
      return ChannelProbeStep(
        title: title,
        outcome: ChannelProbeOutcome.failed,
        detail: '$route 访问教务系统返回 HTTP ${response.statusCode}',
        durationMs: elapsedMs,
      );
    }
    final loggedIn = _containsAscii(response.bodyBytes, _loggedInMarker);
    return ChannelProbeStep(
      title: title,
      outcome: loggedIn ? ChannelProbeOutcome.ok : ChannelProbeOutcome.warning,
      detail: loggedIn ? '$route 已连通教务系统，登录态有效' : '$route 能打开教务系统，但登录态已失效',
      durationMs: elapsedMs,
    );
  }

  /// 只保留一句可核对的失败描述：原始异常文本里有堆栈、有内部类型名，
  /// 直接显示对用户没有意义。
  String _describeError(Object error) {
    final text = error.toString();
    if (error is TimeoutException) {
      return '超过 ${stepTimeout.inSeconds} 秒没有响应';
    }
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup')) {
      return '无法建立连接';
    }
    if (text.contains('HandshakeException')) {
      return 'TLS 握手失败';
    }
    const prefix = 'Exception: ';
    if (text.startsWith(prefix)) return text.substring(prefix.length);
    return text;
  }

  bool _containsAscii(List<int> bytes, String needle) {
    if (bytes.isEmpty || needle.isEmpty) return false;
    final pattern = needle.codeUnits;
    final last = bytes.length - pattern.length;
    for (var start = 0; start <= last; start += 1) {
      if (bytes[start] != pattern[0]) continue;
      var matched = true;
      for (var offset = 1; offset < pattern.length; offset += 1) {
        if (bytes[start + offset] != pattern[offset]) {
          matched = false;
          break;
        }
      }
      if (matched) return true;
    }
    return false;
  }
}
