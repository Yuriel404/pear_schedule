import 'package:njust_schedule/data/agenda_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/agenda_page.dart';

/// 与 `test/widgets/apps_page_layout_test.dart` 同款的内存存档。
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
  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      // 日程仓库在移动端走 Drift：测试里给一个内存库，不碰真实文件。
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.agenda.ready;
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: AgendaPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('空日程页可以渲染，显示日期条与新建按钮', (tester) async {
    await pumpPage(tester);

    expect(find.text('日程'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    // 没有未安排待办时，顶部横条不出现。
    expect(find.text('未安排'), findsNothing);
    // 时间轴首末刻度存在。
    expect(find.text('08:00'), findsOneWidget);
  });

  testWidgets('浮动按钮给出日程与待办两个入口', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('新建日程'), findsOneWidget);
    expect(find.text('新建待办'), findsOneWidget);
  });

  testWidgets('新建待办打开编辑器，类型为待办', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建待办'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('截止日期'), findsOneWidget);
    expect(find.text('截止时刻'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });
}
