import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/network_diagnostic.dart';

void main() {
  group('默认端口矩阵', () {
    test('覆盖学校服务主入口与常见 Web 端口，不只检测 443', () {
      expect(kNetworkDiagnosticPortTargets.length, greaterThanOrEqualTo(6));
      final hosts = kNetworkDiagnosticPortTargets.map((target) => target.host);
      expect(
        hosts,
        containsAll([
          'ids.njust.edu.cn',
          'bkjw.njust.edu.cn',
          'yjs.njust.edu.cn',
          'ehall2.njust.edu.cn',
          'webvpn.njust.edu.cn',
          'course-cdn.njust.store',
        ]),
      );
      for (final target in kNetworkDiagnosticPortTargets) {
        expect(target.ports, contains(443));
        expect(target.ports.length, greaterThanOrEqualTo(3));
        expect(target.ports.toSet().length, target.ports.length);
        for (final port in target.ports) {
          expect(port, inInclusiveRange(1, 65535));
        }
      }
      final allPorts = {
        for (final target in kNetworkDiagnosticPortTargets) ...target.ports,
      };
      expect(allPorts, containsAll([80, 443, 8080, 8443]));
    });
  });

  test('端口探测受限并发且结果顺序与目标/端口顺序一致', () async {
    final targets = [
      for (var i = 0; i < 3; i++)
        NetworkPortTarget(
          name: '目标 $i',
          host: 'host$i.test',
          ports: const [443, 80, 8080],
        ),
    ];
    var active = 0;
    var maxActive = 0;
    final started = <String>[];
    final results = await runNetworkPortDiagnostic(
      targets,
      (target, port) async {
        active++;
        if (active > maxActive) maxActive = active;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        active--;
        return NetworkPortResult(
          target: target,
          port: port,
          status: NetworkPortStatus.open,
        );
      },
      concurrency: 2,
      onStart: (target, port) => started.add('${target.host}:$port'),
    );

    expect(maxActive, lessThanOrEqualTo(2));
    expect(started, hasLength(9));
    expect(
      results.map((result) => '${result.target.host}:${result.port}').toList(),
      [
        'host0.test:443',
        'host0.test:80',
        'host0.test:8080',
        'host1.test:443',
        'host1.test:80',
        'host1.test:8080',
        'host2.test:443',
        'host2.test:80',
        'host2.test:8080',
      ],
    );
  });

  test('原生环境下真实 TCP 探测：监听端口为开放，关闭的端口不为开放', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final service = NetworkDiagnosticService(
      portTimeout: const Duration(seconds: 1),
      portConcurrency: 2,
    );
    try {
      final open = await service.diagnosePorts([
        NetworkPortTarget(
          name: '本地监听',
          host: '127.0.0.1',
          ports: [server.port],
        ),
      ]);
      expect(open.single.status, NetworkPortStatus.open);
    } finally {
      await server.close();
    }

    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final closedPort = probe.port;
    await probe.close();
    final closed = await service.diagnosePorts([
      NetworkPortTarget(name: '本地关闭', host: '127.0.0.1', ports: [closedPort]),
    ]);
    expect(closed.single.status, isNot(NetworkPortStatus.open));
  });
}
