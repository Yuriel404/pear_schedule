import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:njust_schedule/services/exam_info_service.dart';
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
  group('研究生考试安排与座位号', () {
    test('研究生门户考试页解析 + 按学号补座位号与原文链接', () async {
      final world = _FakeWorld(
        casUser: '20220701001',
        graduateMenuBody: _graduateExamMenuBody,
        graduateExamBody: _graduateExamBody,
      );
      final examInfo = _FakeExamInfoService([
        const ExamSeatHit(
          course: '高等工程数学Ⅰ',
          examDate: '2026-12-13',
          examStart: '08:25',
          location: '第 I 教学楼',
          roomNo: '第3考场',
          room: 'I-206',
          seat: '31',
          name: '张三',
          noticeId: 'notice-1',
          noticeUrl: 'https://gs.njust.edu.cn/notice/1',
          sourceUrl: 'https://gs.njust.edu.cn/notice/1/checkin.xlsx',
        ),
      ]);
      final service = _serviceWith(world, examInfo: examInfo);

      final loggedIn = await service.login(
        username: '20220701001',
        password: 'secret',
        isGraduateAccount: true,
      );
      expect(loggedIn, isTrue);

      final exams = await service.fetchExams(semesterName: '2026-2027秋学期');
      expect(exams, hasLength(1));
      final exam = exams.single;
      expect(exam.courseName, '高等工程数学I');
      expect(exam.examTime, '2026-12-13 08:25~10:25');
      expect(exam.examRoom, 'I-206');
      expect(exam.seatNumber, '31');
      expect(exam.noticeUrl, 'https://gs.njust.edu.cn/notice/1');
      expect(exam.sourceUrl, 'https://gs.njust.edu.cn/notice/1/checkin.xlsx');
      expect(examInfo.lastSid, '20220701001');
    });

    test('未配置座位查询密钥时考试列表照常返回，座位号为空', () async {
      final world = _FakeWorld(
        casUser: '20220701001',
        graduateMenuBody: _graduateExamMenuBody,
        graduateExamBody: _graduateExamBody,
      );
      final service = _serviceWith(world);

      expect(
        await service.login(
          username: '20220701001',
          password: 'secret',
          isGraduateAccount: true,
        ),
        isTrue,
      );
      final exams = await service.fetchExams(semesterName: '2026-2027秋学期');
      expect(exams, hasLength(1));
      expect(exams.single.seatNumber, isEmpty);
      expect(exams.single.examTime, '2026-12-13 08:25~10:25');
    });

    test('没有考试入口时返回空列表，不阻断登录与课表', () async {
      final world = _FakeWorld(
        casUser: '20220701001',
        graduateMenuBody: _graduateExamMenuBodyNoExam,
        graduateExamBody: _graduateExamBody,
      );
      final service = _serviceWith(world);

      expect(
        await service.login(
          username: '20220701001',
          password: 'secret',
          isGraduateAccount: true,
        ),
        isTrue,
      );
      expect(await service.fetchExams(semesterName: '2026-2027秋学期'), isEmpty);
      expect(
        world.log.where((line) => line.contains('CourseTestInfo.aspx')),
        isEmpty,
      );
    });

    test('菜单名变了时按页面路径找到考试入口', () async {
      final world = _FakeWorld(
        casUser: '20220701001',
        graduateMenuBody: _graduateExamMenuBodyByPath,
        graduateExamBody: _graduateExamBody,
      );
      final service = _serviceWith(world);

      expect(
        await service.login(
          username: '20220701001',
          password: 'secret',
          isGraduateAccount: true,
        ),
        isTrue,
      );
      final exams = await service.fetchExams(semesterName: '2026-2027秋学期');
      expect(exams, hasLength(1));
      expect(world.log, contains('GET $_graduateExamUrl'));
    });

    test('座位记录里有、门户没收录的考试（英语）会补进考试列表', () async {
      final world = _FakeWorld(
        casUser: '20220701001',
        graduateMenuBody: _graduateExamMenuBody,
        graduateExamBody: _graduateExamBody,
      );
      final examInfo = _FakeExamInfoService([
        const ExamSeatHit(
          course: '高等工程数学Ⅰ',
          examDate: '2026-12-13',
          examStart: '08:25',
          examEnd: '10:25',
          location: '第 I 教学楼',
          roomNo: '第3考场',
          room: 'I-206',
          seat: '31',
          name: '张三',
        ),
        const ExamSeatHit(
          course: '综合英语、进阶英语学术写作',
          examDate: '2026-12-27',
          examStart: '16:00',
          examEnd: '18:00',
          location: '第 I 教学楼、第 III 教学楼',
          roomNo: '第8考场',
          room: 'I-106',
          seat: '32',
          name: '张三',
          teacher: '陆娇萍',
          noticeUrl: 'https://gs.njust.edu.cn/notice/2',
          sourceUrl: 'https://gs.njust.edu.cn/notice/2/checkin.xlsx',
        ),
      ]);
      final service = _serviceWith(world, examInfo: examInfo);

      expect(
        await service.login(
          username: '20220701001',
          password: 'secret',
          isGraduateAccount: true,
        ),
        isTrue,
      );
      final exams = await service.fetchExams(semesterName: '2026-2027秋学期');
      expect(exams, hasLength(2));

      final math = exams.firstWhere((e) => e.courseName == '高等工程数学I');
      expect(math.seatNumber, '31');

      final english = exams.firstWhere((e) => e.courseName.contains('综合英语'));
      expect(english.semester, '2026-2027秋学期');
      expect(english.examTime, '2026-12-27 16:00~18:00');
      expect(english.examRoom, 'I-106');
      expect(english.seatNumber, '32');
      expect(english.noticeUrl, 'https://gs.njust.edu.cn/notice/2');
      expect(
        english.sourceUrl,
        'https://gs.njust.edu.cn/notice/2/checkin.xlsx',
      );
    });

    test('门户考试页为空时也会用座位记录生成考试条目', () async {
      final world = _FakeWorld(
        casUser: '20220701001',
        graduateMenuBody: _graduateExamMenuBody,
        graduateExamBody: _graduateEmptyExamBody,
      );
      final examInfo = _FakeExamInfoService([
        const ExamSeatHit(
          course: '综合英语、进阶英语学术写作',
          examDate: '2026-12-27',
          examStart: '16:00',
          examEnd: '18:00',
          location: '第 I 教学楼',
          roomNo: '第8考场',
          room: 'I-106',
          seat: '32',
          name: '张三',
        ),
      ]);
      final service = _serviceWith(world, examInfo: examInfo);

      expect(
        await service.login(
          username: '20220701001',
          password: 'secret',
          isGraduateAccount: true,
        ),
        isTrue,
      );
      final exams = await service.fetchExams(semesterName: '2026-2027秋学期');
      expect(exams, hasLength(1));
      expect(exams.single.courseName, '综合英语、进阶英语学术写作');
      expect(exams.single.examTime, '2026-12-27 16:00~18:00');
      expect(exams.single.examRoom, 'I-106');
      expect(exams.single.seatNumber, '32');
    });
  });
}

