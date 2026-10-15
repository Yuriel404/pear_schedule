import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/server_clock.dart';

void main() {
  /// 设备时间固定在 2026-10-15 12:00 UTC，便于把偏差钉死。
  DateTime local() => DateTime.utc(2026, 10, 15, 12);

  ServerClock clock() => ServerClock(localNow: local);

  group('HTTP 日期解析', () {
    test('IMF-fixdate（RFC 9110 规定格式）', () {
      expect(
        ServerClock.parseHttpDate('Thu, 15 Oct 2026 12:30:00 GMT'),
        DateTime.utc(2026, 10, 15, 12, 30),
      );
    });

    test('历史格式：连字符分隔 + 两位年份', () {
      expect(
        ServerClock.parseHttpDate('Sunday, 06-Nov-94 08:49:37 GMT'),
        DateTime.utc(1994, 11, 6, 8, 49, 37),
      );
    });

    test('大小写与首尾空白不影响', () {
      expect(
        ServerClock.parseHttpDate('  thu, 15 oct 2026 12:30:00 gmt  '),
        DateTime.utc(2026, 10, 15, 12, 30),
      );
    });

    test('解析不出的一律返回 null（调用方据此保留旧偏差）', () {
      expect(ServerClock.parseHttpDate(null), isNull);
      expect(ServerClock.parseHttpDate(''), isNull);
      expect(ServerClock.parseHttpDate('   '), isNull);
      // ISO-8601 不是 HTTP 日期：不认，免得把两种格式混为一谈。
      expect(ServerClock.parseHttpDate('2026-10-15T12:30:00Z'), isNull);
      expect(ServerClock.parseHttpDate('昨天'), isNull);
      expect(
        ServerClock.parseHttpDate('Thu, 15 Xxx 2026 12:30:00 GMT'),
        isNull,
      );
      // 明显越界的时刻。
      expect(
        ServerClock.parseHttpDate('Thu, 15 Oct 2026 25:30:00 GMT'),
        isNull,
      );
      expect(
        ServerClock.parseHttpDate('Thu, 15 Oct 2026 12:61:00 GMT'),
        isNull,
      );
    });
  });

  group('偏差计算', () {
    test('未校准过时等价于设备时间（偏差为 0）', () {
      final c = clock();
      expect(c.hasSynced, isFalse);
      expect(c.offset, Duration.zero);
      expect(c.now(), local());
      expect(c.isAbnormal, isFalse);
    });

    test('设备慢 30 分钟 → 偏差为正，now 前进到服务器的此刻', () {
      final c = clock();
      expect(
        c.observe(date: 'Thu, 15 Oct 2026 12:30:00 GMT'),
        isTrue,
      );
      expect(c.hasSynced, isTrue);
      expect(c.offset, const Duration(minutes: 30));
      expect(c.now(), DateTime.utc(2026, 10, 15, 12, 30));
      expect(c.syncedAt, local());
    });

    test('设备快 2 小时 → 偏差为负，now 退回服务器的此刻', () {
      final c = clock();
      c.observe(date: 'Thu, 15 Oct 2026 10:00:00 GMT');
      expect(c.offset, const Duration(hours: -2));
      expect(c.now(), DateTime.utc(2026, 10, 15, 10));
    });

    test('Age 计入：命中缓存时 Date 不是此刻', () {
      final c = clock();
      // 响应生成于 12:20，已在共享缓存里躺了 600 秒 → 服务器现在是 12:30。
      // 漏掉 Age 就会把正常的设备时间算成"慢 40 分钟"。
      c.observe(date: 'Thu, 15 Oct 2026 12:20:00 GMT', age: '600');
      expect(c.offset, const Duration(minutes: 30));
    });

    test('Age 缺失、写坏、为负时按 0 算（宁可少补）', () {
      for (final age in [null, '', 'abc', '-5', '0']) {
        final c = clock();
        c.observe(date: 'Thu, 15 Oct 2026 12:30:00 GMT', age: age);
        expect(c.offset, const Duration(minutes: 30), reason: 'Age=$age');
      }
    });

    test('解析失败保持上一次偏差，不退回设备时间', () {
      final c = clock();
      c.observe(date: 'Thu, 15 Oct 2026 12:30:00 GMT');
      expect(c.observe(date: '坏掉的头'), isFalse);
      expect(c.observe(date: null), isFalse);
      expect(c.offset, const Duration(minutes: 30));
      expect(c.syncedAt, local());
    });

    test('新的一次成功校准覆盖旧偏差', () {
      final c = clock();
      c.observe(date: 'Thu, 15 Oct 2026 12:30:00 GMT');
      c.observe(date: 'Thu, 15 Oct 2026 12:01:00 GMT');
      expect(c.offset, const Duration(minutes: 1));
    });
  });

  group('异常判定与文案', () {
    test('阈值是双向的 5 分钟，边界值不算异常', () {
      expect(
        ServerClock.isAbnormalOffset(const Duration(minutes: 5)),
        isFalse,
      );
      expect(
        ServerClock.isAbnormalOffset(const Duration(minutes: 5, seconds: 1)),
        isTrue,
      );
      expect(
        ServerClock.isAbnormalOffset(const Duration(minutes: -6)),
        isTrue,
      );
      expect(ServerClock.isAbnormalOffset(Duration.zero), isFalse);
    });

    test('偏差描述取绝对值 + 方向', () {
      // 偏差是「服务器 − 设备」：正 = 服务器在前 = 设备走慢了。
      expect(
        ServerClock.describeOffset(const Duration(minutes: 13)),
        '设备时间比服务器慢 13 分钟',
      );
      expect(
        ServerClock.describeOffset(const Duration(minutes: -13)),
        '设备时间比服务器快 13 分钟',
      );
      expect(
        ServerClock.describeOffset(
          const Duration(hours: -2, minutes: -5),
        ),
        '设备时间比服务器快 2 小时 5 分钟',
      );
      expect(
        ServerClock.describeOffset(const Duration(days: 2, hours: 3)),
        '设备时间比服务器慢 2 天 3 小时',
      );
      expect(
        ServerClock.describeOffset(const Duration(seconds: 40)),
        '设备时间与服务器相差不足 1 分钟',
      );
    });
  });
}
