import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/about_page.dart';
import 'package:njust_schedule/views/credits_page.dart';
import 'package:njust_schedule/views/sponsor_page.dart';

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
  testWidgets('关于页的「支持开发」入口打开独立页，不与感谢名单混在一起', (tester) async {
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

    await tester.ensureVisible(find.text('支持开发'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支持开发'));
    await tester.pumpAndSettle();

    expect(find.byType(SponsorPage), findsOneWidget);
    expect(find.widgetWithText(AppBar, '支持开发'), findsOneWidget);
    expect(find.byType(CreditsPage), findsNothing);
  });

  testWidgets('支持开发页单独展示说明与赞助码', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SponsorPage()));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, '支持开发'), findsOneWidget);
    expect(find.text('觉得好用的话，可以扫码请作者喝杯咖啡。'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}
