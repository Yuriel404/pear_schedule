import 'dart:async';

/// 远端内容的进程内缓存：多久读一次、并发请求怎么合并。
///
/// 「云端 JSON + 内置兜底」的三个仓储（感谢名单、常用链接、功能开关）此前
/// 各自维护一份同样的「TTL + 进行中请求合并」逻辑。三份的缓存窗口取值、
/// `force` 语义与并发行为必须一致，改一处很容易漏另外两处，因此收敛到这里。
///
/// 只负责缓存，不负责失败兜底：拉取失败时 [load] 照常抛出，由各仓储按自己的
/// 语义回落到内置值（远端内容契约见 ARCHITECTURE.md 第 1 节）。
class RemoteContentCache<T> {
  RemoteContentCache({
    required this.ttl,
    required Future<T> Function() fetch,
  }) : _fetch = fetch;

  /// 缓存窗口：距上次成功拉取不到该时长就直接复用结果。
  final Duration ttl;

  final Future<T> Function() _fetch;

  T? _value;
  DateTime? _loadedAt;
  Future<T>? _inFlight;

  /// 上一次成功拉取的结果；没拉过（或还在拉第一次）时为 null。
  ///
  /// 界面启动时用它可以同步渲染，避免「先显示内置值、再跳成云端值」的闪烁。
  T? get cached => _value;

  /// 读取内容。[force] 供主动刷新使用：忽略缓存重新拉取（并发请求仍共享同一发）。
  Future<T> load({bool force = false}) async {
    final value = _value;
    final loadedAt = _loadedAt;
    if (!force &&
        value != null &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) < ttl) {
      return value;
    }
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final request = _fetch();
    _inFlight = request;
    try {
      final result = await request;
      _value = result;
      _loadedAt = DateTime.now();
      return result;
    } finally {
      _inFlight = null;
    }
  }
}
