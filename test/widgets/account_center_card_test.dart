import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/account_center_controller.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/verify_account_service.dart';
import 'package:njust_schedule/widgets/account_center_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePreferences implements PreferencesService {
  final Map<String, Object> values = <String, Object>{};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key] as String?;

  @override
  bool? getBool(String key) => values[key] as bool?;

  @override
  double? getDouble(String key) => values[key] as double?;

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

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: <String, String>{'content-type': 'application/json'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('账号卡片可手动重试静默换票绑定', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = _FakePreferences();
    preferences.values[AccountCenterController.verifyTokenKey] =
        obfuscateCredential('verify-old');
    preferences.values[AccountCenterController.profileCacheKey] = jsonEncode(
      <String, dynamic>{
        'pending': true,
        'student': <String, dynamic>{},
        'account': <String, dynamic>{},
        'bindings': <String, dynamic>{
          'schoolBound': false,
          'emailBound': false,
        },
      },
    );
    final calls = <String>[];
    final controller = AccountCenterController(
      preferences: preferences,
      issueServiceTicket: (service) async => 'ST-manual',
      verify: VerifyAccountService(
        client: MockClient((request) async {
          calls.add(request.url.path);
          if (request.url.path == '/api/auth/campus-login') {
            return _json(<String, dynamic>{
              'ok': true,
              'data': <String, dynamic>{
                'token': 'verify-new',
                'isNewUser': false,
                'student': <String, dynamic>{'studentId': '2024001'},
              },
            });
          }
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'pending': false,
              'student': <String, dynamic>{
                'studentId': '2024001',
                'role': 'student',
              },
              'account': <String, dynamic>{'nickname': '张三'},
              'bindings': <String, dynamic>{
                'schoolBound': true,
                'emailBound': false,
                'wechatBound': false,
                'qqBound': false,
              },
            },
          });
        }),
      ),
    );
    await controller.restore();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AccountCenterCard(controller: controller)),
      ),
    );
    expect(find.text('学号'), findsOneWidget);
    expect(find.text('未绑定'), findsOneWidget);
    expect(find.text('绑定学籍'), findsOneWidget);

    await tester.tap(find.text('绑定学籍'));
    await tester.pumpAndSettle();

    expect(calls, <String>['/api/auth/campus-login', '/api/user/profile']);
    expect(find.text('学籍绑定完成'), findsOneWidget);
    expect(find.text('绑定学籍'), findsNothing);
    expect(find.text('2024001'), findsOneWidget);
    expect(controller.profile!.schoolBound, isTrue);
  });

  testWidgets('首次自动绑定失败、尚无档案时也可从卡片手动绑定', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final calls = <String>[];
    final controller = AccountCenterController(
      preferences: _FakePreferences(),
      issueServiceTicket: (service) async => 'ST-retry',
      verify: VerifyAccountService(
        client: MockClient((request) async {
          calls.add(request.url.path);
          if (request.url.path == '/api/auth/campus-login') {
            return _json(<String, dynamic>{
              'ok': true,
              'data': <String, dynamic>{
                'token': 'verify-new',
                'isNewUser': true,
                'student': <String, dynamic>{'studentId': '2024001'},
              },
            });
          }
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'pending': false,
              'student': <String, dynamic>{
                'studentId': '2024001',
                'role': 'student',
              },
              'account': <String, dynamic>{'nickname': '张三'},
              'bindings': <String, dynamic>{
                'schoolBound': true,
                'emailBound': false,
                'wechatBound': false,
                'qqBound': false,
              },
            },
          });
        }),
      ),
    );
    await controller.restore();
    expect(controller.profile, isNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AccountCenterCard(controller: controller)),
      ),
    );
    expect(find.textContaining('尚未获取到学籍档案'), findsOneWidget);
    expect(find.text('绑定学籍'), findsOneWidget);

    await tester.tap(find.text('绑定学籍'));
    await tester.pumpAndSettle();

    expect(calls, <String>['/api/auth/campus-login', '/api/user/profile']);
    expect(find.text('学籍绑定完成'), findsOneWidget);
    expect(find.text('2024001'), findsOneWidget);
    expect(controller.profile!.schoolBound, isTrue);
  });
}
