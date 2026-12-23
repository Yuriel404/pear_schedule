import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/njust_session.dart';

/// 这组用例守的是同一件事：**免密接管一份现成登录态之前，必须先确认它是谁的**；
/// 另外确保「交给哪个门户」只由学号决定，不会把研究生推进本科教务的 SSO。
///
/// 现实成因（Web）：代理侧 CookieJar 按浏览器会话分配，CAS 的 TGC 比教务的
/// JSESSIONID 活得久得多。于是会出现两种相反的表现——
///   * 自己的登录态还活着、教务会话先过期：取登录页被 CAS 直接 302 到办事大厅，
///     过去报「登录页解析失败」，静默重登终止，课表 / 考试 / 成绩全变未登录；
///   * 别人的登录态还活着（共用电脑）：不校验归属就直接接管，等于把别人的课表
///     当成自己的。
///
/// 正确行为：身份相同就免密换票；身份不同先丢掉代理侧会话再重走表单；身份读不
/// 出来则宁可多走一次完整登录。
void main() {
  group('免密接管登录态前的归属校验', () {
    test('CAS 里已登录同一账号：跳过密码直接换票，不再报登录页解析失败', () async {
      final world = _FakeWorld(casUser: '923106001');
      final service = _serviceWith(world);

      final ok = await service.login(
        username: '923106001',
        password: 'secret',
        isGraduateAccount: false,
      );

      expect(ok, isTrue);
      // 关键：全程没有提交过密码表单。
      expect(world.log.where((line) => line.startsWith('POST')), isEmpty);
      // 而是拿 CAS 已经签好的 ticket 一路走到本科教务。
      expect(world.log, contains('GET $_ehallAfterTicket'));
      expect(world.log, contains('GET $_ssoMainUrl'));
    });

    test('代理侧会话属于别的账号：不复用，改走账号密码登录', () async {
      final world = _FakeWorld(casUser: '923106001', portalSessionAlive: true);
      // 归属不符时服务层会请求复位代理会话，之后 CAS 不再认这个会话。
      world.onIdentityProbed = () => world.casLoginAlive = false;
      final service = _serviceWith(world);

      final ok = await service.login(
        username: '923106002',
        password: 'secret',
        isGraduateAccount: false,
      );

      expect(ok, isTrue);
      // 明明代理侧教务会话还活着，也必须重新提交表单，不能顺手接管。
      expect(world.log, contains('GET $_courseUrl'));
      expect(world.log, contains('POST $_idsLoginUrl'));
    });

    test('CAS 里登录着别的账号且教务会话已过期：复位后重走表单登录', () async {
      final world = _FakeWorld(casUser: '923106001');
      world.onIdentityProbed = () => world.casLoginAlive = false;
      final service = _serviceWith(world);

      final ok = await service.login(
        username: '923106002',
        password: 'secret',
        isGraduateAccount: false,
      );

      expect(ok, isTrue);
      // 先撞上「登录页没有表单」，复位后用干净的会话重新走了一遍表单登录。
      expect(world.log, contains('POST $_idsLoginUrl'));
      expect(world.log, contains('GET $_ssoMainUrl'));
    });

    test('研究生的免密换票走研究生门户，绝不碰本科 indexsso.jsp', () async {
      // 非 9 开头 → 研究生（见 AccountType.fromStudentId）。
      final world = _FakeWorld(casUser: '20220701001');
      final service = _serviceWith(world);

      final ok = await service.login(
        username: '20220701001',
        password: 'secret',
        isGraduateAccount: true,
      );

      expect(ok, isTrue);
      expect(
        world.log.where((line) => line.contains(_ssoEntryUrl)),
        isEmpty,
        reason: '本科 SSO 入口只属于本科生',
      );
      expect(
        world.log.where((line) => line.contains(_graduateServiceShowPrefix)),
        isNotEmpty,
      );
      expect(
        world.log.where((line) => line.contains(_graduateLeftMenuPrefix)),
        isNotEmpty,
      );
    });

    test('调用方把研究生号当成本科传入：仍按学号走研究生门户', () async {
      final world = _FakeWorld(casUser: '20220701001');
      final service = _serviceWith(world);

      final ok = await service.login(
        username: '20220701001',
        password: 'secret',
        isGraduateAccount: false,
      );

      expect(ok, isTrue);
      expect(world.log.where((line) => line.contains(_ssoEntryUrl)), isEmpty);
    });

    test('完整课程大纲通过 WebVPN 课程总库读取，不碰 2018 页面', () async {
      final world = _FakeWorld(casUser: '923106001');
      final service = _serviceWith(world);
      final loggedIn = await service.login(
        username: '923106001',
        password: 'secret',
        isGraduateAccount: false,
      );
      expect(loggedIn, isTrue);
      world.log.clear();

      final html = await service.fetchOfficialCourseOutlineHtml(
        '572BF3AE025044A7BDD7AF953460102C',
      );

      expect(html, contains('课程大纲查看'));
      expect(world.log, contains('GET $_webVpnLoginUrl'));
      expect(world.log, contains('GET $_webVpnCatalogUrl'));
      expect(world.log, contains('GET $_webVpnOutlineUrl'));
      expect(
        world.log.where((line) => line.contains('kcdg_View.jsp')),
        isEmpty,
      );
    });
  });
}

