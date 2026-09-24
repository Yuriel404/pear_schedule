import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic/redactor.dart';

void main() {
  group('凭证类：必须整值删除，不能只隐藏后五位', () {
    test('Authorization 整值删除', () {
      expect(
        redactHeaderValue('Authorization', 'Bearer abcdef1234567890'),
        kRedacted,
      );
    });

    test('Cookie 各条的值整值删除，只留 sha256 指纹', () {
      const raw = 'JSESSIONID=ABC123456789XYZ; theme=dark';
      final masked = redactCookieHeader(raw);
      expect(masked, contains('[sha256:'));
      expect(masked, isNot(contains('ABC123456789XYZ')));
      expect(masked, isNot(contains('dark')));
      // 键名保留，便于判断"是哪个 cookie 变了"
      expect(masked, contains('JSESSIONID='));
    });

    test('Set-Cookie 只脱第一段，Path / HttpOnly 等属性保留', () {
      const raw = 'JSESSIONID=ABC123456789XYZ; Path=/; HttpOnly; SameSite=Lax';
      final masked = redactCookieHeader(raw, onlyFirstPair: true);
      expect(masked, isNot(contains('ABC123456789XYZ')));
      expect(masked, contains('Path=/'));
      expect(masked, contains('HttpOnly'));
      expect(masked, contains('SameSite=Lax'));
    });

    test('过短的 Cookie 值直接整值删除', () {
      final masked = redactCookieValue('abc');
      expect(masked, startsWith(kRedacted));
      expect(masked, isNot(contains('abc')));
    });
  });

  group('个人信息：学号与姓名打码', () {
    test('学号保留前 7 位、隐藏后 5 位', () {
      expect(redactStudentId('202312345678'), '2023123*****');
    });

    test('姓名只保留第一位', () {
      expect(redactPersonName('张三'), '张*');
      expect(redactPersonName('欧阳娜娜'), '欧***');
    });

    test('正文里的学号会被兜底规则打码', () {
      expect(redactText('学生 922110800724 的课表'), '学生 9221108***** 的课表');
    });
  });

  group('URL 与表单体', () {
    test('query 中的 ticket 被脱敏，非敏感参数保留', () {
      final masked = redactUrl(
        'https://ids.njust.edu.cn/authserver/login?service=ehall&ticket=ST-123456',
      );
      expect(masked, contains('redacted'));
      expect(masked, isNot(contains('ST-123456')));
      // service 只是回调地址，保留以便定位登录问题
      expect(masked, contains('service=ehall'));
    });

    test('表单体只脱敏感键', () {
      expect(
        redactFormBody('username=202312345678&password=secret123&yzm=AB12'),
        'username=202312345678&password=$kRedacted&yzm=$kRedacted',
      );
    });
  });

  group('文本兜底：JSON / 混合内容', () {
    test('JSON 里的密码被替换且形状不变', () {
      expect(
        redactText('{"username":"202312345678","password":"secret123"}'),
        '{"username":"2023123*****","password":"$kRedacted"}',
      );
    });
  });

  group('HTML 表单取值', () {
    test('敏感字段的 value 被打掉，非敏感字段保留', () {
      const html =
          '<input name="password" value="secret123">'
          '<input name="xnxqid" value="2024-2025-2">';
      final redacted = redactHtml(html);
      expect(redacted, isNot(contains('secret123')));
      // 非敏感取值必须保留：排查"页面是否改版"时要看隐藏字段与下拉框的取值
      expect(redacted, contains('2024-2025-2'));
    });

    test('属性顺序反过来也能脱', () {
      expect(
        redactHtml('<input value="secret123" name="password">'),
        isNot(contains('secret123')),
      );
    });

    test('单引号属性也能脱，且引号风格不变', () {
      final redacted = redactHtml("<input name='password' value='secret123'>");
      expect(redacted, isNot(contains('secret123')));
      expect(redacted, contains("value='<redacted>'"));
    });

    test('大小写不敏感', () {
      expect(
        redactHtml('<INPUT NAME="PASSWORD" VALUE="secret123">'),
        isNot(contains('secret123')),
      );
    });
  });

  group('导出前自检', () {
    test('未脱敏内容会被判定为存在泄漏', () {
      expect(hasCredentialLeak('{"password":"secret123"}'), isTrue);
      expect(hasCredentialLeak('JSESSIONID=ABC123456789'), isTrue);
    });

    test('已脱敏内容不被误判', () {
      expect(hasCredentialLeak('{"password":"<redacted>"}'), isFalse);
      expect(hasCredentialLeak('password=<redacted>'), isFalse);
    });

    test('password_present 这类标记不会被误判', () {
      expect(hasCredentialLeak('password_present=true'), isFalse);
    });

    test('整条脱敏流水线跑完后不再有泄漏', () {
      final headers = redactHeaders({
        'Cookie': 'JSESSIONID=ABC123456789',
        'Authorization': 'Bearer abcdef1234567890',
      });
      final url = redactUrl(
        'https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do?token=tok_123456',
      );
      final body = redactFormBody('password=secret123&other=1');
      final text = redactText('登录用户 922110800724，{"session":"sess_987654"}');
      final joined = [headers.toString(), url, body, text].join('\n');
      expect(hasCredentialLeak(joined), isFalse);
      expect(joined, isNot(contains('secret123')));
      expect(joined, isNot(contains('ABC123456789')));
    });
  });
}
