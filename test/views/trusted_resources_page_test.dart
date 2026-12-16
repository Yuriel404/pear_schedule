import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/about_page.dart';
import 'package:njust_schedule/views/trusted_resources_page.dart';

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
  testWidgets('关于页的「可信资源」入口打开可信资源页', (tester) async {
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

    await tester.tap(find.text('可信资源'));
    await tester.pumpAndSettle();

    expect(find.byType(TrustedResourcesPage), findsOneWidget);
    expect(find.widgetWithText(AppBar, '可信资源'), findsOneWidget);
    expect(find.text('*.njust.edu.cn'), findsOneWidget);
    expect(find.text('202.119.83.14:8080'), findsOneWidget);
  });

  testWidgets('可信资源页按维护方分组，列出梨课程域名与用途', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: TrustedResourcesPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('南京理工大学'), findsOneWidget);
    expect(find.text('*.njust.edu.cn'), findsOneWidget);
    expect(find.text('202.119.83.29'), findsOneWidget);

    // 梨课程分组在首屏之下，滚到底部再断言。
    await tester.scrollUntilVisible(find.text('njust.store'), 300);
    expect(find.text('course-cdn.njust.store'), findsOneWidget);
    expect(find.text('auth2.njust.store'), findsOneWidget);
  });
}