NjustJwcService _serviceWith(_FakeWorld world) =>
    NjustJwcService(sessionFactory: () => _FakeSession(world));

/// 模拟「浏览器 → 代理 → 学校」这一整条链路上与本次修复相关的状态。
///
/// [casLoginAlive] 对应代理侧 CookieJar 里的 CAS 登录态（跨 [NjustSession] 存活，
/// 只有复位才会消失）；[portalSessionAlive] 对应教务的 JSESSIONID。
class _FakeWorld {
  _FakeWorld({required this.casUser, this.portalSessionAlive = false});

  final String casUser;
  bool casLoginAlive = true;
  bool portalSessionAlive;

  /// 读到 CAS 身份之后的回调：用来模拟「服务层请求复位，Cookie 被清空」。
  void Function()? onIdentityProbed;

  final List<String> log = [];

  http.Response handle(String method, Uri uri, bool followRedirects) {
    final url = uri.toString();

    if (url == _idsLoginUrl) {
      if (method == 'POST') {
        // 表单提交成功后 CAS 回 302，携带 ticket。
        return _redirect(_ehallAfterTicket);
      }
      if (!casLoginAlive) {
        return _html(_loginFormBody);
      }
      // 已登录：跟随跳转时落到办事大厅的前端外壳，不跟随则直接看到 302。
      return followRedirects
          ? _html(_portalSpaBody)
          : _redirect(_ehallAfterTicket);
    }
    if (url.startsWith(_serviceValidatePrefix)) {
      final response = _xml(
        '<cas:serviceResponse><cas:authenticationSuccess>'
        '<cas:user>$casUser</cas:user>'
        '</cas:authenticationSuccess></cas:serviceResponse>',
      );
      onIdentityProbed?.call();
      return response;
    }
    if (url.startsWith(_checkCaptchaPrefix)) {
      return _json('{"isNeed":false}');
    }
    if (url == _courseUrl) {
      return _html(_scheduleBody);
    }
    if (url == _ehallAfterTicket) {
      return _html(_portalSpaBody);
    }
    if (url == _ssoEntryUrl) {
      return _redirect(_ssoMainUrl);
    }
    if (url == _ssoMainUrl) {
      return _html(_ssoMainBody);
    }
    // 研究生门户：先换 serviceUrl，再进站，最后读左侧菜单。
    if (url.startsWith(_graduateServiceShowPrefix)) {
      return _json(
        '{"data":{"grantData":[{"serviceUrl":"$_graduateSsoUrl"}]}}',
      );
    }
    if (url == _graduateSsoUrl) {
      return _html('<html><body>研究生系统</body></html>');
    }
    if (url.startsWith(_graduateLeftMenuPrefix)) {
      return _html(_graduateMenuBody);
    }
    if (url == _webVpnLoginUrl) {
      return _html('<html><body>资源访问控制系统</body></html>');
    }
    if (url == _webVpnSsoUrl) {
      return _html(_ssoMainBody);
    }
    if (url == _webVpnCatalogUrl) {
      return _html(
        '<html><body>课程总库'
        '<iframe id="llsykb_find" src="$_webVpnLogonUrl"></iframe>'
        '</body></html>',
      );
    }
    if (url == _webVpnLogonUrl) {
      return _html('<html><body>课程总库列表</body></html>');
    }
    if (url == _webVpnOutlineUrl) {
      return _html(
        '<html><body>课程大纲查看'
        '<input name="kcbh" value="161803E1">'
        '<input name="kcmc" value="软技能 I">'
        '</body></html>',
      );
    }
    log.add('UNEXPECTED $method $url');
    return _html('<html><body>unexpected</body></html>');
  }
}

const _idsLoginUrl =
    'https://ids.njust.edu.cn/authserver/login'
    '?service=https%3A%2F%2Fehall2.njust.edu.cn%2Flogin';
const _serviceValidatePrefix =
    'https://ids.njust.edu.cn/authserver/serviceValidate';
const _checkCaptchaPrefix =
    'https://ids.njust.edu.cn/authserver/checkNeedCaptcha.htl';
