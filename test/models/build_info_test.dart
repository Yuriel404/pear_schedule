import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/build_info.dart';

void main() {
  group('parseBuildTime', () {
    test('未注入（空串）返回 null', () {
      expect(parseBuildTime(''), isNull);
      expect(parseBuildTime('   '), isNull);
    });

    test('无法解析的内容返回 null', () {
      expect(parseBuildTime('not-a-date'), isNull);
    });

    test('UTC 注入值固定加 8 小时，跨小时/跨天正确进位', () {
      final result = parseBuildTime('2026-09-30T04:30:05.000Z')!;
      expect(result.isUtc, isTrue);
      expect(result.year, 2026);
      expect(result.month, 9);
      expect(result.day, 30);
      expect(result.hour, 12);
      expect(result.minute, 30);
      expect(result.second, 5);
    });

    test('UTC+8 换日进位正确（9 月 30 日 16:00 UTC → 10 月 1 日 00:00）', () {
      final result = parseBuildTime('2026-09-30T16:00:00.000Z')!;
      expect(result.month, 10);
      expect(result.day, 1);
      expect(result.hour, 0);
    });

    test('带时区偏移的输入同样归一到 UTC+8', () {
      // 12:00+02:00 == 10:00Z == 18:00 UTC+8。
      final result = parseBuildTime('2026-09-30T12:00:00+02:00')!;
      expect(result.hour, 18);
      expect(result.minute, 0);
    });

    test('结果与设备本地时区无关（毫秒值等于 UTC 时刻 + 8 小时）', () {
      final parsed = DateTime.tryParse('2026-09-30T04:30:05.000Z')!;
      final result = parseBuildTime('2026-09-30T04:30:05.000Z')!;
      expect(
        result.millisecondsSinceEpoch,
        parsed.millisecondsSinceEpoch + 8 * 3600 * 1000,
      );
    });
  });
}
