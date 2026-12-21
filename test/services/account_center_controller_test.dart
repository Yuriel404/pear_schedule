import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/account_center_controller.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/user_center_oauth.dart';
import 'package:njust_schedule/services/verify_account_service.dart';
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

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: <String, String>{'content-type': 'application/json'},
);

Map<String, dynamic> _profileData({
  bool hasCustomPassword = false,
  bool wechatBound = false,
  bool qqBound = false,
}) => <String, dynamic>{
  'ok': true,
  'data': <String, dynamic>{
    'pending': false,
    'student': <String, dynamic>{
      'studentId': '2024001',
      'email': '2024001@njust.edu.cn',
      'role': 'student',
    },
    'account': <String, dynamic>{
      'nickname': '张三',
      'hasCustomPassword': hasCustomPassword,
    },
    'bindings': <String, dynamic>{
      'schoolBound': true,
      'emailBound': true,
      'wechatBound': wechatBound,
      'qqBound': qqBound,
    },
  },
};

/// 记录请求顺序，供断言「先建号、再拉档案」。
class _Recorder {
  final List<String> calls = <String>[];
}

void main() {
  setUp(() {
    // PKCE 待用状态在原生实现里写入 SharedPreferences；每个用例从空白开始。
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('signInWithCampusSession', () {
    test('换不出票据时不建号，只记原因', () async {
      var called = false;
      final client = MockClient((request) async {
        called = true;
        return _json(<String, dynamic>{});
      });
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(client: client),
      );

      final ok = await controller.signInWithCampusSession(
        issueTicket: (service) async => null,
      );

      expect(ok, isFalse);
      expect(called, isFalse, reason: '没有票据就不该发任何请求');
      expect(controller.lastError, isNotNull);
      expect(controller.profile, isNull);
    });

    test('拿到票据后建号并拉档案，缓存全部落盘', () async {
      final recorder = _Recorder();
      final client = MockClient((request) async {
        recorder.calls.add(request.url.path);
        if (request.url.path == '/api/auth/campus-login') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['ticket'], 'ST-1');
          expect(body['service'], AccountCenterController.campusService);
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': 'verify-token',
              'isNewUser': true,
              'student': <String, dynamic>{'studentId': '2024001'},
            },
          });
        }
        return _json(_profileData());
      });

      final preferences = _FakePreferences();
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );

      final ok = await controller.signInWithCampusSession(
        issueTicket: (service) async {
          expect(service, AccountCenterController.campusService);
          return 'ST-1';
        },
      );

      expect(ok, isTrue);
      expect(recorder.calls, <String>[
        '/api/auth/campus-login',
        '/api/user/profile',
      ]);
      expect(controller.hasVerifySession, isTrue);
      expect(controller.profile!.studentId, '2024001');
      expect(
        preferences.values.containsKey(AccountCenterController.profileCacheKey),
        isTrue,
      );
      // 令牌落盘必须经过混淆，不能是明文。
      final stored = preferences.values[AccountCenterController.verifyTokenKey];
      expect(stored, isA<String>());
      expect(stored as String, isNot('verify-token'));
    });

    test('已有会话时不重新建号，只刷新档案', () async {
      final recorder = _Recorder();
      final client = MockClient((request) async {
        recorder.calls.add(request.url.path);
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{'token': 'verify-token'},
          });
        }
        return _json(_profileData());
      });
      final preferences = _FakePreferences();
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );

      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      recorder.calls.clear();
      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-2',
      );

      expect(recorder.calls, <String>['/api/user/profile']);
    });

    test('本地 verify 会话已过期时用学校票据重新换票', () async {
      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.verifyTokenKey] =
          obfuscateCredential('expired-token');
      preferences.values[AccountCenterController.verifyExpiresAtKey] =
          DateTime.now()
              .toUtc()
              .subtract(const Duration(minutes: 5))
              .toIso8601String();
      preferences.values[AccountCenterController.profileCacheKey] = jsonEncode(
        <String, dynamic>{
          'pending': false,
          'student': <String, dynamic>{'studentId': '2024001'},
          'account': <String, dynamic>{'hasCustomPassword': false},
          'bindings': <String, dynamic>{'schoolBound': true},
        },
      );
      final calls = <String>[];
      final client = MockClient((request) async {
        calls.add(request.url.path);
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': 'fresh-token',
              'expiresAt': DateTime.now()
                  .toUtc()
                  .add(const Duration(days: 7))
                  .toIso8601String(),
            },
          });
        }
        return _json(_profileData());
      });
      var ticketCalls = 0;
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );

      final ok = await controller.signInWithCampusSession(
        issueTicket: (service) async {
          ticketCalls++;
          return 'ST-new';
        },
      );

      expect(ok, isTrue);
      expect(ticketCalls, 1);
      expect(calls, <String>['/api/auth/campus-login', '/api/user/profile']);
      expect(
        preferences.values[AccountCenterController.verifyTokenKey],
        isNot('fresh-token'),
      );
      expect(
        preferences.values[AccountCenterController.verifyExpiresAtKey],
        isNotEmpty,
      );
    });

    test('旧会话刷新档案遇 401 时继续用票据重新换票', () async {
      var campusLoginCalls = 0;
      var rejectOldToken = false;
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          campusLoginCalls++;
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': campusLoginCalls == 1 ? 'old-token' : 'fresh-token',
            },
          });
        }
        if (rejectOldToken &&
            request.headers['authorization'] == 'Bearer old-token') {
          return _json(<String, dynamic>{
            'ok': false,
            'error': <String, dynamic>{
              'code': 'unauthorized',
              'message': '登录状态已失效，请重新登录',
            },
          }, status: 401);
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(client: client),
      );
      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      expect(campusLoginCalls, 1);

      rejectOldToken = true;
      final ok = await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-2',
      );

      expect(ok, isTrue);
      expect(campusLoginCalls, 2);
      expect(controller.hasVerifySession, isTrue);
      expect(controller.lastError, isNull);
    });

    test('学校静默换票会清掉此前未绑定的用户中心令牌', () async {
      String jwt(Map<String, dynamic> payload) {
        final header = base64Url.encode(utf8.encode('{"alg":"RS256"}'));
        final body = base64Url.encode(utf8.encode(jsonEncode(payload)));
        return '$header.$body.c2ln';
      }

      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.accessTokenKey] =
          obfuscateCredential(
            jwt(<String, dynamic>{'sub': 'someone', 'tag': 'normal'}),
          );
      preferences.values[AccountCenterController.refreshTokenKey] =
          obfuscateCredential('rt-old');
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': 'verify-token',
              'isNewUser': true,
              'student': <String, dynamic>{'studentId': '2024001'},
            },
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );

      await controller.restore();
      expect(controller.needsStudentVerification, isTrue);

      final ok = await controller.signInWithTicket(
        ticket: 'ST-1',
        service: AccountCenterController.campusService,
      );

      expect(ok, isTrue);
      expect(controller.hasVerifySession, isTrue);
      expect(controller.hasUserCenterToken, isFalse);
      expect(controller.needsStudentVerification, isFalse);
      expect(
        preferences.values.containsKey(AccountCenterController.accessTokenKey),
        isFalse,
      );
      expect(
        preferences.values.containsKey(AccountCenterController.refreshTokenKey),
        isFalse,
      );
    });

    test('待补认证档案手动绑定时会重新换票，不把它当成已绑定', () async {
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
      final client = MockClient((request) async {
        calls.add(request.url.path);
        if (request.url.path == '/api/auth/campus-login') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['ticket'], 'ST-manual');
          expect(body['service'], AccountCenterController.campusService);
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': 'verify-new',
              'isNewUser': false,
              'student': <String, dynamic>{'studentId': '2024001'},
            },
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
        issueServiceTicket: (service) async {
          expect(service, AccountCenterController.campusService);
          return 'ST-manual';
        },
      );

      await controller.restore();
      expect(controller.profile!.pending, isTrue);

      final ok = await controller.bindCampusIdentity();

      expect(ok, isTrue);
      expect(calls, <String>['/api/auth/campus-login', '/api/user/profile']);
      expect(controller.profile!.pending, isFalse);
      expect(controller.profile!.studentId, '2024001');
      expect(controller.profile!.schoolBound, isTrue);
    });

    test('没有当前学校会话的换票能力时给出可读原因', () async {
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(
          client: MockClient((request) async => _json(<String, dynamic>{})),
        ),
      );

      expect(await controller.bindCampusIdentity(), isFalse);
      expect(controller.lastError, '请先完成校园身份登录，再绑定学籍');
    });
  });

  group('needsIceBreaking', () {
    test('既没设独立密码也没绑微信 QQ 时为真', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{'token': 'verify-token'},
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(client: client),
      );

      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      expect(controller.needsIceBreaking, isTrue);
    });

    test('已绑定 QQ 时为假', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{'token': 'verify-token'},
          });
        }
        return _json(_profileData(qqBound: true));
      });
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(client: client),
      );

      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      expect(controller.needsIceBreaking, isFalse);
    });

    test('档案未就绪时不提示，避免凭空的对话框', () {
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(
          client: MockClient((request) async => _json(<String, dynamic>{})),
        ),
      );
      expect(controller.needsIceBreaking, isFalse);
    });
  });

  group('setPassword', () {
    test('本地先校验，不合规不发请求', () async {
      var called = false;
      final client = MockClient((request) async {
        called = true;
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(client: client),
      );
      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      called = false;

      expect(
        await controller.setPassword(
          password: 'short',
          confirmPassword: 'short',
        ),
        isFalse,
      );
      expect(
        await controller.setPassword(
          password: 'abcdefgh',
          confirmPassword: 'abcdefgh',
        ),
        isFalse,
        reason: '纯字母不合规',
      );
      expect(
        await controller.setPassword(
          password: 'abcd1234',
          confirmPassword: 'abcd5678',
        ),
        isFalse,
        reason: '两次输入不一致',
      );
      expect(called, isFalse);
      expect(controller.lastError, isNotNull);
    });

    test('没有会话时直接拒绝', () async {
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(
          client: MockClient((request) async => _json(<String, dynamic>{})),
        ),
      );
      expect(
        await controller.setPassword(
          password: 'abcd1234',
          confirmPassword: 'abcd1234',
        ),
        isFalse,
      );
      expect(controller.lastError, '请先完成校园身份登录');
    });

    test('成功后本地立即把 hasCustomPassword 置真', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/user/set-password') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{},
          });
        }
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{'token': 'verify-token'},
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(client: client),
      );
      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      expect(controller.needsIceBreaking, isTrue);

      final ok = await controller.setPassword(
        password: 'abcd1234',
        confirmPassword: 'abcd1234',
      );

      expect(ok, isTrue);
      expect(controller.profile!.hasCustomPassword, isTrue);
      expect(controller.needsIceBreaking, isFalse);
      expect(controller.lastError, isNull);
    });

    test('verify 会话被服务端判失效时用学校票据重换并重试一次', () async {
      var campusLoginCalls = 0;
      var setPasswordCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          campusLoginCalls++;
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': 'verify-token-$campusLoginCalls',
            },
          });
        }
        if (request.url.path == '/api/user/set-password') {
          setPasswordCalls++;
          if (request.headers['authorization'] != 'Bearer verify-token-2') {
            return _json(<String, dynamic>{
              'ok': false,
              'error': <String, dynamic>{
                'code': 'unauthorized',
                'message': '登录状态已失效，请重新登录',
              },
            }, status: 401);
          }
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{},
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(client: client),
        issueServiceTicket: (service) async => 'ST-2',
      );
      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      expect(campusLoginCalls, 1);

      final ok = await controller.setPassword(
        password: 'abcd1234',
        confirmPassword: 'abcd1234',
      );

      expect(ok, isTrue);
      expect(campusLoginCalls, 2);
      expect(setPasswordCalls, 2);
      expect(controller.hasVerifySession, isTrue);
      expect(controller.lastError, isNull);
    });
  });

  group('restore 与 clear', () {
    test('从缓存恢复档案，不必重新请求', () async {
      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.profileCacheKey] = jsonEncode(
        <String, dynamic>{
          'pending': false,
          'student': <String, dynamic>{'studentId': '2024001'},
          'account': <String, dynamic>{'hasCustomPassword': true},
          'bindings': <String, dynamic>{'qqBound': true},
        },
      );
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(
          client: MockClient((request) async => _json(<String, dynamic>{})),
        ),
      );

      await controller.restore();

      expect(controller.profile!.studentId, '2024001');
      expect(controller.profile!.hasCustomPassword, isTrue);
      expect(controller.needsIceBreaking, isFalse);
    });

    test('clear 清空会话、档案与全部缓存键', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{'token': 'verify-token'},
          });
        }
        return _json(_profileData());
      });
      final preferences = _FakePreferences();
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );
      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );
      expect(controller.hasVerifySession, isTrue);

      await controller.clear();

      expect(controller.hasVerifySession, isFalse);
      expect(controller.profile, isNull);
      expect(controller.lastError, isNull);
      expect(
        preferences.values.containsKey(AccountCenterController.profileCacheKey),
        isFalse,
      );
    });
  });

  group('refreshProfile 的 401 处理', () {
    test('会话失效时清掉本地令牌，档案保留最后已知值', () async {
      final preferences = _FakePreferences();
      var expire = false;
      final client = MockClient((request) async {
        if (expire && request.url.path == '/api/user/profile') {
          return _json(<String, dynamic>{
            'ok': false,
            'error': <String, dynamic>{
              'code': 'unauthorized',
              'message': '会话已失效',
            },
          }, status: 401);
        }
        if (request.url.path == '/api/auth/campus-login') {
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{'token': 'verify-token'},
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );
      await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-1',
      );

      expire = true;
      final profile = await controller.refreshProfile();

      expect(controller.hasVerifySession, isFalse);
      expect(
        preferences.values.containsKey(AccountCenterController.verifyTokenKey),
        isFalse,
      );
      expect(profile!.studentId, '2024001');
      expect(controller.lastError, '会话已失效');
    });
  });

  group('ecosystemReadiness', () {
    /// 只靠缓存装配控制器，不发任何请求。
    AccountCenterController cachedController(_FakePreferences preferences) =>
        AccountCenterController(
          preferences: preferences,
          verify: VerifyAccountService(
            client: MockClient((request) async => _json(<String, dynamic>{})),
          ),
        );

    test('持有官方令牌时直接放行', () async {
      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.accessTokenKey] =
          obfuscateCredential('at-1');
      final controller = cachedController(preferences);

      await controller.restore();

      expect(controller.ecosystemReadiness, EcosystemReadiness.ready);
      expect(controller.needsIceBreaking, isFalse);
    });

    test('有独立密码但没令牌：走一次授权即可', () async {
      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.profileCacheKey] = jsonEncode(
        <String, dynamic>{
          'student': <String, dynamic>{'studentId': '2024001'},
          'account': <String, dynamic>{'hasCustomPassword': true},
          'bindings': <String, dynamic>{},
        },
      );
      final controller = cachedController(preferences);

      await controller.restore();

      expect(
        controller.ecosystemReadiness,
        EcosystemReadiness.needsUserCenterLogin,
      );
      expect(controller.needsIceBreaking, isFalse);
    });

    test('既无密码也无社交绑定：先设密码', () async {
      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.profileCacheKey] = jsonEncode(
        <String, dynamic>{
          'student': <String, dynamic>{'studentId': '2024001'},
          'account': <String, dynamic>{'hasCustomPassword': false},
          'bindings': <String, dynamic>{'wechatBound': false, 'qqBound': false},
        },
      );
      final controller = cachedController(preferences);

      await controller.restore();

      expect(
        controller.ecosystemReadiness,
        EcosystemReadiness.needsSetPassword,
      );
      expect(controller.needsIceBreaking, isTrue);
    });

    test('档案未就绪时不做判断', () async {
      final controller = cachedController(_FakePreferences());
      await controller.restore();
      expect(controller.ecosystemReadiness, EcosystemReadiness.unknown);
    });
  });

  group('授权回调与学籍引导', () {
    /// 拼一个签名位占位的 JWT，只关心载荷。
    String jwt(Map<String, dynamic> payload) {
      final header = base64Url.encode(utf8.encode('{"alg":"RS256"}'));
      final body = base64Url.encode(utf8.encode(jsonEncode(payload)));
      return '$header.$body.c2ln';
    }

    AccountCenterController controllerWithClaims(
      Map<String, dynamic> payload,
      _FakePreferences preferences,
    ) {
      final oauth = UserCenterOAuth(
        clientId: 'app_course',
        client: MockClient((request) async {
          return _json(<String, dynamic>{
            'access_token': 'at-1',
            'id_token': jwt(payload),
            'refresh_token': 'rt-1',
          });
        }),
      );
      return AccountCenterController(
        preferences: preferences,
        oauth: oauth,
        verify: VerifyAccountService(
          client: MockClient((request) async => _json(<String, dynamic>{})),
        ),
      );
    }

    test('未绑定学籍的账号换票成功，但要求引导补认证', () async {
      final preferences = _FakePreferences();
      final controller = controllerWithClaims(<String, dynamic>{
        'sub': 'someone',
        'tag': 'normal',
      }, preferences);

      final authorizeUri = await controller.beginUserCenterLogin();
      final claims = await controller.completeUserCenterLogin(
        code: 'the-code',
        state: authorizeUri.queryParameters['state']!,
      );

      expect(claims, isNotNull);
      expect(claims!.isVerifiedStudent, isFalse);
      expect(controller.hasUserCenterToken, isTrue);

      expect(controller.takeStudentVerificationGuide(), isTrue);
      expect(
        controller.takeStudentVerificationGuide(),
        isFalse,
        reason: '标记只能被取走一次，不能反复弹窗',
      );
      expect(
        preferences.values.containsKey(AccountCenterController.accessTokenKey),
        isTrue,
      );
    });

    test('已绑定学籍的账号不弹引导', () async {
      final controller = controllerWithClaims(<String, dynamic>{
        'sub': '2024001',
        'tag': 'verified_student',
        'properties': <String, dynamic>{'student_id': '2024001'},
      }, _FakePreferences());

      final authorizeUri = await controller.beginUserCenterLogin();
      final claims = await controller.completeUserCenterLogin(
        code: 'the-code',
        state: authorizeUri.queryParameters['state']!,
      );

      expect(claims!.isVerifiedStudent, isTrue);
      expect(controller.takeStudentVerificationGuide(), isFalse);
    });

    test('state 不符时拒绝换票，不落任何令牌', () async {
      final preferences = _FakePreferences();
      final controller = controllerWithClaims(<String, dynamic>{
        'sub': 'someone',
      }, preferences);

      await controller.beginUserCenterLogin();
      final claims = await controller.completeUserCenterLogin(
        code: 'the-code',
        state: 'forged-state',
      );

      expect(claims, isNull);
      expect(controller.hasUserCenterToken, isFalse);
      expect(
        preferences.values.containsKey(AccountCenterController.accessTokenKey),
        isFalse,
      );
      expect(controller.lastError, '授权状态校验未通过，请重新登录');
    });

    test('start 后没发起授权（无暂存 state）时拒绝换票', () async {
      final controller = controllerWithClaims(<String, dynamic>{
        'sub': 'someone',
      }, _FakePreferences());
      // PKCE 暂存是进程级存储，前面用例留下的 state 会被读到；先清干净。
      await controller.clear();

      final claims = await controller.completeUserCenterLogin(
        code: 'the-code',
        state: 'anything',
      );

      expect(claims, isNull);
      expect(controller.lastError, '授权信息已失效，请重新登录');
    });

    test('用户取消授权时记录可读原因', () {
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        verify: VerifyAccountService(
          client: MockClient((request) async => _json(<String, dynamic>{})),
        ),
      );

      controller.recordAuthorizationError('access_denied');
      expect(controller.lastError, '已取消授权');

      controller.recordAuthorizationError('');
      expect(controller.lastError, '已取消授权', reason: '空错误不覆盖已有原因');
    });

    test('补认证完成后刷新令牌，识别到学籍绑定', () async {
      final preferences = _FakePreferences();
      var refreshed = false;
      final oauth = UserCenterOAuth(
        clientId: 'app_course',
        client: MockClient((request) async {
          if (request.url.path != '/api/login/oauth/access_token') {
            return _json(<String, dynamic>{});
          }
          final form = Uri.splitQueryString(request.body);
          if (form['grant_type'] == 'refresh_token') {
            refreshed = true;
            return _json(<String, dynamic>{
              'access_token': 'at-2',
              'id_token': jwt(<String, dynamic>{
                'sub': 'someone',
                'tag': 'verified_student',
                'properties': <String, dynamic>{
                  'student_id': '2024001',
                  'verified_by': 'edu_email',
                },
              }),
              'refresh_token': 'rt-2',
            });
          }
          return _json(<String, dynamic>{
            'access_token': 'at-1',
            'id_token': jwt(<String, dynamic>{
              'sub': 'someone',
              'tag': 'normal',
            }),
            'refresh_token': 'rt-1',
          });
        }),
      );
      final controller = AccountCenterController(
        preferences: preferences,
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
      expect(controller.needsStudentVerification, isTrue);

      expect(await controller.refreshPendingStudentVerification(), isTrue);
      expect(refreshed, isTrue);
      expect(controller.claims!.isVerifiedStudent, isTrue);
      expect(controller.claims!.studentId, '2024001');
      expect(controller.needsStudentVerification, isFalse);
      expect(
        preferences.values.containsKey(AccountCenterController.accessTokenKey),
        isTrue,
      );
    });

    test('没有 refresh_token 时不会把未绑定账号误判为已绑定', () async {
      final controller = AccountCenterController(
        preferences: _FakePreferences(),
        oauth: UserCenterOAuth(
          clientId: 'app_course',
          client: MockClient((request) async {
            return _json(<String, dynamic>{
              'access_token': 'at-1',
              'id_token': jwt(<String, dynamic>{
                'sub': 'someone',
                'tag': 'normal',
              }),
            });
          }),
        ),
        verify: VerifyAccountService(
          client: MockClient((request) async => _json(<String, dynamic>{})),
        ),
      );
      final authorizeUri = await controller.beginUserCenterLogin();
      await controller.completeUserCenterLogin(
        code: 'the-code',
        state: authorizeUri.queryParameters['state']!,
      );

      expect(await controller.refreshPendingStudentVerification(), isFalse);
      expect(controller.needsStudentVerification, isTrue);
    });
  });

  group('校园建号携带令牌', () {
    test('待补认证档案不提前返回，改传本地待补令牌', () async {
      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.verifyTokenKey] =
          obfuscateCredential('pending-token');
      preferences.values[AccountCenterController.profileCacheKey] = jsonEncode(
        <String, dynamic>{
          'pending': true,
          'student': <String, dynamic>{},
          'account': <String, dynamic>{'nickname': '微信用户'},
          'bindings': <String, dynamic>{},
        },
      );
      preferences.values[AccountCenterController.accessTokenKey] =
          obfuscateCredential('official-token');
      String? seenAuth;
      String? seenCenter;
      var ticketCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          seenAuth = request.headers['Authorization'];
          seenCenter = request.headers['X-UserCenter-Token'];
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': 'bound-token',
              'isNewUser': false,
              'student': <String, dynamic>{'studentId': '2024001'},
            },
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );

      final ok = await controller.signInWithCampusSession(
        issueTicket: (service) async {
          ticketCalls++;
          return 'ST-1';
        },
      );

      expect(ok, isTrue);
      expect(ticketCalls, 1, reason: '待补认证档案不能跳过换票');
      expect(seenAuth, 'Bearer pending-token');
      expect(seenCenter, isNull, reason: '本地待补令牌优先，不再带官方令牌');
      expect(controller.profile!.pending, isFalse);
      expect(controller.profile!.studentId, '2024001');
    });

    test('没有待补令牌时把用户中心官方令牌放进 X-UserCenter-Token', () async {
      final preferences = _FakePreferences();
      preferences.values[AccountCenterController.accessTokenKey] =
          obfuscateCredential('official-token');
      String? seenAuth;
      String? seenCenter;
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/campus-login') {
          seenAuth = request.headers['Authorization'];
          seenCenter = request.headers['X-UserCenter-Token'];
          return _json(<String, dynamic>{
            'ok': true,
            'data': <String, dynamic>{
              'token': 'verify-token',
              'isNewUser': false,
              'student': <String, dynamic>{'studentId': '2024001'},
            },
          });
        }
        return _json(_profileData());
      });
      final controller = AccountCenterController(
        preferences: preferences,
        verify: VerifyAccountService(client: client),
      );

      final ok = await controller.signInWithCampusSession(
        issueTicket: (service) async => 'ST-2',
      );

      expect(ok, isTrue);
      expect(seenAuth, isNull);
      expect(seenCenter, 'official-token');
    });
  });
}
