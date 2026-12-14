import 'dart:async';

import '../services/request_serial_queue.dart';

/// 后台任务的统一请求管理器。
///
/// 后台 isolate 里的考试、成绩、宿舍电费都会经过这里：一次只跑一个任务，
/// 任务之间留出间隔，避免同一时刻打开多个校内会话、触发风控或让一个慢
/// 请求把另一个拖死。
///
/// 队列本身复用 [RequestSerialQueue.instance]：真正发校内请求的
/// [NjustSession] 也用同一条队列，所以嵌套调用不会再加一把锁（队列用 Zone
/// 识别同一逻辑请求）。它只能约束**当前 isolate**；WorkManager 的独立
/// isolate 与前台进程之间由系统调度隔离。
class BackgroundRequestManager {
  BackgroundRequestManager({
    this.spacing = Duration.zero,
    RequestSerialQueue? queue,
  }) : _queue = queue ?? RequestSerialQueue.instance;

  /// 相邻两个后台任务之间的最小间隔。
  final Duration spacing;

  final RequestSerialQueue _queue;
  bool _ranAny = false;

  Future<T> run<T>(Future<T> Function() task) {
    return _queue.run(() async {
      if (_ranAny && spacing > Duration.zero) {
        await Future<void>.delayed(spacing);
      }
      _ranAny = true;
      return task();
    });
  }
}
