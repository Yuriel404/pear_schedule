import 'dart:async';

import 'diagnostic_sink.dart';

/// 请求优先级；数字越小越先执行。
enum RequestPriority { foreground, normal, background }

/// 一条请求车道的并发、排队与熔断参数。
class RequestLaneConfig {
  const RequestLaneConfig({
    required this.maxConcurrent,
    this.maxQueue = 64,
    this.queueTimeout = const Duration(seconds: 30),
    this.requestTimeout = const Duration(seconds: 45),
    this.failureThreshold = 4,
    this.circuitOpenFor = const Duration(seconds: 30),
    this.requires = const {},
  });

  /// 同一时刻最多几个请求在跑；有状态会话固定 1。
  final int maxConcurrent;

  /// 排队上限，满了直接失败，避免内存与等待时间无限增长。
  final int maxQueue;

  /// 排队最长时间；超时的请求还没轮到就直接失败。
  final Duration queueTimeout;

  /// 单次执行的硬时限；超时后释放车道，不让一个坏请求堵死后面。
  final Duration requestTimeout;

  /// 连续失败多少次后熔断。
  final int failureThreshold;

  /// 熔断打开多久；期间同车道请求快速失败。
  final Duration circuitOpenFor;

  /// 这条车道所有请求共同依赖的凭证闸门（例如教务 Cookie / WebVPN 门票）。
  ///
  /// 登录 / 换票本身不能放在带 gate 的车道里，否则会等自己。
  final Set<RequestGate> requires;
}

/// 一个异步凭证闸门。
///
/// 登录 / 换票这类请求先 `block(ready)`，拿到 cookie 后 `open()`；依赖它的
/// 业务请求在 `requires` 里带上这个 gate，管理器会在拿到车道前等待它。
///
/// 关键点：等待 gate 发生在**占用车道之前**，所以慢登录不会把业务车道
/// 卡住；拿不到凭证时直接失败，而不是无限排队。
class RequestGate {
  RequestGate(this.id);

  final String id;
  Future<void>? _barrier;
  Completer<void>? _opened;

  bool get isOpen => _barrier == null;

  /// 阻塞后续请求，直到 [ready] 完成，或者调用方显式 [open]。
  void block(Future<void> ready) {
    _barrier = ready;
    _opened = Completer<void>();
  }

  /// 凭证已就绪。即使 [ready] 还没完成，也立即放行等待者。
  void open() {
    _barrier = null;
    final opened = _opened;
    _opened = null;
    if (opened != null && !opened.isCompleted) opened.complete();
  }

  Future<void> wait() async {
    final barrier = _barrier;
    if (barrier == null) return;
    final opened = _opened;
    if (opened == null) {
      await barrier;
    } else {
      await Future.any([barrier, opened.future]);
    }
  }
}

/// 熔断打开时的快速失败异常。
class RequestCircuitOpenException implements Exception {
  RequestCircuitOpenException(this.lane, this.retryAfter);

  final String lane;
  final Duration retryAfter;

  @override
  String toString() => '请求车道「$lane」暂时熔断，请 ${retryAfter.inSeconds} 秒后重试';
}

/// 退出登录 / 切换账号时取消尚未完成的请求。
class RequestCancelledException implements Exception {
  const RequestCancelledException(this.reason, {this.lane});

  final String reason;
  final String? lane;

  @override
  String toString() => lane == null ? reason : '请求车道「$lane」已取消：$reason';
}

class _PendingRequest<T> {
  _PendingRequest({
    required this.priority,
    required this.enqueuedAt,
    required this.completer,
    required this.task,
    required this.requestTimeout,
    required this.queueTimeout,
    required this.label,
    required this.circuitKey,
    required this.epoch,
  });

  final RequestPriority priority;
  final DateTime enqueuedAt;
  final Completer<T> completer;
  final Future<T> Function() task;
  final Duration requestTimeout;
  final Duration queueTimeout;
  final String label;
  final String circuitKey;
  final int epoch;
}

class _LaneState {
  _LaneState(this.config);

  final RequestLaneConfig config;
  final List<_PendingRequest<dynamic>> queue = [];
  int active = 0;
  final Map<String, _CircuitState> circuits = {};
}

class _CircuitState {
  int consecutiveFailures = 0;
  DateTime? openUntil;
}

