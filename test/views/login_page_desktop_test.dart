import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/login_page.dart';
import 'package:njust_schedule/widgets/desktop/desktop_panel.dart';
import 'package:drift/native.dart';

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
  Future<void> pumpLogin(
    WidgetTester tester, {
    required Size size,
    bool demo = false,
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
    if (demo) {
      await dependencies.login.loginAndSync(username: 'demo', password: 'demo');
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScope(dependencies: dependencies, child: const LoginPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('桌面宽窗下未登录表单保持 560 宽度并居中', (tester) async {
    await pumpLogin(tester, size: const Size(1280, 900));

    expect(find.text('登录'), findsWidgets);
    final card = tester.getRect(find.byType(LoginCard));
    expect(card.width, lessThanOrEqualTo(560));
    final screenWidth = tester.getSize(find.byType(MaterialApp)).width;
    expect((card.center.dx - screenWidth / 2).abs(), lessThan(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('840 宽屏与极窄窗口下登录页都不溢出', (tester) async {
    await pumpLogin(tester, size: const Size(840, 800));
    expect(find.byType(LoginCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('演示账号登录后，桌面显示两栏账号面板', (tester) async {
    await pumpLogin(tester, size: const Size(1280, 900), demo: true);

    expect(find.text('账号信息'), findsOneWidget);
    expect(find.text('校园数据与同步'), findsOneWidget);
    expect(find.byType(DesktopPanel), findsNWidgets(2));
    final left = tester.getRect(find.text('账号信息'));
    final right = tester.getRect(find.text('校园数据与同步'));
    expect(left.left, lessThan(right.left));
    expect(tester.takeException(), isNull);
  });
}
