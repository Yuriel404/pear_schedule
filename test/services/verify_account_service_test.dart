import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/verify_account_service.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: <String, String>{'content-type': 'application/json'},
);

void main() {
  group('campusLogin', () {
    test('提交票据与 service，并解析会话令牌', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return _json(<String, dynamic>{
          'ok': true,
          'data': <String, dynamic>{
            'token': 'verify-token',
            'tokenType': 'Bearer',
            'expiresAt': '2026-01-01T00:00:00Z',
            'isNewUser': true,
            'student': <String, dynamic>{'studentId': '2024001'},
          },
        });
      });

      final service = VerifyAccountService(client: client);
      final result = await service.campusLogin(
        ticket: 'ST-1',
        service: 'https://verify.njust.store/api/auth/campus-login',
        platform: 'web',
      );

      expect(captured.method, 'POST');
      expect(captured.url.path, '/api/auth/campus-login');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['ticket'], 'ST-1');
      expect(body['service'], 'https://verify.njust.store/api/auth/campus-login');
      expect(body['platform'], 'web');
      expect(body.containsKey('deviceId'), isFalse);
      expect(captured.headers.containsKey('Authorization'), isFalse);

      expect(result.token, 'verify-token');
      expect(result.isNewUser, isTrue);
      expect(result.studentId, '2024001');
    });

    test('成功响应缺少 token 按失败处理', () async {
      final client = MockClient((request) async {
        return _json(<String, dynamic>{
          'ok': true,
          'data': <String, dynamic>{},
        });
      });

      expect(
        () => VerifyAccountService(client: client).campusLogin(
          ticket: 'ST-1',
          service: 'https://verify.njust.store/api/auth/campus-login',
        ),
        throwsA(isA<VerifyApiException>()),
      );
    });
  });

  group('fetchProfile', () {
    test('解析档案与绑定状态', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/user/profile');
        expect(request.headers['Authorization'], 'Bearer verify-token');
        return _json(<String, dynamic>{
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
              'hasCustomPassword': false,
            },
            'bindings': <String, dynamic>{
              'schoolBound': true,
              'emailBound': true,
              'wechatBound': false,
              'qqBound': true,
            },
          },
        });
      });

      final profile = await VerifyAccountService(
        client: client,
      ).fetchProfile('verify-token');

      expect(profile.studentId, '2024001');
      expect(profile.nickname, '张三');
      expect(profile.schoolBound, isTrue);
      expect(profile.qqBound, isTrue);
      expect(profile.wechatBound, isFalse);
      expect(profile.hasCustomPassword, isFalse);
      // 绑定了 QQ：即使没设独立密码也能免密登录用户中心。
      expect(profile.canUseUserCenterLogin, isTrue);
    });

    test('pending 会话没有学号，且判定为不可直接登录', () async {
      final client = MockClient((request) async {
        return _json(<String, dynamic>{
          'ok': true,
          'data': <String, dynamic>{
            'pending': true,
            'student': <String, dynamic>{},
            'account': <String, dynamic>{},
            'bindings': <String, dynamic>{},
          },
        });
      });

      final profile = await VerifyAccountService(
        client: client,
      ).fetchProfile('t');
      expect(profile.pending, isTrue);
      expect(profile.studentId, '');
      expect(profile.canUseUserCenterLogin, isFalse);
    });
  });

  group('setPassword', () {
    test('按服务端字段名提交 password 与 confirmPassword', () async {
      late Map<String, dynamic> body;
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return _json(<String, dynamic>{'ok': true, 'data': <String, dynamic>{}});
      });

      await VerifyAccountService(client: client).setPassword(
        token: 'verify-token',
        password: 'abcd1234',
        confirmPassword: 'abcd1234',
      );

      expect(captured.url.path, '/api/user/set-password');
      expect(captured.headers['Authorization'], 'Bearer verify-token');
      expect(body.keys.toSet(), <String>{'password', 'confirmPassword'});
      expect(body['password'], 'abcd1234');
    });
  });

  group('错误映射', () {
    test('401 标记为会话失效', () async {
      final client = MockClient((request) async {
        return _json(<String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'unauthorized',
            'message': '会话已失效',
          },
        }, status: 401);
      });

      try {
        await VerifyAccountService(client: client).fetchProfile('t');
        fail('应当抛出 VerifyApiException');
      } on VerifyApiException catch (error) {
        expect(error.isUnauthenticated, isTrue);
        expect(error.message, '会话已失效');
        expect(error.statusCode, 401);
      }
    });

    test('verification_required 标记为需要补认证', () async {
      final client = MockClient((request) async {
        return _json(<String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'verification_required',
            'message': '请先完成学籍核验',
          },
        }, status: 403);
      });

      try {
        await VerifyAccountService(client: client).fetchProfile('t');
        fail('应当抛出 VerifyApiException');
      } on VerifyApiException catch (error) {
        expect(error.needsVerification, isTrue);
        expect(error.isUnauthenticated, isFalse);
      }
    });

    test('非 JSON 响应转成可读错误', () async {
      final client = MockClient((request) async {
        return http.Response('<html>502</html>', 502);
      });

      expect(
        () => VerifyAccountService(client: client).fetchProfile('t'),
        throwsA(isA<VerifyApiException>()),
      );
    });
  });

  group('令牌请求头与补认证错误码', () {
    test('campusLogin 写入本地令牌与用户中心令牌请求头', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return _json(<String, dynamic>{
          'ok': true,
          'data': <String, dynamic>{
            'token': 'verify-token',
            'isNewUser': false,
            'student': <String, dynamic>{'studentId': '2024001'},
          },
        });
      });

      await VerifyAccountService(client: client).campusLogin(
        ticket: 'ST-1',
        service: 'https://bkjw.njust.edu.cn/index',
        bearerToken: 'local-pending-token',
        userCenterToken: 'official-token',
      );

      expect(captured.headers['Authorization'], 'Bearer local-pending-token');
      expect(captured.headers['X-UserCenter-Token'], 'official-token');
    });

    test('campusLogin 只传用户中心令牌时不带 Authorization', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return _json(<String, dynamic>{
          'ok': true,
          'data': <String, dynamic>{
            'token': 'verify-token',
            'student': <String, dynamic>{'studentId': '2024001'},
          },
        });
      });

      await VerifyAccountService(client: client).campusLogin(
        ticket: 'ST-1',
        service: 'https://bkjw.njust.edu.cn/index',
        userCenterToken: 'official-token',
      );

      expect(captured.headers.containsKey('Authorization'), isFalse);
      expect(captured.headers['X-UserCenter-Token'], 'official-token');
    });

    test('403 NEED_BIND_STUDENT_ID 标记为需要补认证', () async {
      final client = MockClient((request) async {
        return _json(<String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'NEED_BIND_STUDENT_ID',
            'message': '请先完成学号认证',
          },
        }, status: 403);
      });

      try {
        await VerifyAccountService(client: client).fetchProfile('t');
        fail('应当抛出 VerifyApiException');
      } on VerifyApiException catch (error) {
        expect(error.needsVerification, isTrue);
        expect(error.isUnauthenticated, isFalse);
        expect(error.statusCode, 403);
      }
    });

    test('非 403 的同名错误码不按补认证处理', () async {
      final client = MockClient((request) async {
        return _json(<String, dynamic>{
          'ok': false,
          'error': <String, dynamic>{
            'code': 'NEED_BIND_STUDENT_ID',
            'message': 'x',
          },
        }, status: 400);
      });

      try {
        await VerifyAccountService(client: client).fetchProfile('t');
        fail('应当抛出 VerifyApiException');
      } on VerifyApiException catch (error) {
        expect(error.needsVerification, isFalse);
      }
    });
  });
}
