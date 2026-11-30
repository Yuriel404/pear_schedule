import 'dart:async';

/// 进程级网络串行队列：任何时刻只允许一个任务在跑。
///
/// 学校的接口都挂在同一个账号上，并发请求除了容易触发风控，还会制造难复现的
/// 竞态——典型的是这一条判定会话失效并把会话 `close()`，另一条还在用的请求
/// 接着撞上 `StateError: Client is closed`。把经 `NjustSession` 的请求统一排进
/// 这一条队列，并发窗口从根上消失。
///
/// **进程级**而不是实例级：研讨室、课程大纲会各自新建 `NjustSession`，实例级
/// 队列挡不住跨实例并发。
///
/// 只放「校内会话请求」。图片缓存、APK 下载、远程内容（校历 / 分类表）、
/// 网络诊断测速不经这里，它们与学校风控无关，串行只会变慢。
class RequestSerialQueue {
  RequestSerialQueue();

  /// App 全局共用的那一条。
  static final RequestSerialQueue instance = RequestSerialQueue();

  Future<void> _tail = Future<void>.value();

  /// 已提交、还没轮到的任务数（不含正在跑的那个）。仅用于诊断。
  int get waiting => _waiting;
  int _waiting = 0;

  /// 把 [task] 排到队尾，返回它自己的结果。前一个任务失败不影响后面的。
  ///
  /// 任务内部不要再 `await run(...)`：跟随跳转这类「同一条逻辑请求的续发」
  /// 例外，队列用 Zone 标记识别它们并直接执行——否则会等自己完成而死锁。
  Future<T> run<T>(Future<T> Function() task) {
    if (Zone.current[_zoneKey] == true) return task();
    _waiting++;
    final result = Completer<T>();
    final previous = _tail;
    _tail = previous.then((_) {
      _waiting--;
      return runZoned(
        () async {
          // 任务自己的异常必须在这里吃掉：队列不能因为一个请求失败就断掉。
          try {
            result.complete(await task());
          } catch (error, stack) {
            result.completeError(error, stack);
          }
        },
        zoneValues: {_zoneKey: true},
      );
    });
    return result.future;
  }

  static final Object _zoneKey = Object();
}
