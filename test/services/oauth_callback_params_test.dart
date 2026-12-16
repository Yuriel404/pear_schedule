import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/account_center_endpoints.dart';
import 'package:njust_schedule/services/oauth_callback_params.dart';

void main() {
  group('parseOAuthCallback', () {
    test('取到 code 与 state', () {
      final params = parseOAuthCallback(<String, String>{
        'code': 'abc',
        'state': 'xyz',
      });
      expect(params, isNotNull);
      expect(params!.code, 'abc');
      expect(params.state, 'xyz');
      expect(params.error, '');
      expect(params.canExchange, isTrue);
    });

    test('普通查询串不当作回调，返回 null', () {
      expect(parseOAuthCallback(<String, String>{}), isNull);
      expect(parseOAuthCallback(<String, String>{'utm_source': 'x'}), isNull);
    });

    test('只有 error 也算回调：用户取消了授权', () {
      final params = parseOAuthCallback(<String, String>{
        'error': 'access_denied',
        'state': 'xyz',
      });
      expect(params, isNotNull);
      expect(params!.error, 'access_denied');
      expect(params.code, '');
      expect(params.canExchange, isFalse);
    });

    test('有 code 但缺 state 时不能换票', () {
      final params = parseOAuthCallback(<String, String>{'code': 'abc'});
      expect(params!.canExchange, isFalse);
    });

    test('空字符串按缺省处理', () {
      final params = parseOAuthCallback(<String, String>{
        'code': '  ',
        'state': '',
        'error': '',
      });
      expect(params, isNull);
    });
  });

  group('cleanCallbackUrl', () {
    test('抹掉授权相关参数，保留其余参数', () {
      final cleaned = cleanCallbackUrl(
        Uri.parse('https://course.njust.store/?code=abc&state=xyz&lang=zh'),
      );
      expect(cleaned.toString(), 'https://course.njust.store/?lang=zh');
      expect(cleaned.queryParameters.containsKey('code'), isFalse);
      expect(cleaned.queryParameters.containsKey('state'), isFalse);
    });

    test('没有剩余参数时退回不带查询串的地址', () {
      final cleaned = cleanCallbackUrl(
        Uri.parse('https://course.njust.store/?code=abc&state=xyz'),
      );
      expect(cleaned.toString(), 'https://course.njust.store/');
      expect(cleaned.hasQuery, isFalse);
    });

    test('错误响应里的三个字段同样要抹掉', () {
      final cleaned = cleanCallbackUrl(
        Uri.parse(
          'https://course.njust.store/?error=access_denied'
          '&error_description=denied&session_state=s1',
        ),
      );
      expect(cleaned.toString(), 'https://course.njust.store/');
    });

    test('本来没有查询串时保持原样', () {
      final cleaned = cleanCallbackUrl(
        Uri.parse('https://course.njust.store/'),
      );
      expect(cleaned.toString(), 'https://course.njust.store/');
    });
  });

  group('AccountCenterEndpoints', () {
    test('Web 回调地址用根路径，避免静态托管访问子路径 404', () {
      expect(AccountCenterEndpoints.webRedirectUri, 'https://course.njust.store/');
      final uri = Uri.parse(AccountCenterEndpoints.webRedirectUri);
      expect(uri.path, '/');
    });

    test('原生回调沿应用既有的 likecheng://oauth/<provider> 约定', () {
      final uri = Uri.parse(AccountCenterEndpoints.nativeRedirectUri);
      expect(uri.scheme, 'likecheng');
      expect(uri.host, 'oauth');
      expect(uri.path, '/account');
    });

    test('单元测试环境按原生平台取回调地址', () {
      expect(
        AccountCenterEndpoints.redirectUri.toString(),
        AccountCenterEndpoints.nativeRedirectUri,
      );
    });
  });
}
