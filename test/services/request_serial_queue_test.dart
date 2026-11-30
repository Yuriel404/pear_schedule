import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/services/request_serial_queue.dart';

/// 这条队列要保证的是：校内会话请求任何时刻只有一个在途。
/// 并发是前面两个 bug（空密码续期、Client is closed）的共同土壤。
void main() {
  group('请求串行队列', () {
    test('按提交顺序执行，任意时刻只有一个在途', () async {
      final queue = RequestSerialQueue();
      var active = 0;
      var maxActive = 0;
      final order = <int>[];

      Future<void> task(int index) async {
        active++;
        maxActive = math.max(maxActive, active);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        order.add(index);
        active--;
      }

      await Future.wait([
        for (var index = 0; index < 5; index++) queue.run(() => task(index)),
      ]);

      expect(maxActive, 1, reason: '同时最多只能有一个任务在跑');
      expect(order, [0, 1, 2, 3, 4], reason: '先提交先执行');
      expect(queue.waiting, 0, reason: '全部跑完后不应残留在排队计数里');
    });

    test('一个任务失败不会阻断后面的任务', () async {
      final queue = RequestSerialQueue();
      final failed = queue.run<int>(() async => throw StateError('boom'));
      final next = queue.run<int>(() async => 7);

      await expectLater(failed, throwsStateError);
      expect(await next, 7);
    });

    test('任务内部的续发请求直接执行，不会等自己（防死锁）', () async {
      final queue = RequestSerialQueue();
      final value = await queue.run<int>(
        () => queue.run<int>(() async => 42),
      );
      expect(value, 42);
    });

    test('不同实例互不影响，全局实例是共享的那一条', () async {
      final a = RequestSerialQueue();
      final b = RequestSerialQueue();
      final done = <String>[];

      await Future.wait([
        a.run<void>(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          done.add('a');
        }),
        b.run<void>(() async => done.add('b')),
      ]);

      // 两个独立队列可以同时在跑，顺序不保证；这里只确认都能完成。
      expect(done.toSet(), {'a', 'b'});
      expect(RequestSerialQueue.instance, same(RequestSerialQueue.instance));
    });
  });
}
