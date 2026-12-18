import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/account_center_controller.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/user_center_oauth.dart';
import 'package:njust_schedule/services/verify_account_service.dart';
import 'package:njust_schedule/widgets/student_verification_guide.dart';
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

String _jwt(Map<String, dynamic> payload) {
  final header = base64Url.encode(utf8.encode('{"alg":"RS256"}'));
  final body = base64Url.encode(utf8.encode(jsonEncode(payload)));
  return '$header.$body.c2ln';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('引导回到学校统一身份认证登录，不再跳转邮箱补认证', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final oauth = UserCenterOAuth(
      clientId: 'app_course',
      client: MockClient((request) async {
        if (request.url.path != '/api/login/oauth/access_token') {
          return _json(<String, dynamic>{});
        }
        return _json(<String, dynamic>{
          'access_token': 'at-1',
          'id_token': _jwt(<String, dynamic>{
            'sub': 'someone',
            'tag': 'normal',
          }),
          'refresh_token': 'rt-1',
        });
      }),
    );
    final controller = AccountCenterController(
      preferences: _FakePreferences(),
      oauth: oauth,
      verify: VerifyAccountService(
        client: MockClient((request) async => _json(<String, dynamic>{})),
      ),
    );
    final authorizeUri = await controller.beginUserCenterLogin();
    await controller.completeUserCenterLogin(
      code: 'the-code',
      state: authorizeUri.queryParameters['state']!,
    );
    controller.takeStudentVerificationGuide();
    expect(controller.needsStudentVerification, isTrue);

    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await StudentVerificationGuide.show(
                  context,
                  controller: controller,
                );
              },
              child: const Text('打开引导'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开引导'));
    await tester.pumpAndSettle();

    expect(find.text('完成学校统一身份认证登录'), findsOneWidget);
    expect(find.textContaining('静默换取一次性票据'), findsOneWidget);
    expect(find.textContaining('邮箱验证码'), findsOneWidget);

    await tester.tap(find.text('去学校登录'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.text('完成学校统一身份认证登录'), findsNothing);
  });
}
