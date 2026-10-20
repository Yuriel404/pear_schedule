import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/web_proxy_failure_hint.dart';

void main() {
  group('代理出口被学校拦截', () {
    test('带 IP / 冻结 / 屏蔽 等字样时判定为 blocked', () {
      expect(
        WebProxyFailureHint.classify('您的IP已被冻结，请联系管理员'),
        WebProxyFailureKind.blocked,
      );
      expect(
        WebProxyFailureHint.classify('访问被屏蔽'),
        WebProxyFailureKind.blocked,
      );
      expect(
        WebProxyFailureHint.classify('该IP禁止访问本系统'),
        WebProxyFailureKind.blocked,
      );
    });

    test('IP 关键字区分大小写：不误伤 script 这类前端报错', () {
      // `script` 里含小写子串 `ip`，若按不区分大小写匹配就会误判成「被拦截」。
      expect(
        WebProxyFailureHint.classify('Uncaught script error'),
        WebProxyFailureKind.none,
      );
      expect(
        WebProxyFailureHint.classify('description 字段缺失'),
        WebProxyFailureKind.none,
      );
    });
  });

  group('代理不可达 / 服务端报错', () {
    test('我们自己的兜底文案与代理错误文案都归入 unreachable', () {
      expect(
        WebProxyFailureHint.classify('网页代理请求失败'),
        WebProxyFailureKind.unreachable,
      );
      expect(
        WebProxyFailureHint.classify('上游代理请求失败'),
        WebProxyFailureKind.unreachable,
      );
      expect(
        WebProxyFailureHint.classify('代理会话初始化失败'),
        WebProxyFailureKind.unreachable,
      );
    });
  });

  group('页面解析失败', () {
    test('解析类文案归入 parseFailed', () {
      expect(
        WebProxyFailureHint.classify('统一身份认证登录页解析失败'),
        WebProxyFailureKind.parseFailed,
      );
    });
  });

  group('响应正文是学校拦截页', () {
    test('带 IP 冻结字样的页面给出明确结论，且会被判定为 blocked', () {
      final message = WebProxyFailureHint.describeBlockedBody(
        '<html><body><h1>IP 被冻结</h1><p>请联系管理员</p></body></html>',
      );
      expect(message, isNotNull);
      expect(message, contains('冻结'));
      expect(
        WebProxyFailureHint.classify(message),
        WebProxyFailureKind.blocked,
      );
    });

    test('其它拦截文案也能识别', () {
      for (final body in [
        '您的IP已被冻结，请联系管理员',
        '访问被限制',
        '该 IP 禁止访问本系统',
        '账号访问异常：封禁',
      ]) {
        expect(
          WebProxyFailureHint.describeBlockedBody(body),
          isNotNull,
          reason: body,
        );
      }
    });

    test('普通登录页与空正文不误判', () {
      const loginPage =
          '<html><body><input name="execution" />'
          '<input id="pwdEncryptSalt" /><script>var ip = "1.2.3.4";</script>'
          '</body></html>';
      expect(WebProxyFailureHint.describeBlockedBody(loginPage), isNull);
      expect(WebProxyFailureHint.describeBlockedBody(null), isNull);
      expect(WebProxyFailureHint.describeBlockedBody('   '), isNull);
    });
  });

  group('不属于代理问题', () {
    test('账号密码类错误不应被当作代理故障', () {
      expect(
        WebProxyFailureHint.classify('用户名或密码错误'),
        WebProxyFailureKind.none,
      );
      expect(
        WebProxyFailureHint.classify('当前未登录，请重新登录'),
        WebProxyFailureKind.none,
      );
    });

    test('空错误返回 none', () {
      expect(WebProxyFailureHint.classify(null), WebProxyFailureKind.none);
      expect(WebProxyFailureHint.classify('   '), WebProxyFailureKind.none);
    });
  });

  test('每一类失败都有面向用户的文案，none 为空', () {
    expect(
      WebProxyFailureHint.message(WebProxyFailureKind.blocked),
      isNotEmpty,
    );
    expect(
      WebProxyFailureHint.message(WebProxyFailureKind.unreachable),
      isNotEmpty,
    );
    expect(
      WebProxyFailureHint.message(WebProxyFailureKind.parseFailed),
      isNotEmpty,
    );
    expect(WebProxyFailureHint.message(WebProxyFailureKind.none), isEmpty);
  });
}
