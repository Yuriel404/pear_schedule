import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/account_center_feature.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/settings_page.dart';
import 'package:njust_schedule/widgets/desktop/desktop_panel.dart';
import 'package:drift/native.dart';

/// 与其它页面测试同款的内存存档。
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
  Future<AppDependencies> pumpSettings(
    WidgetTester tester, {
    required Size size,
  }) async {
    tester.view.physicalSize = size * 3;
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
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(dependencies: dependencies, child: const SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    // 启动后的延迟任务（桌面组件同步等）在页面重建后仍会触发，走完它，
    // 否则测试框架会报 Timer still pending。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    return dependencies;
  }

  testWidgets('1200 以上显示固定设置目录，可用分组都在', (tester) async {
    await pumpSettings(tester, size: const Size(1280, 900));

    expect(find.text('设置目录'), findsOneWidget);
    expect(find.text('Ctrl+F 搜索设置'), findsOneWidget);
    for (final label in [
      '通用',
      if (kAccountCenterEnabled) '账号',
      '网络',
      '课表显示',
      '外观与存储',
      '提醒',
      '隐私',
    ]) {
      expect(
        find.descendant(
          of: find.byType(DesktopPanel),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: label,
      );
    }
    if (!kAccountCenterEnabled) {
      expect(
        find.descendant(
          of: find.byType(DesktopPanel),
          matching: find.text('账号'),
        ),
        findsNothing,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击目录末项能滚动到隐私分组', (tester) async {
    await pumpSettings(tester, size: const Size(1280, 900));

    final privacyEntry = find.descendant(
      of: find.byType(DesktopPanel),
      matching: find.text('隐私'),
    );
    await tester.tap(privacyEntry);
    await tester.pumpAndSettle();

    // 目录固定在左侧，正文已滚到底部的隐私入口可见可点。
    expect(find.text('设置目录'), findsOneWidget);
    expect(find.text('数据收集与隐私政策').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('1199 以下不显示桌面目录，正文仍有完整设置项', (tester) async {
    await pumpSettings(tester, size: const Size(1000, 900));

    expect(find.text('设置目录'), findsNothing);
    expect(find.text('通用设置'), findsOneWidget);
    expect(find.text('隐私'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('课表显示里可以开关“极简课表抬头”', (tester) async {
    final dependencies = await pumpSettings(
      tester,
      size: const Size(1000, 900),
    );

    final title = find.text('极简课表抬头');
    expect(title, findsOneWidget);
    final switchFinder = find.descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.label == '极简课表抬头',
      ),
      matching: find.byType(Switch),
    );
    expect(switchFinder, findsOneWidget);
    await tester.ensureVisible(switchFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchFinder).value, isFalse);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(dependencies.settingsRepository.scheduleMinimalHeaderEnabled, isTrue);
    expect(tester.widget<Switch>(switchFinder).value, isTrue);
    expect(tester.takeException(), isNull);

    // 设置变更会触发桌面组件/周次提醒的防抖刷新，走完定时器再结束。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('课表显示里可以关闭“显示姓名学号”', (tester) async {
    final dependencies = await pumpSettings(
      tester,
      size: const Size(1000, 900),
    );

    final title = find.text('显示姓名学号');
    expect(title, findsOneWidget);
    final switchFinder = find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '显示姓名学号',
      ),
      matching: find.byType(Switch),
    );
    expect(switchFinder, findsOneWidget);
    await tester.ensureVisible(switchFinder);
    await tester.pumpAndSettle();

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(dependencies.settingsRepository.showStudentNameInSchedule, isFalse);
    expect(tester.widget<Switch>(switchFinder).value, isFalse);
    expect(tester.takeException(), isNull);

    // 设置变更会触发桌面组件/周次提醒的防抖刷新，走完定时器再结束。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