/// 统一网络请求管理器。
///
/// 设计目标不是「一条大队列」，而是：
/// - 按服务分车道：有状态会话严格串行，互相独立；
/// - 每条车道独立熔断，一个服务挂掉不拖累其他服务；
/// - 排队有截止时间、执行有硬超时，单个故障不会无限堵死；
/// - 请求可以声明凭证 gate，在拿 cookie / 门票前不发出；
/// - 前台优先，后台请求只在车道空闲时跑。
///
/// 它只负责**调度与生命周期**，不解析 HTTP、不保存 Cookie。Cookie 的正确性
/// 仍由各服务的会话层负责。
class RequestManager {
  RequestManager({
    Map<String, RequestLaneConfig>? lanes,
    DiagnosticSink? diagnostics,
    DateTime Function()? now,
  }) : _diagnostics = diagnostics,
       _now = now ?? DateTime.now,
       _lanes = {
         for (final entry in (lanes ?? standardLanes).entries)
           entry.key: _LaneState(entry.value),
       };

  static final RequestManager instance = RequestManager();

  static const Map<String, RequestLaneConfig> standardLanes = {
    // 未拿到 CASTGC 的登录 / 换票阶段：必须全局串行。
    'schoolAuth': RequestLaneConfig(
      maxConcurrent: 1,
      maxQueue: 128,
      queueTimeout: Duration(seconds: 30),
      requestTimeout: Duration(seconds: 45),
    ),
    // CASTGC 就绪后的业务阶段：换 ST、访问各业务系统可以并发。
    'schoolBusiness': RequestLaneConfig(
      maxConcurrent: 4,
      maxQueue: 128,
      queueTimeout: Duration(seconds: 30),
      requestTimeout: Duration(seconds: 45),
    ),
    // 兼容旧入口（后台任务等）；有状态时仍可作独立串行车道。
    'schoolSession': RequestLaneConfig(
      maxConcurrent: 1,
      maxQueue: 128,
      queueTimeout: Duration(seconds: 30),
      requestTimeout: Duration(seconds: 45),
    ),
    // 江阴电费：只需要短时 token，独立于教务 Cookie，可少量并行。
    'yff': RequestLaneConfig(
      maxConcurrent: 2,
      maxQueue: 16,
      queueTimeout: Duration(seconds: 10),
      requestTimeout: Duration(seconds: 20),
    ),
    // 独立业务系统：各自有独立 Cookie，可与教务互相并行。
    'schoolService': RequestLaneConfig(
      maxConcurrent: 2,
      maxQueue: 64,
      queueTimeout: Duration(seconds: 20),
      requestTimeout: Duration(seconds: 30),
    ),
    // 图片 / 公告 / 更新等公开内容。
    'content': RequestLaneConfig(
      maxConcurrent: 4,
      maxQueue: 128,
      queueTimeout: Duration(seconds: 20),
      requestTimeout: Duration(seconds: 30),
    ),
    // WebDAV、网盘、下载；单独限流，避免占满普通请求。
    'transfer': RequestLaneConfig(
      maxConcurrent: 1,
      maxQueue: 16,
      queueTimeout: Duration(minutes: 2),
      requestTimeout: Duration(minutes: 10),
    ),
    // Web 端登录 / 换票阶段：代理侧 CASTGC 尚未确认可用。
    'webAuth': RequestLaneConfig(
      maxConcurrent: 1,
      maxQueue: 64,
      queueTimeout: Duration(seconds: 20),
      requestTimeout: Duration(seconds: 40),
    ),
    // Web 端业务阶段：代理侧 CookieJar 有互斥锁，换 ST / 业务信封可并发。
    'webBusiness': RequestLaneConfig(
      maxConcurrent: 4,
      maxQueue: 64,
      queueTimeout: Duration(seconds: 20),
      requestTimeout: Duration(seconds: 40),
    ),
    // Web 端代理配置 / 会话初始化：必须先于业务信封完成。
    'webControl': RequestLaneConfig(
      maxConcurrent: 1,
      maxQueue: 16,
      queueTimeout: Duration(seconds: 15),
      requestTimeout: Duration(seconds: 20),
    ),
    // 安装包分段下载：一个逻辑下载内部允许 3~4 段并行。
    'appUpdate': RequestLaneConfig(
      maxConcurrent: 4,
      maxQueue: 8,
      queueTimeout: Duration(minutes: 1),
      requestTimeout: Duration(minutes: 15),
    ),
    // 网络诊断按设计独立跑。
    'diagnostic': RequestLaneConfig(
      maxConcurrent: 1,
      maxQueue: 4,
      queueTimeout: Duration(seconds: 10),
      requestTimeout: Duration(seconds: 20),
    ),
  };

  final DiagnosticSink? _diagnostics;
  final DateTime Function() _now;
  final Map<String, _LaneState> _lanes;

  static final Object _reentryKey = Object();
  static final Object _reentryEpochKey = Object();

  /// 每次退出登录 / 切换账号递增；旧请求完成也不会把结果交给调用方。
  int _epoch = 0;
  Completer<void> _cancelSignal = Completer<void>();

  int waitingFor(String lane) => _lane(lane).queue.length;

  int activeFor(String lane) => _lane(lane).active;

