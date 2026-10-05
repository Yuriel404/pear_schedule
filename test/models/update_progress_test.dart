import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/update_progress.dart';

void main() {
  group('UpdateProgress', () {
    test('总量已知：比例与百分比正确', () {
      const progress = UpdateProgress(received: 25, total: 100);
      expect(progress.fraction, 0.25);
      expect(progress.percentLabel, '已下载 25%');
      expect(progress.sizeLabel, '25 B / 100 B');
    });

    test('总量未知：比例为 null，退化成「已下载 x B」', () {
      const progress = UpdateProgress(received: 2048);
      expect(progress.fraction, isNull);
      expect(progress.percentLabel, isNull);
      expect(progress.sizeLabel, '已下载 2.0 KB');
    });

    test('速度为 0 或未知时不显示速度', () {
      expect(const UpdateProgress(received: 1, total: 2).speedLabel, isNull);
      expect(
        const UpdateProgress(received: 1, total: 2, bytesPerSecond: 0).speedLabel,
        isNull,
      );
    });

    test('速度与剩余时间由字节/秒推算', () {
      const progress = UpdateProgress(
        received: 1024 * 1024,
        total: 4 * 1024 * 1024,
        bytesPerSecond: 1024 * 1024,
      );
      expect(progress.speedLabel, '1.0 MB/s');
      expect(progress.remaining, const Duration(seconds: 3));
    });

    test('已下满时剩余时间为 0', () {
      const progress = UpdateProgress(
        received: 100,
        total: 100,
        bytesPerSecond: 50,
      );
      expect(progress.remaining, Duration.zero);
    });

    test('比例被夹在 0..1 之间（防止超出 total 的脏数据）', () {
      const progress = UpdateProgress(received: 150, total: 100);
      expect(progress.fraction, 1.0);
    });
  });

  group('formatBytes', () {
    test('按量级选单位并保留 1 位小数', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1023), '1023 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1024 * 1024), '1.0 MB');
      expect(formatBytes(1536 * 1024), '1.5 MB');
      expect(formatBytes(1024 * 1024 * 1024), '1.0 GB');
    });
  });
}
