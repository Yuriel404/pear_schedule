import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:njust_schedule/services/network_dns.dart';
import 'package:njust_schedule/services/network_dns_io.dart';

/// 按 URI 返回假响应的 http 客户端（离线，不发真实请求）。
class _FakeHttpClient extends http.BaseClient {
  _FakeHttpClient(this._handler, {List<Uri>? calls}) : calls = calls ?? <Uri>[];

  final http.Response Function(Uri uri) _handler;
  final List<Uri> calls;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls.add(request.url);
    final response = _handler(request.url);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(<List<int>>[response.bodyBytes]),
      response.statusCode,
      request: request,
    );
  }
}

http.Response _dohResponse(String body) =>
    http.Response(body, 200, headers: <String, String>{'content-type': 'application/dns-json'});

/// 阿里云公共 DNS 的真实响应形态（TTL 300，单条 A 记录）。
const _aliyunBody = '''
{"Status":0,"TC":false,"RD":true,"RA":true,"AD":false,"CD":false,
 "Question":{"name":"bkjw.njust.edu.cn.","type":1},
 "Answer":[{"name":"bkjw.njust.edu.cn.","TTL":300,"type":1,"data":"202.119.80.178"}]}
''';

void main() {
  group('parseDnsJsonAnswers', () {
    test('解析 A 记录与 TTL', () {
      final answers = parseDnsJsonAnswers(jsonDecode(_aliyunBody));
      expect(answers.length, 1);
      expect(answers.single.address, '202.119.80.178');
      expect(answers.single.isIpv6, isFalse);
      expect(answers.single.ttlSeconds, 300);
    });

    test('解析 AAAA 记录', () {
      final answers = parseDnsJsonAnswers(
        jsonDecode(
          '{"Status":0,"Answer":[{"name":"a.cn.","TTL":600,"type":28,"data":"2001:da8::1"}]}',
        ),
      );
      expect(answers.single.isIpv6, isTrue);
      expect(answers.single.address, '2001:da8::1');
    });

    test('丢弃 CNAME 等非地址记录', () {
      final answers = parseDnsJsonAnswers(
        jsonDecode(
          '{"Status":0,"Answer":[{"type":5,"data":"cdn.example.com."},{"type":1,"data":"1.2.3.4"}]}',
        ),
      );
      expect(answers.map((a) => a.address), <String>['1.2.3.4']);
    });

    test('Status 非 0 视为失败', () {
      expect(parseDnsJsonAnswers(jsonDecode('{"Status":3}')), isEmpty);
    });

    test('异常形态不抛异常', () {
      expect(parseDnsJsonAnswers(null), isEmpty);
      expect(parseDnsJsonAnswers('not json'), isEmpty);
      expect(parseDnsJsonAnswers(<String, dynamic>{}), isEmpty);
      expect(
        parseDnsJsonAnswers(<String, dynamic>{'Status': 0, 'Answer': 'x'}),
        isEmpty,
      );
    });

    test('去重并去掉 FQDN 末尾的点', () {
      final answers = parseDnsJsonAnswers(
        jsonDecode(
          '{"Status":0,"Answer":[{"type":1,"data":"1.2.3.4."},{"type":1,"data":"1.2.3.4"}]}',
        ),
      );
      expect(answers.length, 1);
      expect(answers.single.address, '1.2.3.4');
    });
  });

  group('orderAddresses 择优排序', () {
    final now = DateTime(2026, 10, 1, 12);
    const noBreaker = <String, DateTime>{};

    test('剔除熔断中的 IP', () {
      final result = orderAddresses(
        candidates: <String>['1.1.1.1', '2.2.2.2'],
        breakerUntil: <String, DateTime>{'1.1.1.1': now.add(const Duration(seconds: 30))},
        rttMillis: const <String, int>{},
        lastGood: null,
        now: now,
      );
      expect(result, <String>['2.2.2.2']);
    });

    test('冷却结束后重新参与', () {
      final result = orderAddresses(
        candidates: <String>['1.1.1.1', '2.2.2.2'],
        breakerUntil: <String, DateTime>{'1.1.1.1': now.subtract(const Duration(seconds: 1))},
        rttMillis: const <String, int>{},
        lastGood: null,
        now: now,
      );
      expect(result, <String>['1.1.1.1', '2.2.2.2']);
    });

    test('上次成功过的 IP 优先', () {
      final result = orderAddresses(
        candidates: <String>['1.1.1.1', '2.2.2.2', '3.3.3.3'],
        breakerUntil: noBreaker,
        rttMillis: const <String, int>{},
        lastGood: '3.3.3.3',
        now: now,
      );
      expect(result.first, '3.3.3.3');
    });

    test('其余按历史握手耗时升序（线路快的先试）', () {
      final result = orderAddresses(
        candidates: <String>['slow', 'fast', 'mid'],
        breakerUntil: noBreaker,
        rttMillis: const <String, int>{'slow': 900, 'fast': 30, 'mid': 200},
        lastGood: null,
        now: now,
      );
      expect(result, <String>['fast', 'mid', 'slow']);
    });
  });

  group('IoDnsResolver', () {
    test('默认系统解析优先，DoH 只在系统失败时兜底', () async {
      final calls = <Uri>[];
      final client = _FakeHttpClient(
        (uri) => _dohResponse(_aliyunBody),
        calls: calls,
      );
      var systemCalls = 0;
      final resolver = IoDnsResolver(
        client: client,
        config: const NetworkDnsConfig(),
        systemLookup: (host, {required ipv6Enabled}) async {
          systemCalls++;
          return <DnsAnswer>[
            const DnsAnswer(address: '10.0.0.1', isIpv6: false, ttlSeconds: 0),
          ];
        },
      );

      final answers = await resolver.resolve('bkjw.njust.edu.cn');
      expect(answers.map((a) => a.address), <String>['10.0.0.1']);
      expect(systemCalls, 1);
      // 系统解析成功时不给 DoH 添乱（校园网内网 IP 更准）。
      expect(calls, isEmpty);
    });

    test('preferDoh 时 DoH 优先，DoH 失败再回退系统解析', () async {
      var systemCalls = 0;
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => http.Response('boom', 500)),
        config: const NetworkDnsConfig(preferDoh: true),
        systemLookup: (host, {required ipv6Enabled}) async {
          systemCalls++;
          return <DnsAnswer>[
            const DnsAnswer(address: '10.0.0.9', isIpv6: false, ttlSeconds: 0),
          ];
        },
      );

      final answers = await resolver.resolve('bkjw.njust.edu.cn');
      expect(answers.single.address, '10.0.0.9');
      expect(systemCalls, 1, reason: 'DoH 全部端点失败后应回退系统解析');
    });

    test('DoH 优先时用 DoH 结果，并取真实 TTL', () async {
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => _dohResponse(_aliyunBody)),
        config: const NetworkDnsConfig(preferDoh: true, maxCacheSeconds: 600),
        systemLookup: (host, {required ipv6Enabled}) async => const <DnsAnswer>[],
      );

      final answers = await resolver.resolve('bkjw.njust.edu.cn');
      expect(answers.single.address, '202.119.80.178');
      expect(answers.single.ttlSeconds, 300);
    });

    test('缓存命中时不重复解析；TTL 过期后重新解析', () async {
      var now = DateTime(2026, 10, 1, 12);
      var systemCalls = 0;
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => http.Response('x', 500)),
        config: const NetworkDnsConfig(systemCacheSeconds: 60),
        systemLookup: (host, {required ipv6Enabled}) async {
          systemCalls++;
          return <DnsAnswer>[
            const DnsAnswer(address: '10.0.0.1', isIpv6: false, ttlSeconds: 0),
          ];
        },
        now: () => now,
      );

      await resolver.resolve('h.example');
      await resolver.resolve('h.example');
      expect(systemCalls, 1, reason: '缓存有效期内不应重复解析');

      now = now.add(const Duration(seconds: 61));
      await resolver.resolve('h.example');
      expect(systemCalls, 2, reason: 'TTL 过期后应重新解析');
    });

    test('连接失败即作废缓存：下一次请求重新解析（换 IP 自愈）', () async {
      var systemCalls = 0;
      var served = '1.1.1.1';
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => http.Response('x', 500)),
        config: const NetworkDnsConfig(systemCacheSeconds: 600),
        systemLookup: (host, {required ipv6Enabled}) async {
          systemCalls++;
          return <DnsAnswer>[
            DnsAnswer(address: served, isIpv6: false, ttlSeconds: 0),
          ];
        },
      );

      await resolver.resolve('h.example');
      expect(systemCalls, 1);

      resolver.reportFailure('h.example', '1.1.1.1');
      served = '2.2.2.2';
      final answers = await resolver.resolve('h.example');
      expect(systemCalls, 2, reason: '失败后必须重新解析，不能一直用缓存里的坏 IP');
      expect(answers.single.address, '2.2.2.2');
    });

    test('失败过的 IP 被熔断，候选里不再出现', () async {
      var now = DateTime(2026, 10, 1, 12);
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => http.Response('x', 500)),
        config: const NetworkDnsConfig(
          breakerCooldown: Duration(seconds: 45),
        ),
        systemLookup: (host, {required ipv6Enabled}) async => const <DnsAnswer>[
          DnsAnswer(address: '1.1.1.1', isIpv6: false, ttlSeconds: 0),
          DnsAnswer(address: '2.2.2.2', isIpv6: false, ttlSeconds: 0),
        ],
        now: () => now,
      );

      final answers = await resolver.resolve('h.example');
      resolver.reportFailure('h.example', '1.1.1.1');
      expect(resolver.candidateAddresses('h.example', answers), <String>['2.2.2.2']);

      now = now.add(const Duration(seconds: 46));
      expect(
        resolver.candidateAddresses('h.example', answers),
        contains('1.1.1.1'),
      );
    });

    test('成功过的 IP 下次优先（并记住耗时）', () async {
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => http.Response('x', 500)),
        config: const NetworkDnsConfig(),
        systemLookup: (host, {required ipv6Enabled}) async => const <DnsAnswer>[
          DnsAnswer(address: '1.1.1.1', isIpv6: false, ttlSeconds: 0),
          DnsAnswer(address: '2.2.2.2', isIpv6: false, ttlSeconds: 0),
        ],
      );

      final answers = await resolver.resolve('h.example');
      resolver.reportSuccess('h.example', '2.2.2.2', 120);
      expect(resolver.candidateAddresses('h.example', answers).first, '2.2.2.2');
    });

    test('关闭 IPv6 时只保留 IPv4', () async {
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => _dohResponse(_aliyunBody)),
        config: const NetworkDnsConfig(ipv6Enabled: false),
        systemLookup: (host, {required ipv6Enabled}) async => <DnsAnswer>[
          const DnsAnswer(address: '10.0.0.1', isIpv6: false, ttlSeconds: 0),
          const DnsAnswer(address: '::1', isIpv6: true, ttlSeconds: 0),
        ],
      );

      final answers = await resolver.resolve('h.example');
      expect(answers.map((a) => a.address), <String>['10.0.0.1']);
    });

    test('DoH 结果按 dohCacheSeconds 上限缓存（换 IP 的陈旧窗口可控）', () async {
      var now = DateTime(2026, 10, 1, 12);
      var dohCalls = 0;
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) {
          dohCalls++;
          return _dohResponse(_aliyunBody);
        }),
        // TTL 300，但上限压到 60：实际只缓存 60 秒。
        config: const NetworkDnsConfig(preferDoh: true, dohCacheSeconds: 60),
        systemLookup: (host, {required ipv6Enabled}) async => const <DnsAnswer>[],
        now: () => now,
      );

      await resolver.resolve('h.example');
      await resolver.resolve('h.example');
      expect(dohCalls, 2, reason: '一次解析含 A/AAAA 两次查询');

      now = now.add(const Duration(seconds: 61));
      await resolver.resolve('h.example');
      expect(dohCalls, 4, reason: '超过 60s 上限后应重新走 DoH');
    });

    test('dohCacheSeconds=0 时完全不缓存 DoH 结果', () async {
      var dohCalls = 0;
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) {
          dohCalls++;
          return _dohResponse(_aliyunBody);
        }),
        config: const NetworkDnsConfig(preferDoh: true, dohCacheSeconds: 0),
        systemLookup: (host, {required ipv6Enabled}) async => const <DnsAnswer>[],
      );

      await resolver.resolve('h.example');
      await resolver.resolve('h.example');
      expect(dohCalls, 4, reason: '不缓存时每次解析都应重新问 DoH');
    });

    test('所有来源都失败时返回空列表（由调用方转网络失败）', () async {
      final resolver = IoDnsResolver(
        client: _FakeHttpClient((uri) => http.Response('x', 500)),
        config: const NetworkDnsConfig(),
        systemLookup: (host, {required ipv6Enabled}) async =>
            throw SocketException('failed host lookup'),
      );

      expect(await resolver.resolve('h.example'), isEmpty);
    });

    test('DoH 端点按配置逐个降级', () async {
      final calls = <Uri>[];
      var first = true;
      final resolver = IoDnsResolver(
        client: _FakeHttpClient(
          (uri) {
            calls.add(uri);
            if (first) {
              first = false;
              return http.Response('x', 500);
            }
            return _dohResponse(_aliyunBody);
          },
          calls: null,
        ),
        config: const NetworkDnsConfig(preferDoh: true, ipv6Enabled: false),
        systemLookup: (host, {required ipv6Enabled}) async => const <DnsAnswer>[],
      );

      final answers = await resolver.resolve('bkjw.njust.edu.cn');
      expect(answers.single.address, '202.119.80.178');
      expect(calls.length, greaterThan(1));
      expect(calls.first.host, '223.5.5.5');
    });
  });
}
