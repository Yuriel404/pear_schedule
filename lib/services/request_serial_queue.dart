import 'dart:async';

import 'network_request_manager.dart';

/// 校内会话请求的兼容入口。
///
/// 以前它自己是唯一的一条串行队列；现在真正干活的是 [RequestManager]：
/// - 同一实例固定一个车道，默认仍然严格串行；
/// - 排队超时、执行超时、按车道熔断由管理器统一处理；
/// - 同一个逻辑请求内部的续发（重定向 / 换票）仍直接执行，避免等自己。
///
/// 全局 [instance] 用管理器的 `schoolSession` 车道；临时实例各自开一条独立
/// 车道，行为与旧版「不同实例互不影响」一致。
class RequestSerialQueue {
  RequestSerialQueue({RequestManager? manager, String? lane})
    : _manager = manager ?? RequestManager(),
      _lane = lane ?? 'request-queue-${_nextId++}';

  /// App 全局共用的那一条。
  static final RequestSerialQueue instance = RequestSerialQueue(
    manager: RequestManager.instance,
    lane: 'schoolSession',
  );

  static int _nextId = 0;

  final RequestManager _manager;
  final String _lane;

  /// 已提交、还没轮到的任务数（不含正在跑的那个）。仅用于诊断。
  int get waiting => _manager.waitingFor(_lane);

  /// 把 [task] 排到队尾，返回它自己的结果。前一个任务失败不影响后面的。
  Future<T> run<T>(Future<T> Function() task) {
    return _manager.run<T>(
      lane: _lane,
      task: task,
      requestTimeout: const Duration(seconds: 45),
      queueTimeout: const Duration(seconds: 30),
    );
  }
}
