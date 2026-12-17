import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/models/credential_models.dart';
import 'package:njust_schedule/services/credential_lifecycle.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/session_persistence.dart';
import 'package:njust_schedule/views/credential_manager_page.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, String> values = {};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key];

  @override
  bool? getBool(String key) => null;

  @override
  double? getDouble(String key) => null;

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async => true;

  @override
  Future<bool> setDouble(String key, double value) async => true;

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

void main() {
  testWidgets('凭据默认掩码，经确认弹窗后才显示原文并可重新隐藏', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final storage = _MemoryStorage();
    final cookies = [
      {
        'name': 'CASTGC',
        'value': 'castgc-secret-value',
        'domain': 'ids.njust.edu.cn',
        'path': '/',
        'hostOnly': true,
        'secure': true,
        'httpOnly': true,
        'expires': DateTime.now()
            .add(const Duration(days: 30))
            .millisecondsSinceEpoch,
      },
    ];
    final journal = CredentialJournal(storage, now: () => DateTime(2026, 3, 1));
    await journal.syncCookies(
      cookies,
      username: '923106840000',
      reason: '账号密码登录',
    );
    await journal.recordServiceTicket(
      service: 'https://ehall2.njust.edu.cn/login',
      success: true,
      fingerprint: credentialFingerprint('st-secret-value'),
      secret: 'st-secret-value',
    );
    await PreferencesSessionPersistence(
      storage,
    ).write(username: '923106840000', cookies: cookies);

    final dependencies = AppDependencies(
      storage: storage,
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.credentialManager.restore();
    final castgcRecord = dependencies.credentialManager.records.firstWhere(
      (record) => record.kind == CredentialKind.castgc,
    );
    expect(castgcRecord.rawValue, 'castgc-secret-value');
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: CredentialManagerPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, '凭据管理器'), findsOneWidget);
    expect(find.text('更新凭据'), findsOneWidget);
    expect(find.text('CASTGC'), findsOneWidget);
    expect(find.textContaining('CAS ST'), findsWidgets);
    expect(find.textContaining('最近日志'), findsOneWidget);
    expect(find.textContaining('指纹'), findsNothing);

    await tester.tap(find.text('CASTGC'));
    await tester.pumpAndSettle();
    expect(find.text('******'), findsOneWidget);
    expect(find.textContaining('castgc-secret-value'), findsNothing);
    expect(find.textContaining('st-secret-value'), findsNothing);

    await tester.tap(find.text('显示'));
    await tester.pumpAndSettle();
    expect(find.text('显示 CASTGC？'), findsOneWidget);
    expect(find.textContaining('等同于账号密码'), findsOneWidget);
    expect(find.textContaining('拥有最高权限'), findsOneWidget);
    expect(find.textContaining('castgc-secret-value'), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.textContaining('castgc-secret-value'), findsNothing);

    await tester.tap(find.text('显示'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仍要显示'));
    await tester.pumpAndSettle();
    expect(find.text('castgc-secret-value'), findsOneWidget);

    await tester.tap(find.text('隐藏'));
    await tester.pumpAndSettle();
    expect(find.text('******'), findsOneWidget);
    expect(find.textContaining('castgc-secret-value'), findsNothing);

    await tester.ensureVisible(find.text('更新凭据'));
    await tester.tap(find.text('更新凭据'));
    await tester.pumpAndSettle();
    expect(find.text('请先登录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
