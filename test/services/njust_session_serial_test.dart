import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/services/njust_session.dart';

/// 登录阶段守「任何时刻只有一个在途」；CASTGC 就绪后业务阶段允许并发。
///
/// 探针替掉真实 HttpClient，在 `openUrl` 上做手脚：如果两条请求真的并发建连，
/// `maxActive` 会变成 2。
void main() {
  test('同一会话上的并发请求实际串行执行', () async {
    final probe = _ConcurrencyProbe();
    final session = NjustSession(client: probe);

    await Future.wait([
      session.get(Uri.parse('https://a.njust.edu.cn/first')),
      session.get(Uri.parse('https://a.njust.edu.cn/second')),
    ]);

    expect(probe.maxActive, 1, reason: '同时只应有一个请求在途');
    expect(probe.opened, ['/first', '/second'], reason: '先提交先执行');
  });

  test('CASTGC 就绪后业务请求可以并发', () async {
    final probe = _ConcurrencyProbe();
    final session = NjustSession(client: probe);
    session.importSessionCookies([
      {
        'name': 'CASTGC',
        'value': 'TGT-1',
        'domain': 'njust.edu.cn',
        'path': '/',
        'hostOnly': false,
        'secure': true,
        'httpOnly': true,
        'expires': null,
      },
    ]);

    await Future.wait([
      session.get(Uri.parse('https://a.njust.edu.cn/first')),
      session.get(Uri.parse('https://a.njust.edu.cn/second')),
    ]);

    expect(probe.maxActive, 2, reason: 'CASTGC 之后换 ST / 业务页可以并行');
  });

  test('超时后以 TimeoutException 结束，并让出队列', () async {
    final probe = _ConcurrencyProbe(slow: const Duration(milliseconds: 200));
    final session = NjustSession(client: probe);

    await expectLater(
      session.get(
        Uri.parse('https://a.njust.edu.cn/slow'),
        timeout: const Duration(milliseconds: 50),
      ),
      throwsA(isA<TimeoutException>()),
    );

    // 挂住的请求已放弃等待：下一条必须能正常跑完，否则串行就变成全局阻塞。
    final next = await session.get(Uri.parse('https://a.njust.edu.cn/next'));
    expect(next.statusCode, 200);
    expect(probe.opened, ['/slow', '/next']);
  });
}

class _ConcurrencyProbe implements HttpClient {
  _ConcurrencyProbe({this.slow = const Duration(milliseconds: 20)});

  /// 每次建连「卡」多久，用来制造可观测的并发窗口与超时。
  final Duration slow;

  int active = 0;
  int maxActive = 0;
  final List<String> opened = [];

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    active++;
    maxActive = math.max(maxActive, active);
    opened.add(url.path);
    // 留出窗口：真有并发的话，第二条一定会在第一条返回前进来。
    await Future<void>.delayed(slow);
    return _ProbeRequest(this);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ProbeRequest implements HttpClientRequest {
  _ProbeRequest(this.probe);

  final _ConcurrencyProbe probe;

  @override
  bool followRedirects = false;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  int contentLength = 0;
  @override
  final HttpHeaders headers = _ProbeHeaders();
  @override
  final List<Cookie> cookies = [];

  @override
  void add(List<int> data) {}

  @override
  Future<HttpClientResponse> close() async {
    probe.active--;
    return _ProbeResponse();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ProbeResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  String get reasonPhrase => 'OK';
  @override
  final HttpHeaders headers = _ProbeHeaders();
  @override
  final List<Cookie> cookies = [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(utf8.encode('ok')).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ProbeHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name] = [value.toString()];
  }

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach(action);
  }

  @override
  String? value(String name) => _values[name]?.join(',');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
