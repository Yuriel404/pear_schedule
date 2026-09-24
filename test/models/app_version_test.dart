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

  group('版本规范化', () {
    test('去掉前导 v 与首尾空白', () {
      expect(normalizeAppVersion(' v1.1.5 '), '1.1.5');
      expect(normalizeAppVersion('1.1.5'), '1.1.5');
      expect(normalizeAppVersion('   '), '');
    });
  });
}
