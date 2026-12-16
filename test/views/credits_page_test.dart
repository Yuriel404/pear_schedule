import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/app_credits.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/about_page.dart';
import 'package:njust_schedule/views/credits_page.dart';

/// 与 `test/views/about_page_test.dart` 同款的内存存档。
class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

void main() {
  group('感谢名单小节顺序', () {
    test('保留六个分工不合并，只调整先后顺序', () {
      final ordered = orderCreditSectionsForDisplay(
        AppCreditsCatalog.builtIn.sections,
      );
      expect(ordered.map((section) => section.title).toList(), [
        '技术支持',
        '软件测试',
        '测试数据提供',
        '软件图标',
        '宣传推广',
        '开发赞助',
      ]);
      // 所有成员都保留，不能因为重排丢掉任何一组。
      expect(
        ordered.expand((section) => section.members).length,
        AppCreditsCatalog.builtIn.sections
            .expand((section) => section.members)
            .length,
      );
    });

    test('云端新增的未知小节保持原顺序排在最后', () {
      const sections = [
        CreditSection(title: '新的分工', members: [CreditMember('甲')]),
        CreditSection(title: '开发赞助', members: [CreditMember('乙')]),
        CreditSection(title: '技术支持', members: [CreditMember('丙')]),
      ];

      final ordered = orderCreditSectionsForDisplay(sections);

      expect(ordered.map((section) => section.title).toList(), [
        '技术支持',
        '开发赞助',
        '新的分工',
      ]);
    });
  });

  testWidgets('关于页的「感谢名单」入口打开独立页', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(storage: _MemoryStorage());
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: AboutPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('感谢名单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('感谢名单'));
    await tester.pumpAndSettle();

    expect(find.byType(CreditsPage), findsOneWidget);
    expect(find.widgetWithText(AppBar, '感谢名单'), findsOneWidget);
  });

  testWidgets('感谢名单页保留六个分组标题、顶部说明与致谢条数', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: CreditsPage()));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, '感谢名单'), findsOneWidget);
    expect(
      find.text('梨课程由一群同学共同完成，感谢每一位提供技术、测试、数据、设计与推广支持，以及赞助开发的朋友。'),
      findsOneWidget,
    );
    final total = AppCreditsCatalog.builtIn.sections.fold<int>(
      0,
      (sum, section) => sum + section.members.length,
    );
    expect(find.text('共 $total 条致谢 · 排名不分先后'), findsOneWidget);

    // 第一个分组保持「技术支持」，头像墙仍在（同名成员可在多个分工中重复出现）。
    expect(find.text('技术支持'), findsOneWidget);
    expect(find.text('404 Not Found'), findsWidgets);

    // 最后一个分组「开发赞助」排在页面末尾，需要滚到底部才出现。
    await tester.scrollUntilVisible(find.text('开发赞助'), 500);
    expect(find.text('开发赞助'), findsOneWidget);
  });
}
