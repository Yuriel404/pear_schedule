import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/repositories/feature_guide_store.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/apps_page.dart';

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
  Future<AppDependencies> pump(
    WidgetTester tester, {
    bool markSeen = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.settingsRepository.acceptCurrentPolicy(
      dataCollection: false,
    );
    if (markSeen) {
      await dependencies.featureGuides.markSeen(
        FeatureGuideStore.appsLongPress,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScope(dependencies: dependencies, child: const AppsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    return dependencies;
  }

  testWidgets('应用中心首次打开显示长按引导，完成后不再出现', (tester) async {
    final dependencies = await pump(tester);

    expect(find.text('长按功能卡片'), findsOneWidget);
    expect(find.text('知道了'), findsOneWidget);

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('长按功能卡片'), findsNothing);
    expect(
      await dependencies.featureGuides.hasSeen(
        FeatureGuideStore.appsLongPress,
      ),
      isTrue,
    );
  });

  testWidgets('已看过引导时不遮挡页面', (tester) async {
    await pump(tester, markSeen: true);

    expect(find.text('长按功能卡片'), findsNothing);
    expect(find.text('成绩学分'), findsOneWidget);
  });

  testWidgets('重置后功能引导重新变为未看过', (tester) async {
    final dependencies = await pump(tester, markSeen: true);

    expect(
      await dependencies.featureGuides.hasSeen(
        FeatureGuideStore.appsLongPress,
      ),
      isTrue,
    );
    await dependencies.featureGuides.reset(
      FeatureGuideStore.appsLongPress,
    );
    expect(
      await dependencies.featureGuides.hasSeen(
        FeatureGuideStore.appsLongPress,
      ),
      isFalse,
    );
  });
}
