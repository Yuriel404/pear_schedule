import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/ids_single_session.dart';
import 'package:njust_schedule/services/ids_single_session_hint.dart';

const _kickoutHtml = '''
<!DOCTYPE html>
<html>
<head><title>统一身份认证</title></head>
<body id="bg">
  <h3 class="kick-out-title"><span>单处登录提示</span></h3>
  <p class="tip-desc1">当前存在其他用户使用同一账号登录，是否注销其他使用同一账号的用户。</p>
  <form method="post" id="continue">
    <input type="hidden" name="execution" value="e1s2"/>
    <input type="hidden" name="_eventId" value="continue"/>
  </form>
  <form method="post" id="cancel">
    <input type="hidden" name="execution" value="e1s2"/>
    <input type="hidden" name="_eventId" value="cancel"/>
  </form>
</body>
</html>
''';

const _normalLoginHtml = '''
<html><body>
  <form method="post" id="pwdFromId" action="/authserver/login">
    <input type="hidden" name="execution" value="e1s1"/>
    <input type="hidden" name="_eventId" value="submit"/>
    <input id="username" name="username" value=""/>
  </form>
</body></html>
''';

void main() {
  group('parseIdsSingleSessionForm', () {
    test('解析「踢出以上会话并继续登录」表单', () {
      final form = parseIdsSingleSessionForm(_kickoutHtml);
      expect(form, isNotNull);
      expect(form!.action, isEmpty);
      expect(form.fields['execution'], 'e1s2');
      expect(form.fields['_eventId'], 'continue');
    });

    test('保留 action 与表单里的其它隐藏字段', () {
      const html = '''
<form method="post" action="/authserver/login?service=x" id="continue">
  <input type="hidden" name="execution" value="e9s1"/>
  <input type="hidden" name="lt" value="LT-1"/>
  <input type="hidden" name="_eventId" value="continue"/>
</form>
''';
      final form = parseIdsSingleSessionForm(html);
      expect(form, isNotNull);
      expect(form!.action, '/authserver/login?service=x');
      expect(form.fields['execution'], 'e9s1');
      expect(form.fields['lt'], 'LT-1');
      expect(form.fields['_eventId'], 'continue');
    });

    test('普通登录页（只有 submit）不误判', () {
      expect(parseIdsSingleSessionForm(_normalLoginHtml), isNull);
      expect(isIdsSingleSessionPage(_normalLoginHtml), isFalse);
    });

    test('只有 cancel 表单也不当成继续登录', () {
      const html = '''
<form method="post" id="cancel">
  <input type="hidden" name="execution" value="e1s2"/>
  <input type="hidden" name="_eventId" value="cancel"/>
</form>
''';
      expect(parseIdsSingleSessionForm(html), isNull);
      expect(isIdsSingleSessionPage(html), isFalse);
    });

    test('页面标题还在但表单结构变了：不能解析，但仍能识别为单处登录页', () {
      const html = '<html><body><h3>单处登录提示</h3><p>页面改版了</p></body></html>';
      expect(parseIdsSingleSessionForm(html), isNull);
      expect(isIdsSingleSessionPage(html), isTrue);
    });

    test('空正文不抛异常', () {
      expect(parseIdsSingleSessionForm(''), isNull);
      expect(parseIdsSingleSessionForm('   '), isNull);
      expect(isIdsSingleSessionPage(''), isFalse);
    });

    test('解析提示正文与活跃会话表格（含完整浏览器 UA）', () {
      const html = '''
<html><body>
  <p class="tip-desc1">当前存在其他用户使用同一账号登录，是否注销其他使用同一账号的用户。</p>
  <table class="kick_table new-table-kick">
    <thead><tr><th>IP地址</th><th>浏览器</th><th>登录时间</th><th>认证类型</th></tr></thead>
    <thead><tr>
      <td>110.252.34.98</td>
      <td title="Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/146.0.0.0">Mozilla/5.0 (Windows N...</td>
      <td>2026-10-22 03:04:33</td>
      <td>账号密码登录</td>
    </tr></thead>
  </table>
  <form method="post" id="continue">
    <input type="hidden" name="execution" value="e1s2"/>
    <input type="hidden" name="_eventId" value="continue"/>
  </form>
</body></html>
''';
      final form = parseIdsSingleSessionForm(html);
      expect(form, isNotNull);
      expect(form!.description, contains('当前存在其他用户使用同一账号登录'));
      expect(form.sessions, hasLength(1));
      final session = form.sessions.single;
      expect(session.ip, '110.252.34.98');
      expect(session.browser, startsWith('Mozilla/5.0 (Windows NT 10.0'));
      expect(session.loginTime, '2026-10-22 03:04:33');
      expect(session.authType, '账号密码登录');
    });
  });

  group('IdsSingleSessionHint', () {
    test('文案说明功能、影响与两个选项', () {
      expect(IdsSingleSessionHint.title, '单处登录提示');
      expect(IdsSingleSessionHint.introLead, contains('同一账号仅允许一个活跃登录会话'));
      // 两件事都要说清：其他设备的 IDS 登录失效、梨课程的登录失效。
      expect(
        IdsSingleSessionHint.introEmphasis,
        contains('其他设备的统一身份认证登录失效'),
      );
      expect(IdsSingleSessionHint.introEmphasis, contains('梨课程的登录失效'));
      expect(IdsSingleSessionHint.introEmphasis, contains('还可能影响自动登录功能'));
      expect(
        IdsSingleSessionHint.activeSessionsTitle,
        contains('继续登录将退出以下设备'),
      );
      expect(IdsSingleSessionHint.continueAction, '踢出并继续登录');
      expect(IdsSingleSessionHint.closeAction, contains('关闭单处登录'));
    });

    test('偏好设置地址指向 IDS 个人中心', () {
      expect(
        IdsSingleSessionHint.preferencesUrl,
        'https://ids.njust.edu.cn/personalInfo/personalMobile/index.html'
        '#/otherSetting',
      );
    });
  });
}
