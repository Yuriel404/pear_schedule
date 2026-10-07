import '../models/update_progress.dart';

/// 把底层 `onProgress(received, total)` 的裸字节回调，转换成带 **速度** 的
/// [UpdateProgress]，供界面统一展示。
///
/// 速度用「采样窗口内的字节增量 ÷ 时间增量」估计，再做一次指数平滑，避免数字
/// 乱跳。时间取自单调时钟（默认内部用 [Stopwatch]，不受系统改时间影响），
/// `window` 内只重算一次速度；[clock] 可注入用于测试。
///
/// 直接 `tracker.update` 就能作为 `onProgress` 回调使用（签名一致）。
class UpdateProgressTracker {
  UpdateProgressTracker({
    required this.onProgress,
    this.window = const Duration(milliseconds: 800),
    this.smoothing = 0.4,
    Duration Function()? clock,
  }) : _clock = clock ?? _stopwatchClock();

  /// 每收到一段字节就回调一次（含速度估算）。
  final void Function(UpdateProgress progress) onProgress;

  /// 速度采样窗口：窗口内只重算一次，避免分段并发时回调过密导致数字抖动。
  final Duration window;

  /// 指数平滑系数（0..1）：越大越跟手、越小越平稳。
  final double smoothing;

  final Duration Function() _clock;

  bool _hasBaseline = false;
  int _lastSampleBytes = 0;
  Duration _lastSampleAt = Duration.zero;
  double? _smoothedSpeed;

  /// 生成一个基于 [Stopwatch] 的单调时钟。
  static Duration Function() _stopwatchClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  /// 收到一段新的字节数。`total` 为 null 表示总量未知。
  void update(int received, int? total) {
    final now = _clock();
    // 第一次（或 reset 后第一次）只记基线：没有时间差就算不出速度，
    // 也避免把「清零重来」误算成一个 0 B/s 的样本。
    if (!_hasBaseline) {
      _hasBaseline = true;
      _lastSampleBytes = received;
      _lastSampleAt = now;
    } else {
      final elapsed = now - _lastSampleAt;
      final reachedTotal = total != null && received >= total;
      // 到点（或已下完）才重算速度；其余只透传当前字节数。
      if (elapsed >= window || reachedTotal) {
        final deltaBytes = received - _lastSampleBytes;
        final deltaSeconds = elapsed.inMicroseconds / 1e6;
        if (deltaSeconds > 0 && deltaBytes >= 0) {
          final instant = deltaBytes / deltaSeconds;
          final previous = _smoothedSpeed;
          _smoothedSpeed = previous == null
              ? instant
              : previous + (instant - previous) * smoothing;
        }
        _lastSampleBytes = received;
        _lastSampleAt = now;
      }
    }
    onProgress(
      UpdateProgress(
        received: received,
        total: total,
        bytesPerSecond: _smoothedSpeed,
      ),
    );
  }

  /// 复位，避免同一次会话里复用到上一次的速度。
  void reset() {
    _hasBaseline = false;
    _lastSampleBytes = 0;
    _lastSampleAt = Duration.zero;
    _smoothedSpeed = null;
  }
}