const _courseUrl =
    'https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do'
    '?Ves632DSdyV=NEW_XSD_PYGL';
const _ssoEntryUrl = 'https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp';
const _ssoMainUrl = 'https://bkjw.njust.edu.cn/njlgdx/framework/main.jsp';
const _ehallAfterTicket = 'https://ehall2.njust.edu.cn/login?ticket=ST-1';
const _graduateServiceShowPrefix =
    'https://ehall2.njust.edu.cn/serviceShow'
    '?isMobile=0&serviceId=854314156332171264';
const _graduateSsoUrl = 'https://yjs.njust.edu.cn/Gstudent/sso.jsp';
const _graduateLeftMenuPrefix =
    'https://yjs.njust.edu.cn/Gstudent/leftmenu.aspx';
const _webVpnLoginUrl = 'https://webvpn.njust.edu.cn/login';
const _webVpnSsoUrl =
    'https://webvpn.njust.edu.cn/https/'
    '77726476706e69737468656265737421'
    'f2fc4b8b693e62456d1cc7a99c406d361c/njlgdx/indexsso.jsp';
const _webVpnCatalogUrl =
    'https://webvpn.njust.edu.cn/https/'
    '77726476706e69737468656265737421'
    'f2fc4b8b693e62456d1cc7a99c406d361c/njlgdx/pyfa/kcdgxz';
const _webVpnLogonUrl =
    'https://webvpn.njust.edu.cn/http-8080/'
    '77726476706e69737468656265737421'
    'a2a713d27661311e2659c7fdc907'
    '//Logon.do?method=toFinGlKbCx&accountType=2'
    '&xsid=859168B5AB6E42F4AB232863F1BDFE5B'
    '&sing=8d636276c64480d086554516c1cc05dc';
const _webVpnOutlineUrl =
    'https://webvpn.njust.edu.cn/http-8080/'
    '77726476706e69737468656265737421'
    'a2a713d27661311e2659c7fdc907/kcxxAction.do'
    '?method=kcdgView'
    '&jx02id=572BF3AE025044A7BDD7AF953460102C'
    '&isentering\$00';

/// 研究生系统左侧菜单：服务层按 `var nodesN = [{name, url}]` 取入口。
const _graduateMenuBody = '''
<script>
var nodes1 = [
  { name: '学期课表信息查询', url: 'xscx/kbcx.aspx' },
  { name: '课程成绩信息查询', url: 'xscx/cjcx.aspx' }
];
</script>
''';

/// 办事大厅的前端外壳：CAS 已登录时拿到的就是它，没有登录表单。
const _portalSpaBody =
    '<!DOCTYPE html><html><head><title></title></head><body>'
    "<noscript>网上办事服务大厅 doesn't work properly without JavaScript</noscript>"
    '<div id="app"></div></body></html>';

/// 正常的统一身份认证登录页（含 execution 与 16 位 pwdEncryptSalt）。
const _loginFormBody =
    '<html><body>'
    '<form method="post" id="pwdFromId" action="/authserver/login">'
    '<input type="hidden" id="pwdEncryptSalt" value="SFb0lJ4HKbnm9103"/>'
    '<input type="hidden" id="execution" name="execution" value="e1s1"/>'
    '<input id="username" name="username" value=""/>'
    '</form></body></html>';

const _scheduleBody = '<html><body><table id="kbtable"></table></body></html>';

const _ssoMainBody =
    '<html><body><span id="Top1_divLoginName">张三(923106001)</span></body></html>';

http.Response _html(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'text/html;charset=UTF-8'},
);

http.Response _xml(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'text/xml;charset=UTF-8'},
);

http.Response _json(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'application/json;charset=UTF-8'},
);

http.Response _redirect(String location) =>
    http.Response.bytes(const [], 302, headers: {'location': location});

class _FakeSession extends NjustSession {
  _FakeSession(this.world) : super(client: HttpClient());

  final _FakeWorld world;

  @override
  bool get hasActiveLogin => world.portalSessionAlive;

  @override
  Future<bool> probeExistingLogin() async => world.portalSessionAlive;

  @override
  Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    Duration? timeout,
    bool bypassChannel = false,
  }) async {
    world.log.add('GET $uri');
    return world.handle('GET', uri, followRedirects);
  }

  @override
  Future<http.Response> postForm(
    Uri uri, {
    Map<String, String> headers = const {},
    Map<String, String> fields = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
  }) async {
    world.log.add('POST $uri');
    return world.handle('POST', uri, followRedirects);
  }

  @override
  List<String> cookieNamesFor(Uri uri) => const [];

  @override
  void close({bool force = false}) {}
}
