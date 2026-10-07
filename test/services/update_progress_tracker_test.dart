import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/update_progress.dart';
import 'package:njust_schedule/services/update_progress_tracker.dart';

void main() {
  group('UpdateProgressTracker', () {
    test('首次回调只透传字节数，速度未知', () {
      final updates = <UpdateProgress>[];
      final tracker = UpdateProgressTracker(
        onProgress: updates.add,
        clock: () => Duration.zero,
      );
      tracker.update(0, 1000);
      expect(updates, hasLength(1));
      expect(updates.last.received, 0);
      expect(updates.last.bytesPerSecond, isNull);
      expect(updates.last.fraction, 0.0);
    });

    test('跨越采样窗口后算出速度', () {
      var elapsed = Duration.zero;
      final updates = <UpdateProgress>[];
      final tracker = UpdateProgressTracker(
        onProgress: updates.add,
        window: const Duration(milliseconds: 500),
        clock: () => elapsed,
      );
      tracker.update(0, 1000);

      elapsed = const Duration(milliseconds: 500);
      tracker.update(500, 1000);
      // 500 字节 / 0.5 秒 = 1000 B/s。
      expect(updates.last.bytesPerSecond, closeTo(1000, 0.001));
    });

    test('速度做指数平滑，避免分段并发时数字乱跳', () {
      var elapsed = Duration.zero;
      final updates = <UpdateProgress>[];
      final tracker = UpdateProgressTracker(
        onProgress: updates.add,
        window: const Duration(milliseconds: 500),
        smoothing: 0.5,
        clock: () => elapsed,
      );
      tracker.update(0, 10000); // t=0

      elapsed = const Duration(milliseconds: 500);
      tracker.update(500, 10000); // 1000 B/s；首个样本不平滑
      expect(updates.last.bytesPerSecond, closeTo(1000, 0.001));

      elapsed = const Duration(milliseconds: 1000);
      tracker.update(2000, 10000); // 1500 B / 0.5s = 3000 B/s
      // previous + (instant - previous) * 0.5 = 1000 + (3000-1000)*0.5 = 2000
      expect(updates.last.bytesPerSecond, closeTo(2000, 0.001));
    });

    test('下载完成时立即结算一次速度（不等窗口）', () {
      var elapsed = Duration.zero;
      final updates = <UpdateProgress>[];
      final tracker = UpdateProgressTracker(
        onProgress: updates.add,
        window: const Duration(seconds: 10),
        clock: () => elapsed,
      );
      tracker.update(0, 100);
      elapsed = const Duration(milliseconds: 100);
      tracker.update(100, 100); // 已下满，立即结算：100 B / 0.1s = 1000 B/s
      expect(updates.last.bytesPerSecond, closeTo(1000, 0.001));
      expect(updates.last.fraction, 1.0);
    });

    test('总量未知时照常上报，比例为空', () {
      final updates = <UpdateProgress>[];
      final tracker = UpdateProgressTracker(
        onProgress: updates.add,
        clock: () => Duration.zero,
      );
      tracker.update(123, null);
      expect(updates.last.received, 123);
      expect(updates.last.total, isNull);
      expect(updates.last.fraction, isNull);
    });

    test('reset 后不再沿用上一次的速度', () {
      var elapsed = Duration.zero;
      final updates = <UpdateProgress>[];
      final tracker = UpdateProgressTracker(
        onProgress: updates.add,
        window: const Duration(milliseconds: 500),
        clock: () => elapsed,
      );
      tracker.update(0, 1000);
      elapsed = const Duration(milliseconds: 500);
      tracker.update(500, 1000);
      expect(updates.last.bytesPerSecond, isNotNull);

      tracker.reset();
      elapsed = const Duration(milliseconds: 1000);
      tracker.update(0, 1000);
      expect(updates.last.bytesPerSecond, isNull);
    });
  });
}
