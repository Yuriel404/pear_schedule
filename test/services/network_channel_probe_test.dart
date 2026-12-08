import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:njust_schedule/services/network_channel_probe.dart';
import 'package:njust_schedule/services/njust_session.dart';
import 'package:njust_schedule/services/session_exception.dart';
import 'package:njust_schedule/services/webvpn_channel.dart';

/// 按调用方意图返回预设结果的假会话。
class _FakeSession extends NjustSession {
  _FakeSession({
    this.directResponse,
    this.directError,
    this.ticketError,
    this.targetResponse,
    this.targetError,
  }) : super(client: HttpClient());

  final http.Response? directResponse;
  final Object? directError;
  final Object? ticketError;
  final http.Response? targetResponse;
  final Object? targetError;

  /// 记录每次请求是否绕过通道，用于断言自检步骤真的分开走。
  final List<bool> bypassFlags = <bool>[];

  @override
  Future<void> ensureWebVpnTicket() async {
    final error = ticketError;
    if (error != null) throw error;
  }

  @override
  Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    Duration? timeout,
    bool bypassChannel = false,
  }) async {
    bypassFlags.add(bypassChannel);
    final error = bypassChannel ? directError : targetError;
    if (error != null) throw error;
    final response = bypassChannel ? directResponse : targetResponse;
    if (response == null) throw StateError('未预设响应');
    // 自动模式：直连失败后真实会话会记下这台主机，这里模拟同一步。
    if (!bypassChannel && WebVpnChannel.mode == NetworkChannel.automatic) {
      WebVpnChannel.markAutoFallback(uri);
    }
    return response;
  }
}

http.Response _page({required bool loggedIn, int statusCode = 200}) {
  final body = loggedIn
      ? '<span id="Top1_divLoginName">张三</span>'
      : '<form id="loginForm"></form>';
  return http.Response.bytes(
    Uint8List.fromList(body.codeUnits),
    statusCode,
    headers: const {'content-type': 'text/html'},
  );
}

ChannelProbeStep _step(ChannelProbeReport report, String title) =>
    report.steps.firstWhere((step) => step.title == title);

void main() {
  tearDown(() => WebVpnChannel.configure(NetworkChannel.direct));

  test('直连模式下只测直连，通道两步标记为不适用', () async {
    WebVpnChannel.configure(NetworkChannel.direct);
    final session = _FakeSession(directResponse: _page(loggedIn: true));
    final report = await NetworkChannelProbe(session).run();

    expect(report.mode, NetworkChannel.direct);
    expect(report.ok, isTrue);
    expect(_step(report, '直连').outcome, ChannelProbeOutcome.ok);
    expect(_step(report, 'WebVPN 门票').outcome, ChannelProbeOutcome.skipped);
    expect(_step(report, '校内站点').outcome, ChannelProbeOutcome.skipped);
    // 直连测试之后不应再发第二条请求。
    expect(session.bypassFlags, [true]);
  });

  test('直连失败时把原因写成一句可核对的话', () async {
    WebVpnChannel.configure(NetworkChannel.direct);
    final session = _FakeSession(
      directError: const SocketException('Failed host lookup'),
    );
    final report = await NetworkChannelProbe(session).run();

    final direct = _step(report, '直连');
    expect(direct.outcome, ChannelProbeOutcome.failed);
    expect(direct.detail, contains('无法建立连接'));
    expect(report.ok, isFalse);
  });

  test('仅 WebVPN 模式下三步都跑，登录态失效只算警告', () async {
    WebVpnChannel.configure(NetworkChannel.webvpn);
    final session = _FakeSession(
      directResponse: _page(loggedIn: true),
      targetResponse: _page(loggedIn: false),
    );
    final report = await NetworkChannelProbe(session).run();

    expect(_step(report, '直连').outcome, ChannelProbeOutcome.ok);
    expect(_step(report, 'WebVPN 门票').outcome, ChannelProbeOutcome.ok);
    expect(_step(report, '校内站点').outcome, ChannelProbeOutcome.warning);
    expect(report.ok, isTrue);
    expect(session.bypassFlags, [true, false]);
  });

  test('换不出门票时如实报告，并把目标站的失败分开记', () async {
    WebVpnChannel.configure(NetworkChannel.webvpn);
    final session = _FakeSession(
      ticketError: SessionExpiredException('无法建立 WebVPN 会话，请重新登录统一身份认证'),
      targetError: SessionExpiredException('无法建立 WebVPN 会话，请重新登录统一身份认证'),
    );
    final report = await NetworkChannelProbe(session).run();

    final ticket = _step(report, 'WebVPN 门票');
    expect(ticket.outcome, ChannelProbeOutcome.failed);
    expect(ticket.detail, '无法建立 WebVPN 会话，请重新登录统一身份认证');
    expect(_step(report, '校内站点').outcome, ChannelProbeOutcome.failed);
    expect(report.ok, isFalse);
  });

  test('自动模式下站点那一步报告实际走的通道', () async {
    WebVpnChannel.configure(NetworkChannel.automatic);
    final session = _FakeSession(
      directError: const SocketException('Connection refused'),
      targetResponse: _page(loggedIn: true),
    );
    final report = await NetworkChannelProbe(session).run();

    expect(_step(report, '直连').outcome, ChannelProbeOutcome.failed);
    expect(_step(report, '校内站点').detail, contains('经 WebVPN'));
  });

  test('非 200 响应不能被当成连通', () async {
    WebVpnChannel.configure(NetworkChannel.direct);
    final session = _FakeSession(
      directResponse: _page(loggedIn: true, statusCode: 503),
    );
    final report = await NetworkChannelProbe(session).run();

    final direct = _step(report, '直连');
    expect(direct.outcome, ChannelProbeOutcome.failed);
    expect(direct.detail, contains('503'));
  });
}
