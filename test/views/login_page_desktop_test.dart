import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/models/saved_account.dart';
import 'package:njust_schedule/services/account_vault.dart';
import 'package:njust_schedule/services/account_vault_store.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/login_page.dart';
import 'package:njust_schedule/widgets/account_login_status.dart';
import 'package:njust_schedule/widgets/desktop/desktop_panel.dart';
import 'package:drift/native.dart';

/// 登录请求停在这里不返回，用来观察登录进行中的界面状态。
class _BlockingLoginService extends NjustJwcService {
  final Completer<bool> gate = Completer<bool>();

  @override
  Future<bool> login({
    required String username,
    required String password,
    String captcha = '',
    required bool isGraduateAccount,
    bool continueSingleSession = false,
    bool forceFreshAuth = false,
  }) => gate.future;
}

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
    List<SavedAccount> savedAccounts = const <SavedAccount>[],
    Map<String, Object?> extraStorage = const <String, Object?>{},
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final storage = _MemoryStorage();
    storage.values.addAll(extraStorage);
    if (savedAccounts.isNotEmpty) {
      var vault = const AccountVaultState();
      for (final account in savedAccounts) {
        vault = vault.upsert(account);
      }
      storage.values[AccountVaultStore.storageKey] = vault.encode();
    }
    final dependencies = AppDependencies(
      storage: storage,
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.account.restore();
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

  testWidgets('登录进行中：已保存账号列表上方显示进度与目标账号', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    const studentId = '923106840101';
    final storage = _MemoryStorage()
      ..values['saved_username'] = studentId
      ..values['saved_password'] = obfuscateCredential('pw');
    var vault = const AccountVaultState();
    vault = vault.upsert(
      SavedAccount(
        studentId: studentId,
        passwordToken: obfuscateCredential('pw'),
        isGraduateAccount: false,
        savedAt: DateTime(2026, 1, 1),
        name: '张三',
      ),
    );
    vault = vault.upsert(
      SavedAccount(
        studentId: '923106840102',
        passwordToken: obfuscateCredential('pw2'),
        isGraduateAccount: false,
        savedAt: DateTime(2026, 1, 2),
        name: '李四',
      ),
    );
    storage.values[AccountVaultStore.storageKey] = vault.encode();

    final api = _BlockingLoginService();
    final dependencies = AppDependencies(
      storage: storage,
      api: api,
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.account.restore();
    await dependencies.settingsRepository.restore();
    await dependencies.settingsRepository.acceptCurrentPolicy(
      dataCollection: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScope(dependencies: dependencies, child: const LoginPage()),
        ),
      ),
    );
    await tester.pump();

    final pending = dependencies.account.login(
      username: studentId,
      password: 'pw',
      isGraduateAccount: false,
    );
    for (
      var i = 0;
      i < 10 && find.byType(AccountLoginStatus).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final status = find.byType(AccountLoginStatus);
    expect(status, findsOneWidget);
    expect(find.text('已保存账号'), findsOneWidget);
    expect(
      find.descendant(
        of: status,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: status,
        matching: find.textContaining('正在登录', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: status, matching: find.text('张三  $studentId')),
      findsOneWidget,
    );

    api.gate.complete(false);
    await pending;
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(AccountLoginStatus), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未登录页展示已保存账号：姓名清洗、缺姓名不重复学号', (tester) async {
    // 模拟旧版本：教务原文「姓名（学号）」被整串存进 name。
    final withoutPassword = SavedAccount(
      studentId: '923106840101',
      passwordToken: '',
      isGraduateAccount: false,
      savedAt: DateTime(2026, 1, 1),
      name: '张三（923106840101）',
    );
    // 没有姓名时，标题回退为学号，副标题不再重复学号。
    final withPassword = SavedAccount(
      studentId: '923106840102',
      passwordToken: obfuscateCredential('pw'),
      isGraduateAccount: false,
      savedAt: DateTime(2026, 1, 1),
    );
    await pumpLogin(
      tester,
      size: const Size(390, 844),
      savedAccounts: [withoutPassword, withPassword],
    );

    expect(find.text('已保存账号'), findsOneWidget);
    expect(find.text('登录其他账号'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);
    expect(find.textContaining('923106840101'), findsOneWidget);
    expect(find.text('923106840102'), findsOneWidget);
    expect(find.textContaining('923106840102'), findsOneWidget);
    expect(find.textContaining('未保存密码'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: '有保存账号时默认不展开登录表单');
    expect(find.text('登录教务系统以同步课表。'), findsNothing);
    expect(
      find.textContaining('账号只保存在本机'),
      findsNothing,
      reason: '账号列表不展示存储实现说明',
    );

    await tester.tap(find.text('登录其他账号'));
    await tester.pumpAndSettle();
    expect(find.text('返回账号列表'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.textContaining('学号去掉'), findsNothing);

    await tester.tap(find.text('返回账号列表'));
    await tester.pumpAndSettle();
    expect(find.text('已保存账号'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('张三'));
    await tester.pump(const Duration(milliseconds: 300));

    final username = tester.widget<TextField>(find.byType(TextField).first);
    expect(username.controller?.text, '923106840101');
    expect(tester.takeException(), isNull);
  });

  testWidgets('个人页电费格只列出已选中的宿舍', (tester) async {
    await pumpLogin(
      tester,
      size: const Size(390, 844),
      demo: true,
      extraStorage: const {
        'dorm_energy_memos':
            '[{"campus":"jiangyin","room":"10舍103","balance":80.91,"key":"10103"},'
            '{"campus":"nanjing","room":"27舍1307客厅","balance":40.54,"key":"0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3175&1307客厅"}]',
        'dorm_energy_personal_picks':
            '["jiangyin:10103","nanjing:0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3175&1307客厅"]',
      },
    );

    expect(find.text('电费'), findsOneWidget);
    expect(find.text('2 间'), findsOneWidget);
    expect(find.textContaining('10舍103 80.91 元'), findsOneWidget);
    expect(find.textContaining('27舍1307客厅 40.54 度'), findsOneWidget);
  });
}
