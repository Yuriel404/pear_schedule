import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/credential_models.dart';
import 'package:njust_schedule/services/network_diagnostic.dart';
import 'package:njust_schedule/viewmodels/network_diagnostic_view_model.dart';

const _target = NetworkDiagnosticTarget(name: '测试服务', host: 'example.test');
const _portTarget = NetworkPortTarget(
  name: '测试服务',
  host: 'example.test',
  ports: [443, 80],
);

class _FakeDiagnosticService extends NetworkDiagnosticService {
  int allCalls = 0;
  int portCalls = 0;
  Completer<void>? gate;

  @override
  Future<List<NetworkDiagnosticResult>> diagnoseAll(
    List<NetworkDiagnosticTarget> targets, {
    void Function(NetworkDiagnosticTarget target)? onStart,
    void Function(NetworkDiagnosticResult result)? onResult,
  }) async {
    allCalls++;
    onStart?.call(targets.first);
    if (gate != null) await gate!.future;
    final result = NetworkDiagnosticResult(
      target: targets.first,
      status: NetworkDiagnosticStatus.reachable,
      totalMs: 12,
    );
    onResult?.call(result);
    return [result];
  }

  @override
  Future<List<NetworkPortResult>> diagnosePorts(
    List<NetworkPortTarget> targets, {
    void Function(NetworkPortTarget target, int port)? onStart,
    void Function(NetworkPortResult result)? onResult,
  }) async {
    portCalls++;
    final results = <NetworkPortResult>[];
    for (final target in targets) {
      for (final port in target.ports) {
        onStart?.call(target, port);
        final result = NetworkPortResult(
          target: target,
          port: port,
          status: port == 443
              ? NetworkPortStatus.open
              : NetworkPortStatus.closed,
        );
        results.add(result);
        onResult?.call(result);
      }
    }
    return results;
  }
}

void main() {
  test('完整检测依次产出服务、端口与凭据结果，并记录完成时间', () async {
    final service = _FakeDiagnosticService();
    var credentialCalls = 0;
    final vm = NetworkDiagnosticViewModel(
      service: service,
      targets: const [_target],
      portTargets: const [_portTarget],
      credentialProbe: () async {
        credentialCalls++;
        return const [
          CredentialDiagnosticCheck(
            id: 'st',
            title: 'ST',
            status: CredentialDiagnosticStatus.passed,
            summary: '校验通过',
          ),
        ];
      },
    );

    await vm.run();

    expect(service.allCalls, 1);
    expect(service.portCalls, 1);
    expect(credentialCalls, 1);
    expect(vm.results, hasLength(1));
    expect(vm.portResults, hasLength(2));
    expect(vm.portResults.first.status, NetworkPortStatus.open);
    expect(
      vm.credentialChecks.single.status,
      CredentialDiagnosticStatus.passed,
    );
    expect(vm.finishedAt, isNotNull);
    expect(vm.isBusy, isFalse);
    expect(vm.activeHost, isEmpty);
  });

  test('只重新测试凭据时不重复探测服务与端口', () async {
    final service = _FakeDiagnosticService();
    var credentialCalls = 0;
    final vm = NetworkDiagnosticViewModel(
      service: service,
      targets: const [_target],
      portTargets: const [_portTarget],
      credentialProbe: () async {
        credentialCalls++;
        return const [
          CredentialDiagnosticCheck(
            id: 'castgc',
            title: 'CASTGC',
            status: CredentialDiagnosticStatus.passed,
            summary: '本机存在可用的 CASTGC',
          ),
        ];
      },
    );

    await vm.run();
    await vm.runCredentialTests();

    expect(service.allCalls, 1);
    expect(service.portCalls, 1);
    expect(credentialCalls, 2);
    expect(vm.credentialChecks.single.title, 'CASTGC');
  });

  test('检测进行中重复触发不会并发开第二轮', () async {
    final service = _FakeDiagnosticService()..gate = Completer<void>();
    final vm = NetworkDiagnosticViewModel(
      service: service,
      targets: const [_target],
      portTargets: const [_portTarget],
    );

    final first = vm.run();
    final second = vm.run();
    await Future<void>.delayed(Duration.zero);
    expect(vm.isBusy, isTrue);
    expect(service.allCalls, 1);
    service.gate!.complete();
    await Future.wait([first, second]);

    expect(service.allCalls, 1);
    expect(vm.isBusy, isFalse);
  });
}
