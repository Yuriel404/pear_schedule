import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/app_version.dart';

void main() {
  group('版本比较', () {
    test('按数字段比较，不做字符串比较', () {
      expect(compareAppVersions('1.1.6', '1.1.5'), greaterThan(0));
      expect(compareAppVersions('1.10.0', '1.9.0'), greaterThan(0));
      expect(compareAppVersions('1.1.5', '1.1.6'), lessThan(0));
      expect(compareAppVersions('1.1.5', '1.1.5'), 0);
    });

    test('带构建号', () {
      expect(compareAppVersions('1.1.6-10107', '1.1.5-10106'), greaterThan(0));
      expect(compareAppVersions('1.1.6-10107', '1.1.6-10106'), greaterThan(0));
      expect(compareAppVersions('1.1.6-10106', '1.1.6-10107'), lessThan(0));
    });

    test('忽略前导 v，且长度不同按 0 补齐', () {
      expect(compareAppVersions('v1.2', '1.2.0'), 0);
      expect(compareAppVersions('1.2', '1.2.1'), lessThan(0));
      expect(compareAppVersions('2', '1.9.9'), greaterThan(0));
    });

    test('格式怪也不抛异常', () {
      expect(() => compareAppVersions('', ''), returnsNormally);
      expect(() => compareAppVersions('abc', '1.0'), returnsNormally);
      expect(compareAppVersions('abc', 'abc'), 0);
    });
  });

  group('dev 测试包版本名（<正式版本名>-dev.<日期>.<短哈希>）', () {
    const dev = '1.1.7-dev.20260930.abc1234';

    test('dev 包比同号正式包「新」：同版本正式包发布时不催更', () {
      expect(compareAppVersions(dev, 'v1.1.7'), greaterThan(0));
    });

    test('下一个正式版仍会被判定为更新：dev 包正常收到升级提示', () {
      expect(compareAppVersions('v1.1.8', dev), greaterThan(0));
      expect(compareAppVersions('v1.2.0', dev), greaterThan(0));
    });

    test('更旧的正式包不会倒灌催更', () {
      expect(compareAppVersions('v1.1.6', dev), lessThan(0));
    });

    test('带 v 前缀与空白可正常规范化', () {
      expect(normalizeAppVersion(' v1.1.7-dev.20260930 '), '1.1.7-dev.20260930');
    });
  });

  group('版本规范化', () {
    test('去掉前导 v 与首尾空白', () {
      expect(normalizeAppVersion(' v1.1.5 '), '1.1.5');
      expect(normalizeAppVersion('1.1.5'), '1.1.5');
      expect(normalizeAppVersion('   '), '');
    });
  });
}
