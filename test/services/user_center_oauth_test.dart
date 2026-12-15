import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/user_center_oauth.dart';

void main() {
  group('PkcePair', () {
    test('S256 challenge 与 RFC 7636 附录 B 的示例一致', () {
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      final pair = PkcePair.fromVerifier(verifier);

      expect(pair.verifier, verifier);
      expect(pair.challenge, 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    });

    test('challenge 不含 Base64 填充符', () {
      final pair = UserCenterOAuth(clientId: 'app_course').createPkcePair();
      expect(pair.challenge.contains('='), isFalse);
      expect(pair.challenge.contains('+'), isFalse);
      expect(pair.challenge.contains('/'), isFalse);
    });
  });

  group('buildAuthorizeUrl', () {
    test('带上客户端、回调、state 与 PKCE 参数', () {
      final oauth = UserCenterOAuth(clientId: 'app_course');
      final pkce = PkcePair.fromVerifier(
        'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk',
      );
      final uri = oauth.buildAuthorizeUrl(
        redirectUri: Uri.parse('https://course.njust.store/auth/callback'),
        state: 'state-123',
        pkce: pkce,
      );

      expect(uri.host, 'auth2.njust.store');
      expect(uri.path, '/login/oauth/authorize');
      final query = uri.queryParameters;
      expect(query['client_id'], 'app_course');
      expect(query['response_type'], 'code');
      expect(
        query['redirect_uri'],
        'https://course.njust.store/auth/callback',
      );
      expect(query['state'], 'state-123');
      expect(query['code_challenge'], pkce.challenge);
      expect(query['code_challenge_method'], 'S256');
      expect(query['scope'], 'openid profile email');
    });
  });

  group('exchangeCode', () {
    test('用表单提交授权码与 verifier，并解析令牌', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'access_token': 'at-1',
            'id_token': 'header.payload.signature',
            'refresh_token': 'rt-1',
            'token_type': 'Bearer',
            'expires_in': 7200,
          }),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final oauth = UserCenterOAuth(clientId: 'app_course', client: client);
      final token = await oauth.exchangeCode(
        code: 'the-code',
        redirectUri: Uri.parse('https://course.njust.store/auth/callback'),
        codeVerifier: 'the-verifier',
      );

      expect(captured.method, 'POST');
      expect(captured.url.path, '/api/login/oauth/access_token');
      expect(
        captured.headers['content-type'],
        contains('application/x-www-form-urlencoded'),
      );
      final form = Uri.splitQueryString(captured.body);
      expect(form['grant_type'], 'authorization_code');
      expect(form['client_id'], 'app_course');
      expect(form['code'], 'the-code');
      expect(form['code_verifier'], 'the-verifier');
      expect(
        form['redirect_uri'],
        'https://course.njust.store/auth/callback',
      );
      expect(form.containsKey('client_secret'), isFalse);

      expect(token.accessToken, 'at-1');
      expect(token.refreshToken, 'rt-1');
      expect(token.expiresIn, 7200);
      expect(token.claimSource, 'header.payload.signature');
    });

    test('没有 id_token 时退回 access_token 作为载荷来源', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{'access_token': 'at-2'}),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
      final token = await UserCenterOAuth(
        clientId: 'app_course',
        client: client,
      ).exchangeCode(
        code: 'c',
        redirectUri: Uri.parse('https://course.njust.store/cb'),
        codeVerifier: 'v',
      );
      expect(token.claimSource, 'at-2');
      expect(token.refreshToken, isNull);
    });

    test('错误响应转成 UserCenterAuthException 并保留原因', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'error': 'invalid_grant',
            'error_description': '授权码已失效',
          }),
          400,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      expect(
        () => UserCenterOAuth(clientId: 'app_course', client: client)
            .exchangeCode(
              code: 'c',
              redirectUri: Uri.parse('https://course.njust.store/cb'),
              codeVerifier: 'v',
            ),
        throwsA(
          isA<UserCenterAuthException>()
              .having((e) => e.code, 'code', 'invalid_grant')
              .having((e) => e.message, 'message', '授权码已失效'),
        ),
      );
    });

    test('200 但缺少 access_token 视为失败', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{'token_type': 'Bearer'}),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      expect(
        () => UserCenterOAuth(clientId: 'app_course', client: client)
            .exchangeCode(
              code: 'c',
              redirectUri: Uri.parse('https://course.njust.store/cb'),
              codeVerifier: 'v',
            ),
        throwsA(isA<UserCenterAuthException>()),
      );
    });
  });

  test('refresh 用 refresh_token 授权类型', () async {
    late Map<String, String> form;
    final client = MockClient((request) async {
      form = Uri.splitQueryString(request.body);
      return http.Response(
        jsonEncode(<String, dynamic>{'access_token': 'at-3', 'expires_in': '60'}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });

    final token = await UserCenterOAuth(
      clientId: 'app_course',
      client: client,
    ).refresh('rt-3');

    expect(form['grant_type'], 'refresh_token');
    expect(form['refresh_token'], 'rt-3');
    expect(token.accessToken, 'at-3');
    expect(token.expiresIn, 60);
  });
}
