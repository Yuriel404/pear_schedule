import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/widgets/desktop/sidebar_app_picker.dart';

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
  Future<AppDependencies> pumpPicker(
    WidgetTester tester, {
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.settingsRepository.acceptCurrentPolicy(
      dataCollection: false,
    );
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => showSidebarAppPicker(context),
                  child: const Text('打开选择器'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开选择器'));
    await tester.pumpAndSettle();
    return dependencies;
  }

  Future<void> closeAndFlush(WidgetTester tester) async {
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    // 设置变更会排一个桌面小组件同步定时器；走完再结束测试。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('从弹窗勾选应用会写入侧栏列表，取消勾选会移除', (tester) async {
    final dependencies = await pumpPicker(tester);
    final settings = dependencies.settingsRepository;

    expect(find.text('侧边栏应用'), findsOneWidget);
    expect(find.textContaining('我的应用'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('sidebar-app-agenda')));
    await tester.pumpAndSettle();
    expect(settings.desktopSidebarAppIds, ['agenda']);

    await tester.tap(
      find.byKey(const ValueKey<String>('sidebar-app-custom-courses')),
    );
    await tester.pumpAndSettle();
    expect(settings.desktopSidebarAppIds, ['agenda', 'custom-courses']);

    await tester.tap(find.byKey(const ValueKey<String>('sidebar-app-agenda')));
    await tester.pumpAndSettle();
    expect(settings.desktopSidebarAppIds, ['custom-courses']);

    await closeAndFlush(tester);
  });

  testWidgets('搜索可以过滤列表，不存在的关键词给空结果文案', (tester) async {
    await pumpPicker(tester);

    await tester.enterText(find.byType(TextField), '图书馆');
    await tester.pumpAndSettle();
    expect(find.text('i图书馆'), findsOneWidget);
    expect(find.text('自定义课程'), findsNothing);

    await tester.enterText(find.byType(TextField), '没有这个应用');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的应用'), findsOneWidget);

    await closeAndFlush(tester);
  });

  testWidgets('200% 字号下弹窗仍可完整操作', (tester) async {
    await pumpPicker(tester, textScale: 2.0);
    expect(tester.takeException(), isNull);
    expect(find.text('侧边栏应用'), findsOneWidget);
    await closeAndFlush(tester);
    expect(tester.takeException(), isNull);
  });
}
