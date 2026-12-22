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
      expect(featureWebUrl('成绩学分'), isNull);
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

  group('教学评价入口', () {
    test('应用中心入口只对本科账号显示', () {
      final evaluation = featureEntries.firstWhere(
        (entry) => entry.id == 'evaluation',
      );
      expect(evaluation.kind, FeatureEntryKind.undergraduateOnly);
      expect(isFeatureVisible(evaluation, isGraduate: false), isTrue);
      expect(isFeatureVisible(evaluation, isGraduate: true), isFalse);
    });
  });

  group('研究生考试入口', () {
    test('考试安排对研究生可见（研究生门户已接入学期考试信息查询）', () {
      final exams = featureEntries.firstWhere((entry) => entry.id == 'exams');
      expect(exams.kind, FeatureEntryKind.always);
      expect(isFeatureVisible(exams, isGraduate: true), isTrue);
      expect(isFeatureVisible(exams, isGraduate: false), isTrue);
    });
  });

  group('研究生学期报告', () {
    test('学期报告对研究生可见（只由本地课表推算）', () {
      final report = featureEntries.firstWhere(
        (entry) => entry.id == 'semester-report',
      );
      expect(report.kind, FeatureEntryKind.always);
      expect(isFeatureVisible(report, isGraduate: true), isTrue);
      expect(isFeatureVisible(report, isGraduate: false), isTrue);
    });
  });

  group('稳定 id', () {
    test('每个入口都有非空且唯一的 id', () {
      final ids = featureEntries.map((entry) => entry.id).toList();
      expect(ids.every((id) => id.trim().isNotEmpty), isTrue);
      // 收藏按 id 存档：重复的 id 会让两个入口互相顶掉收藏。
      expect(ids.toSet().length, ids.length);
    });

    test('id 只用小写字母、数字与连字符', () {
      // 允许改文案，但 id 一旦发布就不能再动，所以格式要稳定、不能塞中文。
      final pattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
      for (final entry in featureEntries) {
        expect(pattern.hasMatch(entry.id), isTrue, reason: entry.id);
      }
    });

    test('按 id 能找回入口，未知 id 返回 null', () {
      expect(featureEntryById('scores')?.data.label, '成绩学分');
      expect(featureEntryById('jwc-notices')?.data.label, '教务通知');
      expect(featureEntryById('settings')?.data.label, '设置');
      expect(featureEntryById('no-longer-exists'), isNull);
    });

    test('侧栏可固定应用排除已有固定入口的重复项', () {
      expect(isSidebarPinnable(featureEntryById('scores')!), isTrue);
      expect(isSidebarPinnable(featureEntryById('pomodoro')!), isTrue);
      expect(isSidebarPinnable(featureEntryById('free-classrooms')!), isFalse);
      expect(isSidebarPinnable(featureEntryById('experiment')!), isFalse);
      expect(isSidebarPinnable(featureEntryById('settings')!), isFalse);
    });
  });
}
