import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/network_request_manager.dart';

void main() {
  RequestManager build({
    Map<String, RequestLaneConfig>? lanes,
    DateTime Function()? now,
  }) => RequestManager(lanes: lanes, now: now);

  test('同一车道串行，不同车道互不阻塞', () async {
    final manager = build(
      lanes: const {
        'a': RequestLaneConfig(maxConcurrent: 1),
        'b': RequestLaneConfig(maxConcurrent: 1),
      },
    );
    addTearDown(manager.dispose);

    var activeA = 0;
    var maxA = 0;
    final starts = <String>[];
    Future<void> taskA(int i) async {
      activeA++;
      if (activeA > maxA) maxA = activeA;
      starts.add('a$i');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      activeA--;
    }

    final slowB = Completer<void>();
    final bStarted = Completer<void>();
    final b = manager.run<void>(
      lane: 'b',
      task: () async {
        bStarted.complete();
        await slowB.future;
      },
    );
    final a = Future.wait([
      manager.run<void>(lane: 'a', task: () => taskA(1)),
      manager.run<void>(lane: 'a', task: () => taskA(2)),
    ]);
    await bStarted.future;
    await a;
    expect(maxA, 1);
    expect(starts, ['a1', 'a2']);
    slowB.complete();
    await b;
  });

  test('排队超时后释放，不会无限等前面的慢请求', () async {
    final manager = build(
      lanes: const {'a': RequestLaneConfig(maxConcurrent: 1)},
    );
    addTearDown(manager.dispose);

    final first = Completer<void>();
    final firstRunning = Completer<void>();
    final slow = manager.run<void>(
      lane: 'a',
      task: () async {
        firstRunning.complete();
        await first.future;
      },
    );
    await firstRunning.future;

    final expired = manager.run<void>(
      lane: 'a',
      queueTimeout: const Duration(milliseconds: 10),
      task: () async {},
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
    first.complete();
    await slow;

    await expectLater(expired, throwsA(isA<TimeoutException>()));
    expect(manager.waitingFor('a'), 0);
  });

  test('执行超时会释放车道，后续请求仍能跑', () async {
    final manager = build(
      lanes: const {
        'a': RequestLaneConfig(
          maxConcurrent: 1,
          requestTimeout: Duration(milliseconds: 15),
        ),
      },
    );
    addTearDown(manager.dispose);

    final hung = manager.run<void>(
      lane: 'a',
      task: () => Completer<void>().future,
    );
    await expectLater(hung, throwsA(isA<TimeoutException>()));
    expect(await manager.run<int>(lane: 'a', task: () async => 7), 7);
  });

  test('连续失败后按车道熔断，冷却后恢复', () async {
    var now = DateTime(2026, 1, 1, 12);
    final manager = build(
      lanes: const {
        'a': RequestLaneConfig(
          maxConcurrent: 1,
          failureThreshold: 2,
          circuitOpenFor: Duration(seconds: 10),
        ),
      },
      now: () => now,
    );
    addTearDown(manager.dispose);

    for (var i = 0; i < 2; i++) {
      await expectLater(
        manager.run<void>(lane: 'a', task: () async => throw StateError('x')),
        throwsStateError,
      );
    }
    await expectLater(
      manager.run<void>(lane: 'a', task: () async {}),
      throwsA(isA<RequestCircuitOpenException>()),
    );
    now = now.add(const Duration(seconds: 11));
    await manager.run<void>(lane: 'a', task: () async {});
  });

  test('前台请求排在后台前面', () async {
    final manager = build(
      lanes: const {'a': RequestLaneConfig(maxConcurrent: 1)},
    );
    addTearDown(manager.dispose);

    final first = Completer<void>();
    final firstRunning = Completer<void>();
    final order = <String>[];
    final running = manager.run<void>(
      lane: 'a',
      task: () async {
        firstRunning.complete();
        await first.future;
      },
    );
    await firstRunning.future;

    final background = manager.run<void>(
      lane: 'a',
      priority: RequestPriority.background,
      task: () async => order.add('background'),
    );
    final foreground = manager.run<void>(
      lane: 'a',
      priority: RequestPriority.foreground,
      task: () async => order.add('foreground'),
    );
    first.complete();
    await running;
    await Future.wait([background, foreground]);
    expect(order, ['foreground', 'background']);
  });

  test('凭证 gate 未打开前不进入车道', () async {
    final manager = build(
      lanes: const {'a': RequestLaneConfig(maxConcurrent: 1)},
    );
    addTearDown(manager.dispose);
    final gate = RequestGate('castgc');
    final blocked = Completer<void>();
    gate.block(blocked.future);

    var started = false;
    final request = manager.run<void>(
      lane: 'a',
      requires: {gate},
      task: () async => started = true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(started, isFalse);
    expect(manager.activeFor('a'), 0);
    gate.open();
    await request;
    expect(started, isTrue);
  });

  test('车道级 gate 会拦住整条车道，直到凭证就绪', () async {
    final gate = RequestGate('jw-cookie');
    final hold = Completer<void>();
    gate.block(hold.future);
    final manager = build(
      lanes: {
        'jw': RequestLaneConfig(maxConcurrent: 1, requires: {gate}),
      },
    );
    addTearDown(manager.dispose);

    var started = false;
    final request = manager.run<void>(
      lane: 'jw',
      task: () async => started = true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(started, isFalse);
    gate.open();
    await request;
    expect(started, isTrue);
  });

  test('同一车道按 host 隔离熔断：一个站点挂了不拖累另一个', () async {
    final manager = build(
      lanes: const {
        'a': RequestLaneConfig(
          maxConcurrent: 1,
          failureThreshold: 2,
          circuitOpenFor: Duration(seconds: 30),
        ),
      },
    );
    addTearDown(manager.dispose);

    for (var i = 0; i < 2; i++) {
      await expectLater(
        manager.run<void>(
          lane: 'a',
          circuitKey: 'bad.example',
          task: () async => throw StateError('bad'),
        ),
        throwsStateError,
      );
    }
    await expectLater(
      manager.run<void>(
        lane: 'a',
        circuitKey: 'bad.example',
        task: () async {},
      ),
      throwsA(isA<RequestCircuitOpenException>()),
    );
    await manager.run<void>(
      lane: 'a',
      circuitKey: 'good.example',
      task: () async {},
    );
  });

  test('cancelAll 清空排队、作废在途结果并释放 gate 等待', () async {
    final manager = build(
      lanes: const {'a': RequestLaneConfig(maxConcurrent: 1)},
    );
    addTearDown(manager.dispose);

    final slow = Completer<void>();
    final slowStarted = Completer<void>();
    final inflight = manager.run<void>(
      lane: 'a',
      task: () async {
        slowStarted.complete();
        await slow.future;
      },
    );
    await slowStarted.future;

    final queued = manager.run<void>(lane: 'a', task: () async {});
    final gate = RequestGate('login');
    gate.block(Completer<void>().future);
    final gated = manager.run<void>(
      lane: 'a',
      requires: {gate},
      task: () async {},
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(manager.waitingFor('a'), 1);

    final inflightError = expectLater(
      inflight,
      throwsA(isA<RequestCancelledException>()),
    );
    final queuedError = expectLater(
      queued,
      throwsA(isA<RequestCancelledException>()),
    );
    final gatedError = expectLater(
      gated,
      throwsA(isA<RequestCancelledException>()),
    );
    manager.cancelAll(reason: '退出登录');
    slow.complete();

    await inflightError;
    await queuedError;
    await gatedError;
    expect(manager.waitingFor('a'), 0);

    // 取消不是服务故障：同车道的新请求可以正常跑。
    expect(await manager.run<int>(lane: 'a', task: () async => 42), 42);
  });

  test('同一车道内续发不会等自己', () async {
    final manager = build(
      lanes: const {'a': RequestLaneConfig(maxConcurrent: 1)},
    );
    addTearDown(manager.dispose);
    final value = await manager.run<int>(
      lane: 'a',
      task: () => manager.run<int>(lane: 'a', task: () async => 42),
    );
    expect(value, 42);
  });
}
