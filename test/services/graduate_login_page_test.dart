import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/graduate_login_page.dart';

/// 研究生系统登录页判定：只验证正文标记，不发请求。
void main() {
  group('GraduateLoginPage.matches', () {
    test('ReLogin.aspx 重登录页判定为登录页', () {
      // 实测正文：表单 action 带 ReturnUrl，跳转目标就是重登录页。
      const body =
          '<form name="Form1" method="post" '
          'action="https://yjs.njust.edu.cn/gstudent/ReLogin.aspx'
          '?ReturnUrl=%2fGstudent%2fCourse%2fStuCourseQuery.aspx">';
      expect(GraduateLoginPage.matches(body), isTrue);
    });

    test('带验证码的密码框判定为登录页', () {
      const body =
          '<input name="ctl00\$contentParent\$PassWord" type="password" '
          'id="ctl00_contentParent_PassWord" />'
          '<img src="/Public/ValidateCode.aspx?image=1996528299" />';
      expect(GraduateLoginPage.matches(body), isTrue);
    });

    test('课表页不判定为登录页', () {
      const body =
          '<table id="ctl00_contentParent_dgData">'
          '<tr><td>现代信号处理</td><td>1-16周</td></tr></table>';
      expect(GraduateLoginPage.matches(body), isFalse);
    });

    test('只有密码框、没有验证码时不判定为登录页', () {
      const body = '<input type="password" name="pwd" />';
      expect(GraduateLoginPage.matches(body), isFalse);
    });

    test('空正文不判定为登录页', () {
      expect(GraduateLoginPage.matches(null), isFalse);
      expect(GraduateLoginPage.matches(''), isFalse);
    });
  });
}