NjustJwcService _serviceWith(_FakeWorld world, {ExamInfoService? examInfo}) =>
    NjustJwcService(
      sessionFactory: () => _FakeSession(world),
      examInfoService: examInfo,
    );

/// 模拟「浏览器 → 代理 → 学校」这一整条链路上与本次修复相关的状态。
///
/// [casLoginAlive] 对应代理侧 CookieJar 里的 CAS 登录态（跨 [NjustSession] 存活，
/// 只有复位才会消失）；[portalSessionAlive] 对应教务的 JSESSIONID。
class _FakeWorld {
  _FakeWorld({
    required this.casUser,
    this.graduateMenuBody = _graduateMenuBody,
    this.graduateExamBody = _graduateExamBody,
  });

  final String casUser;
  final String graduateMenuBody;
  final String graduateExamBody;
  bool casLoginAlive = true;
  bool portalSessionAlive = false;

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
      return _html(graduateMenuBody);
    }
    if (url == _graduateExamUrl) {
      return _html(graduateExamBody);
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

const _graduateExamUrl =
    'https://yjs.njust.edu.cn/Gstudent/xscx/CourseTestInfo.aspx';

const _graduateExamMenuBody = '''
<html><body>
<div>欢迎您：张三</div>
<script>
var nodes1 = [
  { name: '学期课表信息查询', url: 'xscx/kbcx.aspx' },
  { name: '课程成绩信息查询', url: 'xscx/cjcx.aspx' },
  { name: '学期考试信息查询', url: 'xscx/CourseTestInfo.aspx' }
];
</script>
</body></html>
''';

const _graduateExamMenuBodyNoExam = '''
<html><body>
<div>欢迎您：张三</div>
<script>
var nodes1 = [
  { name: '学期课表信息查询', url: 'xscx/kbcx.aspx' },
  { name: '课程成绩信息查询', url: 'xscx/cjcx.aspx' }
];
</script>
</body></html>
''';

const _graduateExamMenuBodyByPath = '''
<html><body>
<div>欢迎您：张三</div>
<script>
var nodes1 = [
  { name: '学期课表信息查询', url: 'xscx/kbcx.aspx' },
  { name: '课程成绩信息查询', url: 'xscx/cjcx.aspx' },
  { name: '考试信息查询', url: 'xscx/CourseTestInfo.aspx' }
];
</script>
</body></html>
''';

const _graduateExamBody = '''
<html><body>
<select id="ctl00_contentParent_drpXq_drpXq">
  <option selected="selected" value="2026-2027秋学期">2026-2027秋学期</option>
</select>
<table id="ctl00_contentParent_dgData">
  <tr>
    <th>考试课程</th><th>考试日期</th><th>考试时间</th>
    <th>考试地点</th><th>考场人数</th>
  </tr>
  <tr>
    <td>高等工程数学I</td><td>2026-12-13</td><td>上午 8:25-10:25</td>
    <td>I-206</td><td>50</td>
  </tr>
</table>
</body></html>
''';

/// 门户考试页只有表头、没有考试记录（研究生门户常见：门户未收录某类考试）。
const _graduateEmptyExamBody = '''
<html><body>
<select id="ctl00_contentParent_drpXq_drpXq">
  <option selected="selected" value="2026-2027秋学期">2026-2027秋学期</option>
</select>
<table id="ctl00_contentParent_dgData">
  <tr>
    <th>考试课程</th><th>考试日期</th><th>考试时间</th>
    <th>考试地点</th><th>考场人数</th>
  </tr>
</table>
</body></html>
''';

/// 座位服务测试替身：不联网，只返回预置命中记录。
class _FakeExamInfoService extends ExamInfoService {
  _FakeExamInfoService(this.hits);

  final List<ExamSeatHit> hits;
  String? lastSid;

  @override
  bool get isConfigured => true;

  @override
  Future<List<ExamSeatHit>?> fetchSeats(String sid) async {
    lastSid = sid;
    return hits;
  }
}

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