  _LaneState _lane(String lane) => _lanes.putIfAbsent(
    lane,
    () => _LaneState(const RequestLaneConfig(maxConcurrent: 1)),
  );

  /// 执行一个受管请求。
  ///
  /// [requires] 中的 gate 会在进入队列前等待；登录等「建立凭证」的请求不要
  /// 传 gate，它负责 `gate.open()`。
  Future<T> run<T>({
    required String lane,
    required Future<T> Function() task,
    RequestPriority priority = RequestPriority.normal,
    Set<RequestGate> requires = const {},
    Duration? requestTimeout,
    Duration? queueTimeout,
    String label = '',
    String? circuitKey,
  }) {
    final state = _lane(lane);
    final key = circuitKey ?? lane;
    final epoch = _epoch;
    // 同一个逻辑请求内部续发（重定向 / 换票）直接执行，避免等自己；
    // 但退出登录后旧任务里的续发必须作废，不能再发下一跳。
    if (Zone.current[_reentryKey] == lane) {
      final zoneEpoch = Zone.current[_reentryEpochKey];
      if (zoneEpoch is int && zoneEpoch != _epoch) {
        return Future<T>.error(RequestCancelledException('已退出登录', lane: lane));
      }
      return task();
    }

    final laneGates = state.config.requires;
    final allGates = laneGates.isEmpty ? requires : {...laneGates, ...requires};
    if (allGates.isEmpty) {
      return _enqueue<T>(
        state,
        lane: lane,
        task: task,
        priority: priority,
        requestTimeout: requestTimeout ?? state.config.requestTimeout,
        queueTimeout: queueTimeout ?? state.config.queueTimeout,
        label: label,
        circuitKey: key,
        epoch: epoch,
      );
    }
    return _awaitGatesThenEnqueue<T>(
      state,
      lane: lane,
      task: task,
      priority: priority,
      requires: allGates,
      requestTimeout: requestTimeout ?? state.config.requestTimeout,
      queueTimeout: queueTimeout ?? state.config.queueTimeout,
      label: label,
      circuitKey: key,
      epoch: epoch,
      cancellation: _cancelSignal.future,
    );
  }

  Future<T> _awaitGatesThenEnqueue<T>(
    _LaneState state, {
    required String lane,
    required Future<T> Function() task,
    required RequestPriority priority,
    required Set<RequestGate> requires,
    required Duration requestTimeout,
    required Duration queueTimeout,
    required String label,
    required String circuitKey,
    required int epoch,
    required Future<void> cancellation,
  }) async {
    try {
      await Future.any<void>([
        Future.wait(requires.map((gate) => gate.wait())),
        cancellation,
      ]).timeout(requestTimeout);
      if (epoch != _epoch) {
        throw RequestCancelledException('已取消登录 / 刷新', lane: lane);
      }
    } catch (error, stack) {
      if (error is RequestCancelledException) {
        Error.throwWithStackTrace(error, stack);
      }
      _diagnostics?.add(
        step: '请求凭证未就绪',
        detail: 'lane=$lane label=$label $error',
        isError: true,
      );
      Error.throwWithStackTrace(error, stack);
    }
    return _enqueue<T>(
      state,
      lane: lane,
      task: task,
      priority: priority,
      requestTimeout: requestTimeout,
      queueTimeout: queueTimeout,
      label: label,
      circuitKey: circuitKey,
      epoch: epoch,
    );
  }

  Future<T> _enqueue<T>(
    _LaneState state, {
    required String lane,
    required Future<T> Function() task,
    required RequestPriority priority,
    required Duration requestTimeout,
    required Duration queueTimeout,
    required String label,
    required String circuitKey,
    required int epoch,
  }) {
    if (epoch != _epoch) {
      return Future<T>.error(
        RequestCancelledException('已取消登录 / 刷新', lane: lane),
      );
    }
    final now = _now();
    final circuit = state.circuits[circuitKey];
    final openUntil = circuit?.openUntil;
    if (openUntil != null) {
      if (now.isBefore(openUntil)) {
        return Future<T>.error(
          RequestCircuitOpenException(lane, openUntil.difference(now)),
        );
      }
      circuit!.openUntil = null;
      circuit.consecutiveFailures = 0;
    }
    if (state.queue.length >= state.config.maxQueue) {
      return Future<T>.error(
        StateError('请求车道「$lane」排队已满（${state.config.maxQueue}）'),
      );
    }

    final pending = _PendingRequest<T>(
      priority: priority,
      enqueuedAt: now,
      completer: Completer<T>(),
      task: task,
      requestTimeout: requestTimeout,
      queueTimeout: queueTimeout,
      label: label,
      circuitKey: circuitKey,
      epoch: epoch,
    );
    state.queue.add(pending);
    _drain(state, lane);
    return pending.completer.future;
  }

