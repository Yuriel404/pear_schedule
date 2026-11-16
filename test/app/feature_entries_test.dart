import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/feature_entries.dart';

void main() {
  group('Web 端官方入口', () {
    test('失物招领与师生服务平台各自带有官方页面地址', () {
      expect(featureWebUrl('失物招领'), lostFoundPortalUrl);
      expect(featureWebUrl('师生服务平台'), zxzxPortalUrl);
    });

    test('两个入口不再标记为 nativeOnly，Web 端会照常显示', () {
      final lostFound = featureEntries.firstWhere(
        (entry) => entry.data.label == '失物招领',
      );
      final zxzx = featureEntries.firstWhere(
        (entry) => entry.data.label == '师生服务平台',
      );
      expect(lostFound.kind, FeatureEntryKind.always);
      expect(zxzx.kind, FeatureEntryKind.always);
      // 测试跑在 VM 上 kIsWeb 恒为 false，用 kind 断言「Web 端不会被隐藏」。
      expect(isFeatureVisible(lostFound, isGraduate: false), isTrue);
      expect(isFeatureVisible(zxzx, isGraduate: false), isTrue);
    });

    test('没有官方替代页的功能返回 null', () {
      expect(featureWebUrl('成绩查询'), isNull);
      expect(featureWebUrl('不存在的入口'), isNull);
    });

    test('失物招领走门户服务路由，而不是缺参数的微应用内部页', () {
      expect(Uri.parse(lostFoundPortalUrl).host, 'ehall2.njust.edu.cn');
      expect(lostFoundPortalUrl, contains('ServiceShow'));
      expect(lostFoundPortalUrl, contains('wid=854314152415199232'));
      expect(lostFoundPortalUrl, isNot(contains('mobile/lostFound')));
    });

    test('师生服务平台用旧门户微应用首页', () {
      expect(Uri.parse(zxzxPortalUrl).host, 'ehall.njust.edu.cn');
      expect(zxzxPortalUrl, endsWith('/sys/zxzxapp/index.do'));
    });
  });
}
