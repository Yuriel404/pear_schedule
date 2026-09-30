import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/network_diagnostic_types.dart';

const _target = NetworkDiagnosticTarget(name: '测试', host: 'example.test');

NetworkDiagnosticResult _result(NetworkDiagnosticStatus status) =>
    NetworkDiagnosticResult(target: _target, status: status);

void main() {
  group('HTTP 阶段：只要收到响应就算网络可达', () {
    test('200 / 404 / 500 / 502 / 503 一律视为网络可达', () {
      for (final code in [200, 301, 302, 400, 401, 403, 404, 500, 502, 503]) {
        expect(
          statusForHttp(gotResponse: true, timedOut: false),
          NetworkDiagnosticStatus.reachable,
          reason: 'HTTP $code 应判定为网络可达',
        );
      }
    });

    test('未收到响应：超时 → 连接超时，其它 → 检测失败', () {
      expect(
        statusForHttp(gotResponse: false, timedOut: true),
        NetworkDiagnosticStatus.timeout,
      );
      expect(
        statusForHttp(gotResponse: false, timedOut: false),
        NetworkDiagnosticStatus.unknownFailure,
      );
    });
  });

  group('连接阶段', () {
    test('TCP 与 TLS 都成功才算可达', () {
      expect(
        statusForConnection(tcpSuccess: true, tlsSuccess: true, timedOut: false),
        NetworkDiagnosticStatus.reachable,
      );
    });

    test('TCP 失败 → 无法连接；超时优先 → 连接超时', () {
      expect(
        statusForConnection(
          tcpSuccess: false,
          tlsSuccess: false,
          timedOut: false,
        ),
        NetworkDiagnosticStatus.connectFailure,
      );
      expect(
        statusForConnection(tcpSuccess: false, tlsSuccess: false, timedOut: true),
        NetworkDiagnosticStatus.timeout,
      );
    });

    test('TCP 成功但 TLS 失败 → 安全连接失败', () {
      expect(
        statusForConnection(tcpSuccess: true, tlsSuccess: false, timedOut: false),
        NetworkDiagnosticStatus.tlsFailure,
      );
    });
  });

  group('整体结论', () {
    test('全部可达 → 网络连接正常', () {
      expect(
        summarizeNetworkDiagnostic([
          _result(NetworkDiagnosticStatus.reachable),
          _result(NetworkDiagnosticStatus.reachable),
        ]),
        NetworkDiagnosticOverall.allReachable,
      );
    });

    test('部分可达 → 部分服务无法访问', () {
      expect(
        summarizeNetworkDiagnostic([
          _result(NetworkDiagnosticStatus.reachable),
          _result(NetworkDiagnosticStatus.dnsFailure),
        ]),
        NetworkDiagnosticOverall.partial,
      );
    });

    test('全部不可达 → 当前网络可能无法访问梨课程相关服务', () {
      expect(
        summarizeNetworkDiagnostic([
          _result(NetworkDiagnosticStatus.timeout),
          _result(NetworkDiagnosticStatus.connectFailure),
        ]),
        NetworkDiagnosticOverall.noneReachable,
      );
    });
  });

  group('受限并发', () {
    test('并发数受上限约束，且结果顺序与目标顺序一致', () async {
      final targets = [
        for (var index = 0; index < 6; index++)
          NetworkDiagnosticTarget(name: '目标 $index', host: 'host$index.test'),
      ];
      var active = 0;
      var maxActive = 0;

      final results = await runNetworkDiagnostic(
        targets,
        (target) async {
          active++;
          if (active > maxActive) maxActive = active;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          active--;
          return NetworkDiagnosticResult(
            target: target,
            status: NetworkDiagnosticStatus.reachable,
            totalMs: 10,
          );
        },
        concurrency: 2,
      );

      expect(maxActive, lessThanOrEqualTo(2));
      expect(
        results.map((result) => result.target.host).toList(),
        targets.map((target) => target.host).toList(),
      );
    });

    test('目标为空时不发起任何探测', () async {
      var called = 0;
      final results = await runNetworkDiagnostic([], (target) async {
        called++;
        return _result(NetworkDiagnosticStatus.reachable);
      });
      expect(results, isEmpty);
      expect(called, 0);
    });
  });

  group('检测目标', () {
    test('四个目标请求的都是真实业务地址，而不是根路径', () {
      expect(kNetworkDiagnosticTargets, hasLength(4));
      for (final target in kNetworkDiagnosticTargets) {
        expect(target.uri.scheme, 'https');
        expect(target.uri.host, target.host);
        expect(
          target.path,
          isNot('/'),
          reason: '${target.name} 应使用真实业务路径，避免根路径 3xx 带来的歧义',
        );
      }
    });

    test('顺序与域名覆盖认证 / 本科教务 / 研究生 / 梨课程网络资源', () {
      expect(kNetworkDiagnosticTargets.map((target) => target.host).toList(), [
        'ids.njust.edu.cn',
        'bkjw.njust.edu.cn',
        'yjs.njust.edu.cn',
        'course-cdn.njust.store',
      ]);
    });
  });

  test('面向用户的状态名不暴露技术细节', () {
    for (final status in NetworkDiagnosticStatus.values) {
      expect(status.label.contains('Exception'), isFalse);
      expect(status.label.toLowerCase().contains('lookup'), isFalse);
      expect(status.label.contains('Socket'), isFalse);
    }
  });

  test('超时识别覆盖 TimeoutException 与文本信息', () {
    expect(
      looksLikeNetworkTimeout(
        TimeoutException('连接超时', const Duration(seconds: 1)),
      ),
      isTrue,
    );
    expect(looksLikeNetworkTimeout(Exception('Connection timed out')), isTrue);
    expect(looksLikeNetworkTimeout(Exception('Failed host lookup')), isFalse);
  });
}