  void _drain(_LaneState state, String lane) {
    while (state.queue.isNotEmpty &&
        state.active < state.config.maxConcurrent) {
      final pending = _takeNext(state);
      if (pending == null) return;
      if (pending.epoch != _epoch) {
        pending.completer.completeError(
          RequestCancelledException('已取消登录 / 刷新', lane: lane),
        );
        continue;
      }

      final expired =
          _now().difference(pending.enqueuedAt) > pending.queueTimeout;
      if (expired) {
        pending.completer.completeError(
          TimeoutException(
            '请求排队超时：lane=$lane label=${pending.label}',
            pending.queueTimeout,
          ),
        );
        continue;
      }

      final openUntil = state.circuits[pending.circuitKey]?.openUntil;
      if (openUntil != null && _now().isBefore(openUntil)) {
        pending.completer.completeError(
          RequestCircuitOpenException(lane, openUntil.difference(_now())),
        );
        continue;
      }

      state.active++;
      unawaited(_execute(state, lane, pending));
    }
  }

  _PendingRequest<dynamic>? _takeNext(_LaneState state) {
    if (state.queue.isEmpty) return null;
    var bestIndex = 0;
    for (var index = 1; index < state.queue.length; index++) {
      final candidate = state.queue[index];
      final best = state.queue[bestIndex];
      final byPriority = candidate.priority.index.compareTo(
        best.priority.index,
      );
      if (byPriority < 0) {
        bestIndex = index;
      }
    }
    return state.queue.removeAt(bestIndex);
  }

  Future<void> _execute(
    _LaneState state,
    String lane,
    _PendingRequest<dynamic> pending,
  ) async {
    await runZoned<Future<void>>(() async {
      try {
        final value = await pending.task().timeout(pending.requestTimeout);
        if (pending.epoch != _epoch) {
          pending.completer.completeError(
            RequestCancelledException('已取消登录 / 刷新', lane: lane),
          );
          return;
        }
        state.circuits[pending.circuitKey]?.consecutiveFailures = 0;
        pending.completer.complete(value);
      } catch (error, stack) {
        if (pending.epoch != _epoch || error is RequestCancelledException) {
          pending.completer.completeError(
            RequestCancelledException('已取消登录 / 刷新', lane: lane),
          );
          return;
        }
        final circuit = state.circuits.putIfAbsent(
          pending.circuitKey,
          _CircuitState.new,
        );
        circuit.consecutiveFailures++;
        if (circuit.consecutiveFailures >= state.config.failureThreshold) {
          _openCircuit(state, lane, pending.circuitKey, circuit);
        }
        pending.completer.completeError(error, stack);
      }
    }, zoneValues: {_reentryKey: lane, _reentryEpochKey: pending.epoch});
    state.active--;
    _drain(state, lane);
  }

  void _openCircuit(
    _LaneState state,
    String lane,
    String circuitKey,
    _CircuitState circuit,
  ) {
    final openFor = state.config.circuitOpenFor;
    circuit.openUntil = _now().add(openFor);
    _diagnostics?.add(
      step: '请求车道熔断',
      detail:
          'lane=$lane key=$circuitKey 连续失败 ${circuit.consecutiveFailures} 次，'
          '暂停 ${openFor.inSeconds}s',
      isError: true,
    );
    for (var index = state.queue.length - 1; index >= 0; index--) {
      final pending = state.queue[index];
      if (pending.circuitKey != circuitKey) continue;
      state.queue.removeAt(index);
      pending.completer.completeError(
        RequestCircuitOpenException(lane, openFor),
      );
    }
  }

  /// 退出登录 / 切换账号：立刻取消所有排队和 gate 等待，并让在途结果作废。
  ///
  /// 不能真正中止已经发出的 DNS/HTTP，但调用方会得到
  /// [RequestCancelledException]，不会把旧账号结果写回界面；各会话层随后会
  /// `close()` 自己的 Client，底层连接也会被放弃。
  void cancelAll({String reason = '已取消登录 / 刷新'}) {
    _epoch++;
    final signal = _cancelSignal;
    _cancelSignal = Completer<void>();
    if (!signal.isCompleted) signal.complete();
    for (final state in _lanes.values) {
      for (final pending in state.queue) {
        pending.completer.completeError(
          RequestCancelledException(reason, lane: pending.label),
        );
      }
      state.queue.clear();
      // 取消不是服务故障，不要把下一次登录也熔断掉。
      state.circuits.clear();
    }
    _diagnostics?.add(step: '请求队列已取消', detail: reason);
  }

  /// 仅用于测试或进程退出：清空所有等待中的请求。
  void dispose() {
    for (final state in _lanes.values) {
      for (final pending in state.queue) {
        pending.completer.completeError(StateError('请求管理器已关闭'));
      }
      state.queue.clear();
    }
  }
}
