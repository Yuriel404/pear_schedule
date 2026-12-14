import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/background/background_request_manager.dart';

void main() {
  test('后台请求管理器串行执行，同一时刻只有一个任务', () async {
    final manager = BackgroundRequestManager();
    var running = 0;
    var maxRunning = 0;
    final started = <int>[];

    Future<void> task(int id) async {
      running++;
      if (running > maxRunning) maxRunning = running;
      started.add(id);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      running--;
    }

    await Future.wait([
      manager.run(() => task(1)),
      manager.run(() => task(2)),
      manager.run(() => task(3)),
    ]);

    expect(maxRunning, 1);
    expect(started, [1, 2, 3]);
  });
}
