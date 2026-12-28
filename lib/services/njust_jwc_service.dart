import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../data/course_color_palette.dart';
import '../models/account_type.dart';
import 'exam_info_service.dart';
import 'gbk_codec_service.dart';
import 'preferences_service.dart';
import '../models/cet_score_entry.dart';
import '../models/classroom_course_entry.dart';
import '../models/course_location_entry.dart';
import '../models/department_ref.dart';
import '../models/course_location_filter.dart';
import '../models/course_location_search_guard.dart';
import '../models/course_outline_progress.dart';
import '../models/ehall2_personal_data.dart';
import '../models/lost_found_item.dart';
import '../models/semester_date_catalog.dart';
import '../models/zxzx_consult.dart';
import '../models/course_block_data.dart';
import '../models/teacher_course_entry.dart';
import '../models/teacher_directory.dart';
import '../models/teacher_ref.dart';
import '../models/exam_entry.dart';
import '../models/free_classroom_entry.dart';
import '../models/schedule_result.dart';
import '../models/schedule_xls_models.dart';
import '../models/score_entry.dart';
import '../models/evaluation.dart';
import '../models/credential_models.dart';
import 'credential_lifecycle.dart';
import 'app_user_agent.dart';
import 'diagnostic/diagnostic_level.dart';
import 'diagnostic_http_client.dart';
import 'diagnostic_log.dart';
import 'demo_data.dart';
import 'evaluation_service.dart';
import 'demo_session.dart';
import 'graduate_login_page.dart';
import 'ids_single_session.dart';
import 'njust_session.dart';
import 'network_channel_probe.dart';
import 'schedule_xls_parser.dart';
import 'school_error_page.dart';
import 'session_exception.dart';
import 'session_json_post.dart';
import 'session_persistence.dart';
import 'web_proxy_failure_hint.dart';
import 'webvpn_channel.dart';
import 'webvpn_service.dart';

// 会话异常已挪到独立文件（会话层也要抛它）；这里转出去，保持既有
// `import 'services/njust_jwc_service.dart'` 的调用方不用改。
export 'session_exception.dart' show SessionExpiredException;

/// 解析 CAS `serviceValidate` 响应里的登录账号。
///
/// 只有同时出现 `authenticationSuccess` 和非空的 `<cas:user>` 才算校验成功；
/// 单独 HTTP 200 不代表票据有效（CAS 失败时也返回 200）。
String? parseCasValidationUser(String body) {
  if (!body.contains('authenticationSuccess')) return null;
  final match = RegExp(r'<cas:user>([^<]+)</cas:user>').firstMatch(body);
  final user = match?.group(1)?.trim();
  return user == null || user.isEmpty ? null : user;
}

/// 凭据测试阶段申请 ST 的结果；只有确实收到 CAS 响应才允许判定 CASTGC 失效。
class _ServiceTicketIssue {
  const _ServiceTicketIssue({
    required this.ticket,
    required this.message,
    required this.receivedResponse,
  });

  final String? ticket;
  final String message;
  final bool receivedResponse;
}

class NjustJwcService implements EvaluationGateway {
  NjustJwcService({
    NjustSession Function()? sessionFactory,
    DiagnosticLog? diagnostics,
    SessionPersistence? sessionPersistence,
    DemoSession? demoSession,
    PreferencesService? preferences,
    ExamInfoService? examInfoService,
    this.credentialSink,
  }) : _sessionFactory =
           sessionFactory ?? (() => NjustSession(diagnostics: diagnostics)),
       _diagnostics = diagnostics,
       _sessionPersistence = sessionPersistence,
       _demoSession = demoSession,
       _preferences = preferences,
       _examInfoService = examInfoService ?? const ExamInfoService();
  final NjustSession Function() _sessionFactory;
  final DiagnosticLog? _diagnostics;

  /// 凭据生命周期事件的接收端（只传状态/摘要，不传票据原文）。
  CredentialLifecycleSink? credentialSink;

  /// 研究生考试座位号查询；测试可注入假的实现。
  final ExamInfoService _examInfoService;

  /// 给 ViewModel 层补「开始加载 / 加载结束」记录用。
  ///
  /// HTTP 层只能证明"请求发出去了没有响应"，而"页面点了之后到底发没发请求"
  /// 只有 ViewModel 知道；两者对不上时，缺的就是这一条。
  DiagnosticLog? get diagnostics => _diagnostics;

  /// 官方大纲的 WebVPN 路径缓存要落盘：冷启动后不必从换票重新走一遍。
  final PreferencesService? _preferences;

  /// 会话持久化；为空时不做跨启动免登录。
  final SessionPersistence? _sessionPersistence;
  final DemoSession? _demoSession;

  // 本科教务已启用 HTTPS。若仍用 http 访问，服务端会 301/302 跳转到 https，
  // 而跳转时 POST 会按规范降级为 GET 并丢弃请求体，导致切换学期等提交失效。
  static const _undergraduateSsoUrl =
      'https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp';
  static const _officialCourseOutlineWebVpnBase =
      'https://webvpn.njust.edu.cn/http-8080/'
      '77726476706e69737468656265737421'
      'a2a713d27661311e2659c7fdc907/kcxxAction.do';
  static const _officialCourseCatalogUrl =
      'https://bkjw.njust.edu.cn/njlgdx/pyfa/kcdgxz';
  static const _scoreUrl = 'https://bkjw.njust.edu.cn/njlgdx/kscj/cjcx_list';
  static const _cetScoreUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kscj/djkscj_list';
  static const _examUrl = 'https://bkjw.njust.edu.cn/njlgdx/xsks/xsksap_list';
  static const _freeClassroomUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbxx/jsjy_query2';
  // 教室课表：表单页（GET，含校区/楼栋下拉）、楼栋联动、结果 ifr。
  // 与按课程名查询同属「#kbtable 网格」，但每行是一间教室。
  static const _classroomSchedulePageUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_classroom';
  static const _classroomBuildingsUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbcx/getJxlByAjax';
  static const _classroomScheduleUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_classroom_ifr';

  // 教师课表三件套：名单页（含 <select name="jg0101id">）、按教师的课表 ifr、
  // 按课程名的上课位置 ifr。三者同域同 `/njlgdx/kbcx/` 前缀，代理无需改动。
  static const _teacherDirectoryUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_teacher';
  static const _teacherScheduleUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_teacher_ifr';
  // 按课程名查询的**表单页**（注意没有 _ifr）：它自带院系 / 课程属性的下拉框，
  // 是高级搜索的选项来源；提交仍然打到上面的 kbxx_kc_ifr。
  static const _courseLocationUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_kc_ifr';
  static const _courseFilterPageUrl =
      'https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_kc';
  static const _courseUrl =
      'https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL';
  // 课表打印导出：返回 BIFF8 .xls，是唯一同时给出「课程+时间+周次+教室」
  // 且包含单周调课的数据源（页面网格会漏掉调课格子）。
  static const _schedulePrintUrl =
      'https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_print.do';
  static const _jxzlUrl =
      'https://bkjw.njust.edu.cn/njlgdx/jxzl/jxzl_query?Ves632DSdyV=NEW_XSD_WDZM';
  static const _idsLoginUrl =
      'https://ids.njust.edu.cn/authserver/login?service=https%3A%2F%2Fehall2.njust.edu.cn%2Flogin';

  /// 统一身份认证（CAS）根地址：取票据、校验票据、二维码登录都挂在这里。
  static const _authserverBase = 'https://ids.njust.edu.cn/authserver';

  /// 凭据自检使用的 service：ehall 登录入口，能反映学校 CAS 对 App 登录态的认可。
  static const _casDiagnosticService = 'https://ehall2.njust.edu.cn/login';
  static const _graduateServiceShowUrl =
      'https://ehall2.njust.edu.cn/serviceShow?isMobile=0&serviceId=854314156332171264';
  static const _graduateMenuBaseUrl = 'https://yjs.njust.edu.cn/Gstudent/';
  static const _graduateCourseEntryName = '学期课表信息查询';
  static const _graduateScoreEntryName = '课程成绩信息查询';
  static const _graduateExamEntryName = '学期考试信息查询';

  /// 考试页的学期下拉控件名与课表页不同：课表是 `ctl00$contentParent$drpXq`，
  /// 考试页多一层命名容器，是 `ctl00$contentParent$drpXq$drpXq`。
  static const _graduateExamSelectId = 'ctl00_contentParent_drpXq_drpXq';
  static const _graduateExamSelectName = 'ctl00\$contentParent\$drpXq\$drpXq';

  NjustSession? _session;
  _PortalType? _portalType;

  /// 二维码登录的临时会话与 uuid。
  ///
  /// 授权成功后 CAS 把登录态写进这个会话，它会直接成为 [_session]；只有
  /// 取消、超时或失败时才真正关闭。
  NjustSession? _qrLoginSession;
  String? _qrLoginUuid;

  /// 复用本地会话时用「课表页」做过一次探测（见 [_verifyUndergraduateSession]）；
  /// 该请求与紧接着首次拉取「默认学期课表」完全相同，缓存响应即可省掉一次往返。
  /// 一次性消费，且只在会话未变时有效。
  http.Response? _reusedScheduleResponse;
  NjustSession? _reusedScheduleSession;

  /// 上一次 [_verifyUndergraduateSession] 探测到学校 502 错误页。
  ///
  /// 这不是「凭证失效」，而是教务系统本身不可用。此时清掉落盘会话会让用户
  /// 在故障恢复后还得重新输一次密码，因此 [_tryReuseSession] 见到此标记时
  /// 保留落盘 Cookie，只放弃本次复用。
  bool _sessionProbeSawSchoolError = false;
  _IdsAuthContext? _pendingIdsAuth;

  /// 登录遇到「单处登录提示」时保留的 continue 表单与账号信息。
  ///
  /// 只保存用户确认前需要的数据；用户选择继续登录后才会提交 continue。
  _PendingSingleSession? _pendingSingleSession;
  int _authGeneration = 0;
  String? _graduateCourseQueryUrl;
  String? _graduateScoreQueryUrl;
  String? _graduateExamQueryUrl;

  /// 研究生门户 leftmenu.aspx 顶部「欢迎您:姓名」里的姓名。
  ///
  /// 本科姓名来自正方课表页的 `.Nsb_top_menu_nc`，研究生这里同属业务页面顺带
  /// 抓取，不经过统一身份认证。取不到时 [_fetchGraduateSchedule] 回退到学号。
  String? _graduateStudentName;
  String? _activeUsername;
  NjustSession? _webVpnOutlineSession;
  String? _webVpnOutlineBasePath;

  /// 按课程名查询的高级筛选选项（院系 / 课程属性）。
  ///
  /// 院系名单和教师名单一样长期稳定、且与学期无关：取一次常驻内存，
  /// 只在会话失效 / 用户手动重试时才重取，避免每次展开高级搜索都请求教务。
  CourseLocationFilterOptions? _courseLocationFilterOptions;

  /// 静默重登所需凭据的来源，由账号仓库注入。
  ///
  /// 只要用户没有手动退出登录（本地仍保存着账号密码），会话中途失效时就用这里的
  /// 凭据自动重登，而不是打扰用户；返回 null 表示没有可用凭据（如用户已退出登录）。
  SilentReloginCredentials? Function()? silentReloginCredentialsProvider;

  /// 静默重登成功后的通知（用于把账号状态恢复为“已登录”，避免界面停留在登录页）。
  void Function()? onSilentReloginSucceeded;

  /// 单次业务请求内，会话失效后最多“重登并重放”的轮数。
  static const _maxSessionRecoveryAttempts = 2;

  /// 教师课表最多翻取的页数；按教师查询通常只有 1 页，这里只是兜住极端情况。
  static const _maxTeacherSchedulePages = 10;

  /// 教师课表 `#dataList` 的列数（序号起，到分组名止）。
  static const _teacherScheduleColumnCount = 12;

  /// 每轮静默重登内部最多尝试的登录次数（用于覆盖网络抖动等瞬时失败）。
  static const _maxSilentReloginAttempts = 3;

  /// 静默重登失败后的重试间隔。
  static const _silentReloginRetryDelay = Duration(milliseconds: 600);

  /// 业务请求前的随机前导延时区间（毫秒）：让连续请求在时间上错开，
  /// 降低被教务服务器限流/触发验证码的概率。取值 3000~5000ms。
  static const _jitterMinMs = 3000;
  static const _jitterMaxMs = 5000;
  final math.Random _jitterRandom = math.Random();

  /// 业务请求前的随机前导延时：错峰，避免频繁集中打教务服务器。
  ///
  /// **默认不延时**。延时只对明确属于「后台静默错峰」的调用显式打开（回到前台
  /// 的 TTL 刷新、后台补拉成绩）：那些请求用户看不见，晚几秒无所谓。凡是用户
  /// 看得见的操作——点刷新、切学期、查蹭课 / 空闲教室 / 教师课表、同步开学日
  /// 期——一律点下去就发请求，人为拖延没有任何风控收益，只会让人以为卡住了。
  ///
  /// [jitter] 为 false 时跳过。
  Future<void> _randomJitterDelay({bool jitter = false}) async {
    if (!jitter) return;
    final ms =
        _jitterMinMs + _jitterRandom.nextInt(_jitterMaxMs - _jitterMinMs + 1);
    await Future.delayed(Duration(milliseconds: ms));
  }

  Future<bool>? _silentReloginInFlight;

  /// 桌面 Chrome 的 User-Agent（末尾带 `LiKeCheng/<versionName>.<versionCode>`
  /// 产品标识），统一供本科教务、研究生教务与统一身份认证（IDS）使用。
  ///
  /// 具体拼装与取舍见 [AppUserAgent.desktop]。
  static final String _desktopUserAgent = AppUserAgent.desktop;

  static final Map<String, String> _headers = {
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
    'Connection': 'keep-alive',
    'Accept-Language': 'zh-CN,zh;q=0.8',
    'Content-Type': 'application/x-www-form-urlencoded',
    'User-Agent': _desktopUserAgent,
  };

  bool get isLoggedIn => _session != null;
  bool get isGraduatePortal => _portalType == _PortalType.graduate;
  bool get isDemoSession => _demoSession?.active ?? false;

  /// 当前会话绑定的学号。扫码登录在 service 内已取回并写回，仓库层直接复用，
  /// 不要再发一次 CAS 校验：ticket 是一次性的，二次请求可能偶发取不到，
  /// 把已经成功登录的用户误判成失败。
  String? get activeUsername => _activeUsername;

  Uint8List? get pendingCaptchaImageBytes => _pendingIdsAuth?.captchaImageBytes;

  /// 网络通道自检：按当前设置逐段验证直连、门票、目标站。
  ///
  /// 只读：不发登录请求、不刷新业务缓存、不改通道设置。未登录时无从验证，
  /// 直接返回一条失败结论。
  Future<ChannelProbeReport> probeNetworkChannel() async {
    final session = _session;
    if (session == null) {
      return ChannelProbeReport(
        mode: WebVpnChannel.mode,
        steps: const [
          ChannelProbeStep(
            title: '登录状态',
            outcome: ChannelProbeOutcome.failed,
            detail: '尚未登录教务系统，无法自检',
          ),
        ],
        finishedAt: DateTime.now(),
      );
    }
    return NetworkChannelProbe(session).run();
  }

  Future<bool> login({
    required String username,
    required String password,
    String captcha = '',
    required bool isGraduateAccount,
    bool continueSingleSession = false,
    // 只给静默重登用：跳过下面两条会话复用路径，直接走统一身份认证。
    //
    // 会话刚被判失效时，落盘 Cookie 里往往是「教务还有效、ehall 的
    // MOD_AUTH_CAS 已废」的半失效状态。复用会把这个会话原样装回来，登录
    // 立刻报成功，但 ehall 仍然不可用，重放只会再撞一次同样的墙。
    bool forceFreshAuth = false,
  }) async {
    final normalizedUsername = username.trim();
    if (continueSingleSession) {
      final pending = _pendingSingleSession;
      if (pending == null || pending.username != normalizedUsername) {
        throw Exception('单处登录状态已失效，请重新登录');
      }
      _activeUsername = normalizedUsername;
      try {
        final ok = await continueSingleSessionLogin();
        if (!ok) throw Exception('单处登录状态已失效，请重新登录');
        return true;
      } on IdsSingleSessionRequiredException {
        // continue 之后又冒出新的「单处登录提示」（其它设备刚登录），仍交给
        // 用户决定，不做自动重试。
        rethrow;
      } catch (_) {
        // 保留的 execution 已失效。典型时序（诊断日志 20261022_145430
        // 14:53:34-14:53:52）：提示页到达后、用户点「继续登录」前的十几秒里，
        // 并发的静默重登又 GET 了一次登录页，同 CAS 会话的 webflow 被重置，
        // 提交时报「A problem occurred restoring the flow execution with key
        // …」，跳转链落回登录页，最终以「统一身份认证未完成」失败。
        // 用户已明确同意踢出其他会话：账密重走登录，新提示页的 execution 是
        // 新鲜的，拿到后立即替用户提交 continue，不让用户再点一次。
        if (password.isEmpty) rethrow;
        _recordEvent(
          module: LogModule.http,
          eventType: 'decision',
          step: '单处登录提示：保留的 execution 已失效（并发登录流程重置了 webflow），自动重走账密登录',
        );
        try {
          await _loginIds(
            username: normalizedUsername,
            password: password,
            captcha: captcha,
            accountType: pending.accountType,
          );
          return true;
        } on IdsSingleSessionRequiredException {
          final retried = await continueSingleSessionLogin();
          if (!retried) throw Exception('单处登录状态已失效，请重新登录');
          return true;
        }
      }
    }
    // 门户只能由学号决定（[AccountType.fromStudentId]），调用方传的开关只用来
    // 对照。理由：按错的类型登录，研究生会被推进本科教务的 SSO，本科走研究生
    // 门户的菜单，两条路最后都只会得到一句「登录未完成」，且极难从日志看出原因。
    final accountType = _portalTypeOf(normalizedUsername);
    if (isGraduateAccount != (accountType == _PortalType.graduate)) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'login',
        step: '账号类型与学号不符，以学号为准',
        detail: isGraduateAccount ? '调用方称研究生，学号判为本科' : '调用方称本科，学号判为研究生',
      );
    }

    // 更换账号时绝不复用上一个账号的任何会话：内存中的 Cookie 与本地持久化
    // 的会话都按上一个账号清掉，否则换号登录可能直接登进上一个账号。
    if (_activeUsername != null && _activeUsername != normalizedUsername) {
      _recordSessionReuse(
        '更换账号（$_activeUsername → $normalizedUsername），清除旧账号会话',
      );
      clearSession();
    }
    _activeUsername = normalizedUsername;

    // 先尝试复用上次保存的会话。命中就跳过整段统一身份认证（通常省数秒）；
    // 用户这次带了验证码，说明是明确要求重新登录，则不试探。
    // 静默重登传 forceFreshAuth 时同样不试探（原因见参数说明）。
    if (!forceFreshAuth &&
        captcha.trim().isEmpty &&
        await _tryReuseSession(
          username: normalizedUsername,
          accountType: accountType,
        )) {
      return true;
    }

    // Web 端：上游登录态保存在代理服务端，本地没有可落盘的会话可复用，但服务端
    // 很可能还登录着（同一浏览器刷新页面、或同一浏览器的另一个标签页刚登录过）。
    // 主动探测一次，命中就同样跳过整段统一身份认证。
    // io 端的探测恒为 false（新建实例的 CookieJar 为空），因此这条分支对原生端
    // 没有任何行为变化。
    if (!forceFreshAuth &&
        captcha.trim().isEmpty &&
        await _tryReuseServerSession(
          username: normalizedUsername,
          accountType: accountType,
        )) {
      return true;
    }

    return _loginIds(
      username: normalizedUsername,
      password: password,
      captcha: captcha.trim(),
      accountType: accountType,
    );
  }

  /// 学号对应的教务门户。判定规则只有一份，见 [AccountType.fromStudentId]。
  _PortalType _portalTypeOf(String username) =>
      AccountType.fromStudentId(username) == AccountType.graduate
      ? _PortalType.graduate
      : _PortalType.undergraduate;

  /// 本地是否还留着一张**本账号、且未超出复用窗口**的会话。
  ///
  /// 只读本地存档、不发请求，用来判断「能不能在不打扰用户的情况下续上登录」。
  /// 扫码登录没有密码，这是它唯一的续期依据：会话 Cookie 里的 `CASTGC` 还在，
  /// 就能静默换新票（见 [_tryReuseSession]），不需要用户再扫一次。
  Future<bool> hasReusableSavedSession(String username) async {
    final persistence = _sessionPersistence;
    final normalized = username.trim();
    if (persistence == null || normalized.isEmpty) return false;
    try {
      final saved = await persistence.read();
      if (saved == null) return false;
      if (!saved.reusableUntil().isAfter(DateTime.now())) return false;
      return saved.belongsTo(normalized);
    } catch (_) {
      // 存档损坏按「没有」处理：宁可多走一次登录，也不要拿坏数据去试探。
      return false;
    }
  }

  /// 尝试用本地保存的会话直接登录。
  ///
  /// 只有确认会话仍然有效才返回 true；任何一步不成立都当作“没有保存过”，
  /// 由调用方继续走正常的账号密码登录，不改变原有行为。
  Future<bool> _tryReuseSession({
    required String username,
    required _PortalType accountType,
  }) async {
    final persistence = _sessionPersistence;
    if (persistence == null) return false;

    final saved = await persistence.read();
    if (saved == null) return false;
    // 窗口不写死：由落盘 Cookie 自身的有效期推算（见 [PersistedSession.reusableUntil]）。
    // 免登录票据还在就按它的实际过期时间尝试；没有长效凭证（旧版本数据）则
    // 只留一段很短的试探期。
    final deadline = saved.reusableUntil();
    if (!deadline.isAfter(DateTime.now())) {
      await persistence.clear();
      _recordSessionReuse(
        '本地会话已超出可复用期限'
        '（凭证过期于 ${_formatSessionDeadline(deadline)}），改走账号密码登录',
      );
      return false;
    }

    // 归属校验：持久化会话只允许复用给保存它时的那个账号。归属未知（旧版本
    // 数据）或学号对不上时一律清除，宁可多走一次完整登录，也不能把上一个
    // 账号的 Cookie 复用给当前账号——那等于直接登进别人的账号。
    if (!saved.belongsTo(username)) {
      await persistence.clear();
      _recordSessionReuse(
        '本地会话归属 ${saved.username.isEmpty ? '未知' : saved.username}，与当前账号不符，不复用',
      );
      return false;
    }

    final session = _sessionFactory();
    if (!session.importSessionCookies(saved.cookies)) {
      session.close();
      await persistence.clear();
      return false;
    }

    _sessionProbeSawSchoolError = false;
    try {
      // 研究生门户没有轻量探测页，直接走门户初始化来验证（失败即视为失效）。
      final alive = accountType == _PortalType.graduate
          ? true
          : await _verifyUndergraduateSession(session);
      if (!alive) {
        // 教务 JSP 会话空闲过期了，但落盘 Cookie 里的「30 天免登录」票据
        // 往往还在。先试静默重认，失败才退回账号密码登录。
        final recovered = await _recoverSavedIdsSession(session, accountType);
        if (!recovered) {
          session.close();
          // 教务系统故障与凭证失效要分开处理：前者只是这次用不了，
          // 落盘 Cookie 仍可能在故障恢复后继续复用。
          if (!_sessionProbeSawSchoolError) {
            await persistence.clear();
          }
          _recordSessionReuse('本科教务会话已失效，改走账号密码登录');
          _recordEvent(
            module: LogModule.http,
            eventType: 'session_reuse_anomaly',
            step: '复用本地会话失败，改走账号密码登录',
            detail: _sessionProbeSawSchoolError
                ? '教务系统返回 502 错误页，本次不复用但保留落盘会话'
                : '本科教务会话已失效，免登录票据也未恢复',
          );
          return false;
        }
        _recordSessionReuse('本科教务会话已过期，凭 30 天免登录票据静默重认成功');
      }

      _session?.close();
      _session = session;
      _portalType = accountType;
      _graduateCourseQueryUrl = null;
      _graduateScoreQueryUrl = null;
      _pendingIdsAuth = null;

      if (accountType == _PortalType.graduate) {
        await _initializeGraduatePortal(username);
      }

      // 复用成功：刷新保存时间，延长可复用窗口。
      await _persistSession(reason: '复用本地会话');
      _recordSessionReuse('复用本地会话成功，跳过统一身份认证');
      return true;
    } catch (error) {
      clearSession();
      await persistence.clear();
      _recordSessionReuse(
        '复用本地会话失败（${error.toString().replaceFirst('Exception: ', '')}），'
        '改走账号密码登录',
      );
      _recordEvent(
        module: LogModule.http,
        eventType: 'session_reuse_anomaly',
        step: '复用本地会话异常，改走账号密码登录',
        detail: error.toString().replaceFirst('Exception: ', ''),
      );
      return false;
    }
  }

  /// 尝试复用「代理服务端已有的登录态」。
  ///
  /// 与 [_tryReuseSession] 的区别：那条读的是**本地落盘的 Cookie**（Web 端恒为空），
  /// 这条问的是**代理服务端还认不认当前会话**。Web 端刷新页面后上游 JSESSIONID
  /// 往往仍然有效，复用它可以省掉整段 IDS 登录（含验证码与若干次跳转）。
  ///
  /// 任何一步不成立都静默返回 false，交回调用方走正常登录——探测失败不该变成
  /// 用户可见的错误。
  Future<bool> _tryReuseServerSession({
    required String username,
    required _PortalType accountType,
  }) async {
    final session = _sessionFactory();
    try {
      if (!await session.probeExistingLogin()) {
        session.close();
        return false;
      }
      // 本科有轻量探测页（课表页）；研究生没有，交给下面的门户初始化验证。
      if (accountType != _PortalType.graduate &&
          !await _verifyUndergraduateSession(session)) {
        session.close();
        _recordSessionReuse('代理侧会话已失效，改走账号密码登录');
        return false;
      }
      // 归属校验：探测页只能证明「有人登录着」，不能证明「登录的是这个人」。
      // 代理侧 CookieJar 按浏览器会话分配，同一台电脑上后一个人打开网页时，
      // 里面很可能还躺着前一个人的登录态；不复位就直接接管，等于把别人的
      // 课表 / 成绩当成自己的。宁可多两次请求，也要先比对一次身份。
      final ownership = await _sessionBelongsTo(session, username);
      if (ownership != _SessionOwnership.currentAccount) {
        session.close();
        _reusedScheduleResponse = null;
        _reusedScheduleSession = null;
        _recordSessionReuse('代理侧会话不属于当前账号，不复用并丢弃上游登录态');
        return false;
      }
    } catch (error) {
      session.close();
      _recordSessionReuse(
        '探测代理侧会话失败（${error.toString().replaceFirst('Exception: ', '')}），'
        '改走账号密码登录',
      );
      return false;
    }

    // 接管会话；之后的失败与 [_tryReuseSession] 一样按「登录态不可用」处理。
    _session?.close();
    _session = session;
    _portalType = accountType;
    _graduateCourseQueryUrl = null;
    _graduateScoreQueryUrl = null;
    _pendingIdsAuth = null;

    try {
      if (accountType == _PortalType.graduate) {
        await _initializeGraduatePortal(username);
      }
      _recordSessionReuse('复用代理侧会话成功，跳过统一身份认证');
      return true;
    } catch (error) {
      clearSession();
      _recordSessionReuse(
        '复用代理侧会话失败（${error.toString().replaceFirst('Exception: ', '')}），'
        '改走账号密码登录',
      );
      return false;
    }
  }

  /// 核对某个会话里 CAS 的登录身份是不是 [username]。
  ///
  /// Web 端的 Cookie 在代理服务端，客户端既读不到也判断不了里面是谁；共用浏览器
  /// 时「上一个人没退出」与「我自己登录着」在业务页面上完全一样。所以凡是准备
  /// 免密接管一份现成登录态的地方，都必须先用这个核对一次。
  ///
  /// 身份不符时顺手请求复位代理侧会话（清空上游 Cookie），避免下一次建会话又
  /// 捡回同一份别人的登录态；身份读不出来时只拒绝复用、不动现有会话 —— 那可能
  /// 只是一次网络抖动，不该让用户被迫重新登录。
  Future<_SessionOwnership> _sessionBelongsTo(
    NjustSession session,
    String username,
  ) async {
    final casUsername = await _fetchCasUsernameOf(session);
    if (casUsername == null) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'session_reuse_anomaly',
        step: '会话归属校验：CAS 未返回身份',
        detail: '按不可复用处理',
      );
      return _SessionOwnership.unknown;
    }
    if (casUsername != username) {
      NjustSession.requestProxySessionReset();
      _recordEvent(
        module: LogModule.http,
        eventType: 'session_reuse_anomaly',
        step: '会话归属校验：CAS 身份与当前账号不符',
        detail: '已请求复位代理侧会话',
      );
      return _SessionOwnership.otherAccount;
    }
    return _SessionOwnership.currentAccount;
  }

  /// 用一次课表页请求确认本科会话是否还有效。
  ///
  /// 这次请求与紧接着首次拉取「默认学期课表」是同 URL、同请求头，因此把响应
  /// 缓存下来交给 [fetchSchedule] 直接复用（见 [_takeReusedSchedulePage]），
  /// 避免冷启动复用会话时白白多打一次教务处。
  Future<bool> _verifyUndergraduateSession(NjustSession session) async {
    final response = await session.get(
      Uri.parse(_courseUrl),
      headers: _buildHeaders(referer: _courseUrl),
      label: '课表页（会话校验）',
    );
    if (response.statusCode != 200) return false;
    final body = _decodeResponseBody(response.bodyBytes);
    if (_isLoginPageBody(body)) return false;
    // 教务系统故障时业务路径会 302 到学校错误页，而那张页面自身是 200、
    // 既没有登录表单也没有课表表格。若不在这里拦下，它会被判成「会话仍有效」，
    // 登录被视为成功并触发本地缓存清空，故障恢复后用户才发现课表与考试全没了。
    if (SchoolErrorPage.matches(body)) {
      _sessionProbeSawSchoolError = true;
      _recordSessionReuse('课表页返回教务系统错误页，不复用本地会话');
      return false;
    }
    // 拦截页（如「IP 被冻结」）既没有登录表单也没有课表表格，只看登录标记会
    // 被误判成「会话仍有效」，于是接着拉课表才失败。这里把这类页面判为不可
    // 复用，交回登录流程——那里能识别拦截页并给出明确提示。
    if (!body.contains('#kbtable') && !body.contains('#dataList')) {
      final blocked = WebProxyFailureHint.describeBlockedBody(body);
      if (blocked != null) {
        _recordSessionReuse('课表页返回访问拦截提示（$blocked），改走账号密码登录');
        return false;
      }
    }
    _reusedScheduleResponse = response;
    _reusedScheduleSession = session;
    return true;
  }

  /// 用落盘的统一身份认证 Cookie（登录时勾选「30 天免登录」换来的票据）
  /// 静默重认，不提交账号密码。
  ///
  /// 教务的 JSP 会话有空闲超时，而 CAS 侧的免登录票据有效期是 30 天。
  /// 票据还有效时，GET 统一身份认证登录页会被 CAS 直接签发 service ticket
  /// 送回业务系统：不新建登录会话（因此不会触发单处登录提示），也不需要
  /// 用户参与。票据失效时 CAS 只会回登录表单，这里静默返回 false，由调用方
  /// 退回正常的账号密码登录。
  Future<bool> _recoverSavedIdsSession(
    NjustSession session,
    _PortalType accountType,
  ) async {
    try {
      final loginResponse = await session.get(
        Uri.parse(_idsLoginUrl),
        headers: _buildIdsHeaders(),
        followRedirects: false,
        label: '统一身份认证（免登录票据）',
      );
      final loginBody = _decodeResponseBody(loginResponse.bodyBytes);
      _ensureNotBlockedPage(loginBody);
      // 卡在单处登录待决定时 CAS 回的是提示页，不替用户做决定，交回登录流程。
      if (isIdsSingleSessionPage(loginBody)) return false;
      final portalResponse = await _followIdsRedirectChain(
        session,
        initialResponse: loginResponse,
        referer: _idsLoginUrl,
      );
      final portalBody = _decodeResponseBody(portalResponse.bodyBytes);
      _ensureNotBlockedPage(portalBody);
      if (portalResponse.statusCode != 200 ||
          SchoolErrorPage.matches(portalBody) ||
          portalBody.contains('pwdEncryptSalt') ||
          isIdsSingleSessionPage(portalBody)) {
        return false;
      }
      if (accountType != _PortalType.undergraduate) {
        _recordEvent(
          module: LogModule.http,
          eventType: 'session_reuse',
          step: '凭免登录票据恢复统一身份认证会话',
        );
        return true;
      }
      final entry = await session.get(
        Uri.parse(_undergraduateSsoUrl),
        headers: _buildIdsHeaders(),
        followRedirects: false,
      );
      final main = await _followIdsRedirectChain(
        session,
        initialResponse: entry,
        referer: _undergraduateSsoUrl,
      );
      final body = _decodeResponseBody(main.bodyBytes);
      _ensureNotBlockedPage(body);
      if (main.statusCode != 200 ||
          !(body.contains('Top1_divLoginName') || body.contains('学生个人中心'))) {
        return false;
      }
      // 顺手用它填上课表页缓存，省掉紧接着的那次默认学期课表请求。
      if (!await _verifyUndergraduateSession(session)) return false;
      _recordEvent(
        module: LogModule.http,
        eventType: 'session_reuse',
        step: '凭免登录票据恢复本科教务会话',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 取出并清空「会话校验」时缓存的课表页响应；仅当会话未变时有效。
  ///
  /// 无论命中与否都会清空：它只服务于会话复用后紧接着的那一次「默认学期」课表
  /// 拉取，放久了或中间换了会话都不该再用。
  http.Response? _takeReusedSchedulePage() {
    final response = _reusedScheduleResponse;
    final session = _reusedScheduleSession;
    _reusedScheduleResponse = null;
    _reusedScheduleSession = null;
    if (response == null || !identical(session, _session)) return null;
    return response;
  }

  void _recordSessionReuse(String detail) {
    _diagnostics?.add(step: '复用登录会话', detail: detail);
  }

  /// 只用于诊断日志的简短时间格式：`2026-11-21 14:30`。
  String _formatSessionDeadline(DateTime at) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}:${two(at.minute)}';
  }

  /// 记录结构化事件；级别由 [diagnosticEventLevels] 决定，WARN / ERROR 会进告警流。
  void _recordEvent({
    required LogModule module,
    required String eventType,
    required String step,
    String detail = '',
  }) {
    _diagnostics?.addEvent(
      module: module,
      eventType: eventType,
      step: step,
      detail: detail,
    );
  }

  Future<void> _persistSession({String reason = '登录会话已保存'}) async {
    // 会话必须与学号绑定；学号缺失时仍让内存态同步给凭据日志，
    // 只是不做跨启动落盘，避免归属变成未知。
    final username = _activeUsername;
    final cookies = _session?.exportSessionCookies() ?? const [];
    if (cookies.isEmpty) return;
    if (username != null && username.isNotEmpty) {
      await _sessionPersistence?.write(username: username, cookies: cookies);
    }
    await credentialSink?.syncCookies(
      cookies,
      username: username,
      reason: reason,
    );
  }

  /// 读取本机当前可见的会话 Cookie 快照。
  ///
  /// 优先读内存中的活动会话；没有活动会话时回退到落盘的会话存档（只读）。
  /// Web 端上游 Cookie 在代理服务端，[CredentialCookieSnapshot.localCookiesVisible]
  /// 会明确为 false，页面据此显示“平台不支持”，不伪造空会话结论。
  Future<CredentialCookieSnapshot> readCredentialCookieSnapshot({
    String reason = '读取本地会话',
  }) async {
    if (isDemoSession) {
      return CredentialCookieSnapshot(
        cookies: const [],
        username: DemoSession.studentId,
        demo: true,
      );
    }
    final active = _session?.exportSessionCookies() ?? const [];
    if (active.isNotEmpty) {
      return CredentialCookieSnapshot(
        cookies: active,
        username: _activeUsername,
        localCookiesVisible: true,
      );
    }
    if (kIsWeb) {
      return CredentialCookieSnapshot(
        cookies: const [],
        username: _activeUsername,
        localCookiesVisible: false,
      );
    }
    try {
      final saved = await _sessionPersistence?.read();
      return CredentialCookieSnapshot(
        cookies: saved?.cookies ?? const [],
        username: saved?.username ?? _activeUsername,
        localCookiesVisible: true,
      );
    } catch (_) {
      return const CredentialCookieSnapshot(cookies: []);
    }
  }

  Future<List<ScoreEntry>> fetchScores({bool jitter = false}) {
    if (isDemoSession) {
      return Future.value(DemoData.scores(_demoSession!));
    }
    return _withSessionRecovery(_fetchScores, label: '成绩', jitter: jitter);
  }

  Future<List<ScoreEntry>> _fetchScores() async {
    if (isGraduatePortal) {
      return _fetchGraduateScores();
    }
    final response = await _post(
      _scoreUrl,
      // `all` 才会返回正考 / 补考 / 重修的每一行；`max` 会被教务合并成一条，
      // 补考不及格、重修低分的情况就彻底看不到了。
      fields: {'xsfs': 'all'},
      label: '成绩',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);

    final document = html_parser.parse(body);
    final table = document.querySelector('#dataList');
    if (table == null) {
      return const [];
    }

    final rows = table.querySelectorAll('tr');
    if (rows.length <= 1) {
      return const [];
    }

    final entries = <ScoreEntry>[];

    for (final row in rows.skip(1)) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 11) {
        continue;
      }
      final courseCode = _extractCourseCode(cells[2]);
      // 不能按课程号去重：同一门课的正考 / 补考 / 重修是三条独立记录，
      // 去重会让 `xsfs=all` 白拿，退化成 `max` 的效果。合并展示交给界面。
      entries.add(
        ScoreEntry(
          semester: _cellText(cells, 1),
          courseCode: courseCode,
          courseName: _cellText(cells, 3),
          score: _cellText(cells, 4),
          scoreFlag: _cellText(cells, 5),
          credit: _cellText(cells, 6),
          totalHours: _cellText(cells, 7),
          assessmentMethod: _cellText(cells, 8),
          courseAttribute: _cellText(cells, 9),
          courseNature: _cellText(cells, 10),
          // 任课教师：本科这张成绩表通常没有这一列（越界取到空串）。
          // 拿不到就交给界面按课程号查对照表补上。
          teacher: _cellText(cells, 11),
        ),
      );
    }

    _recordParsed(
      '解析成绩',
      '${entries.length} 条：'
          '${_joinTitles(_uniqueTitles(entries.map((entry) => entry.score.isEmpty ? entry.title : '${entry.title}(${entry.score})')))}',
      data: entries.map((entry) => entry.toJson()).toList(),
    );
    return entries;
  }

  // ---- 教学评价 ----
  //
  // 评教页面是强智的 HTML 表单流程：分类 → 列表 → 编辑表单 → POST 保存/提交。
  // 所有请求沿用当前教务会话，解析细节集中在 evaluation_service.dart，便于离线测试。

  @override
  Future<List<EvaluationCategory>> fetchEvaluationCategories() {
    if (isGraduatePortal || isDemoSession) {
      return Future.value(const <EvaluationCategory>[]);
    }
    return _withSessionRecovery(_fetchEvaluationCategories, label: '教学评价分类');
  }

  Future<List<EvaluationCategory>> _fetchEvaluationCategories() async {
    final uri = Uri.parse(EvaluationEndpoints.findUrl);
    final response = await _get(
      uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              '_ts': '${DateTime.now().millisecondsSinceEpoch}',
            },
          )
          .toString(),
      label: '教学评价分类',
      headers: const {'Cache-Control': 'no-cache', 'Pragma': 'no-cache'},
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureEvaluationResponse(response, body, label: '教学评价分类');
    final pageUri =
        response.request?.url ?? Uri.parse(EvaluationEndpoints.findUrl);
    return parseEvaluationCategories(body, pageUri);
  }

  @override
  Future<EvaluationListPage> fetchEvaluationTasks(EvaluationCategory category) {
    if (isGraduatePortal || isDemoSession) {
      return Future.value(
        const EvaluationListPage(
          tasks: <EvaluationTask>[],
          totalCount: 0,
          totalPages: 1,
          currentPage: 1,
        ),
      );
    }
    _ensureEvaluationUri(category.listUri, EvaluationEndpoints.listPath);
    return _withSessionRecovery(
      () => _fetchEvaluationTasks(category),
      label: '教学评价列表',
    );
  }

  Future<EvaluationListPage> _fetchEvaluationTasks(
    EvaluationCategory category,
  ) async {
    final first = await _fetchEvaluationListPage(
      category.listUri,
      page: 1,
      guide: null,
      preferPost: false,
      categoryLabel: category.label,
    );
    final tasks = <EvaluationTask>[...first.page.tasks];
    final seen = <String>{for (final task in tasks) task.id};
    var totalCount = first.page.totalCount;
    var totalPages = first.page.totalPages;

    // 分页逐页读取，不能假定第一页就是全部任务。
    for (var page = 2; page <= totalPages && page <= 200; page++) {
      var parsed = await _fetchEvaluationListPage(
        category.listUri,
        page: page,
        guide: first,
        preferPost: true,
        categoryLabel: category.label,
      );
      if (parsed.page.tasks.every((task) => seen.contains(task.id))) {
        // 有的教务页面只接受 GET pageIndex，有的只接受分页表单 POST。
        final fallback = await _fetchEvaluationListPage(
          category.listUri,
          page: page,
          guide: first,
          preferPost: false,
          categoryLabel: category.label,
        );
        if (fallback.page.tasks.every((task) => seen.contains(task.id))) {
          throw const EvaluationException('教学评价列表分页读取失败');
        }
        parsed = fallback;
      }
      var added = 0;
      for (final task in parsed.page.tasks) {
        if (seen.add(task.id)) {
          tasks.add(task);
          added++;
        }
      }
      if (added == 0) {
        throw const EvaluationException('教学评价列表分页读取失败');
      }
      if (parsed.page.totalCount > totalCount) {
        totalCount = parsed.page.totalCount;
      }
      if (parsed.page.totalPages > totalPages) {
        totalPages = parsed.page.totalPages;
      }
    }

    if (totalCount < tasks.length) totalCount = tasks.length;
    return EvaluationListPage(
      tasks: tasks,
      totalCount: totalCount,
      totalPages: totalPages,
      currentPage: 1,
    );
  }

  Future<ParsedEvaluationList> _fetchEvaluationListPage(
    Uri listUri, {
    required int page,
    required ParsedEvaluationList? guide,
    required bool preferPost,
    required String categoryLabel,
  }) async {
    final paginationAction = guide?.paginationActionUri;
    final canPost =
        guide != null &&
        paginationAction != null &&
        guide.paginationFields.containsKey('pageIndex');
    http.Response response;
    if (preferPost && canPost) {
      final fields = <String, String>{
        ...guide.paginationFields,
        'pageIndex': '$page',
      };
      response = await _postForm(
        paginationAction.toString(),
        referer: listUri.toString(),
        fields: fields,
        label: '教学评价列表',
      );
    } else {
      final query = <String, String>{
        ...listUri.queryParameters,
        'pageIndex': '$page',
        '_ts': '${DateTime.now().millisecondsSinceEpoch}',
      };
      response = await _get(
        listUri.replace(queryParameters: query).toString(),
        referer: listUri.toString(),
        label: '教学评价列表',
        headers: const {'Cache-Control': 'no-cache', 'Pragma': 'no-cache'},
      );
    }
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureEvaluationResponse(response, body, label: '教学评价列表');
    final pageUri = response.request?.url ?? listUri;
    return parseEvaluationListHtml(body, pageUri, categoryLabel: categoryLabel);
  }

  @override
  Future<EvaluationForm> fetchEvaluationForm(Uri editUri) {
    if (isDemoSession) {
      throw const EvaluationException('演示模式不提供教学评价');
    }
    if (isGraduatePortal) {
      throw const EvaluationException('研究生教务暂未接入教学评价');
    }
    _ensureEvaluationUri(editUri, EvaluationEndpoints.editPath);
    return _withSessionRecovery(
      () => _fetchEvaluationForm(editUri),
      label: '教学评价表单',
    );
  }

  Future<EvaluationForm> _fetchEvaluationForm(Uri editUri) async {
    final response = await _get(
      editUri.toString(),
      referer: EvaluationEndpoints.findUrl,
      label: '教学评价表单',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureEvaluationResponse(response, body, label: '教学评价表单');
    final pageUri = response.request?.url ?? editUri;
    return parseEvaluationFormHtml(body, pageUri);
  }

  @override
  Future<EvaluationSubmitResult> submitEvaluation(
    EvaluationForm form,
    Map<String, String> answers, {
    required bool finalSubmit,
  }) {
    if (isDemoSession) {
      throw const EvaluationException('演示模式不提供教学评价');
    }
    if (isGraduatePortal) {
      throw const EvaluationException('研究生教务暂未接入教学评价');
    }
    _ensureEvaluationUri(form.actionUri, EvaluationEndpoints.savePath);
    if (!isEvaluationComplete(form, answers)) {
      throw const EvaluationException('还有题目未选');
    }
    if (isEvaluationUniform(form, answers)) {
      throw const EvaluationException('至少调整 1 题');
    }
    return _withSessionRecovery(
      () => _submitEvaluation(form, answers, finalSubmit: finalSubmit),
      label: finalSubmit ? '提交教学评价' : '保存教学评价',
    );
  }

  Future<EvaluationSubmitResult> _submitEvaluation(
    EvaluationForm form,
    Map<String, String> answers, {
    required bool finalSubmit,
  }) async {
    final fields = buildEvaluationSubmitFields(
      form,
      answers,
      finalSubmit: finalSubmit,
    );
    final response = await _requireSession().postFormEntries(
      form.actionUri,
      headers: _buildHeaders(referer: EvaluationEndpoints.findUrl),
      fields: fields,
      label: finalSubmit ? '提交教学评价' : '保存教学评价',
      redactRequestBody: true,
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);
    return parseEvaluationSubmitResult(
      statusCode: response.statusCode,
      body: body,
      finalSubmit: finalSubmit,
    );
  }

  void _ensureEvaluationUri(Uri uri, String path) {
    if (uri.scheme != 'https' ||
        uri.host != 'bkjw.njust.edu.cn' ||
        !uri.path.startsWith('/njlgdx/xspj/') ||
        !uri.path.endsWith(path)) {
      throw const EvaluationException('教学评价页面地址异常');
    }
  }

  void _ensureEvaluationResponse(
    http.Response response,
    String body, {
    required String label,
  }) {
    _ensureLoggedIn(body, response: response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw EvaluationException('$label请求失败（HTTP ${response.statusCode}）');
    }
    if (body.contains('出错啦') ||
        body.contains('非法访问') ||
        body.contains('系统异常') ||
        body.contains('页面找不到')) {
      throw EvaluationException('$label返回异常页面');
    }
  }

  Future<CetScoreEntry?> fetchBestCetScore({bool jitter = false}) {
    if (isDemoSession) {
      return Future.value(DemoData.cetScore);
    }
    return _withSessionRecovery(
      _fetchBestCetScore,
      label: '四六级成绩',
      jitter: jitter,
    );
  }

  Future<CetScoreEntry?> _fetchBestCetScore() async {
    if (isGraduatePortal) {
      return null;
    }

    final response = await _get(_cetScoreUrl, referer: _scoreUrl);
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body);

    final document = html_parser.parse(body);
    final table = document.querySelector('#dataList');
    if (table == null) {
      return null;
    }

    CetScoreEntry? bestEntry;
    for (final row in table.querySelectorAll('tr')) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 9) {
        continue;
      }
      final examName = _cellText(cells, 1);
      final examLevel = _extractCetLevel(examName);
      if (examLevel == null) {
        continue;
      }
      final totalScore = int.tryParse(_cellText(cells, 4)) ?? 0;
      if (totalScore <= 0) {
        continue;
      }
      final entry = CetScoreEntry(
        examName: examName,
        examLevel: examLevel,
        totalScore: totalScore,
        examDate: _cellText(cells, 8),
      );
      if (bestEntry == null || entry.totalScore > bestEntry.totalScore) {
        bestEntry = entry;
      }
    }

    if (bestEntry != null) {
      _recordParsed(
        '解析四六级成绩',
        '${bestEntry.examLevel}  ${bestEntry.totalScore} 分'
            '${bestEntry.examDate.isEmpty ? '' : '  ${bestEntry.examDate}'}',
        data: bestEntry.toJson(),
      );
    }
    return bestEntry;
  }

  Future<ScheduleResult> fetchSchedule({
    String? semesterName,
    bool jitter = false,
  }) {
    if (isDemoSession) {
      return Future.value(
        DemoData.schedule(_demoSession!, semesterName: semesterName),
      );
    }
    return _withSessionRecovery(
      () => _fetchSchedule(semesterName: semesterName),
      label: '课表',
      jitter: jitter,
    );
  }

  Future<ScheduleResult> _fetchSchedule({String? semesterName}) async {
    if (isGraduatePortal) {
      return _fetchGraduateSchedule(semesterName: semesterName);
    }
    final requestedSemester = semesterName?.trim() ?? '';
    final response = requestedSemester.isEmpty
        // 复用会话时那次「校验」请求就是默认学期课表页，直接拿来用、省一次往返。
        ? (_takeReusedSchedulePage() ??
              await _get(_courseUrl, referer: _courseUrl, label: '课表页（默认学期）'))
        : await _switchUndergraduateSemester(requestedSemester);
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);
    if (body.trim().isEmpty) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'parse_failed',
        step: '课表页返回空内容',
        detail: 'HTTP ${response.statusCode}',
      );
      throw Exception('课表页返回空内容。');
    }
    if (SchoolErrorPage.matches(body)) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'parse_failed',
        step: '课表页返回教务错误页',
        detail: 'HTTP ${response.statusCode}',
      );
      throw Exception(SchoolErrorPage.message);
    }

    final document = html_parser.parse(body);
    final dataList = document.querySelector('#dataList');
    // 网格先解析：明细表格缺失时它是唯一的兜底数据来源，等缺表之后再补救就晚了。
    final kbItems = _parseKbTable(document.outerHtml);
    if (dataList == null && kbItems.isEmpty) {
      final notice = extractPageNotice(document);
      _recordEvent(
        module: LogModule.parse,
        eventType: 'parse_failed',
        step: '课表页没有课表表格',
        detail: notice ?? '页面正文没有可用的提示文本',
      );
      throw Exception(notice == null ? '课表页已获取，但页面中没有课表表格。' : '教务系统提示：$notice');
    }
    if (dataList == null) {
      _recordEvent(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        step: '课表页缺少明细表格，按网格解析',
        detail: '网格解析出 ${kbItems.length} 个课块；周次与教师以网格为准',
      );
    }

    final studentName =
        document.querySelector('.Nsb_top_menu_nc')?.text.trim() ?? '未知';
    final semesterNames = _parseUndergraduateSemesterNames(document);
    final markedSemester = _parseUndergraduateSelectedSemester(
      document,
      preferred: requestedSemester.isEmpty ? null : requestedSemester,
    );
    if (requestedSemester.isNotEmpty &&
        markedSemester != null &&
        markedSemester != requestedSemester) {
      throw Exception('教务系统未切换到所选学期（当前仍为 $markedSemester），请稍后重试');
    }
    final selectedSemester =
        markedSemester ??
        (requestedSemester.isNotEmpty ? requestedSemester : '未知');

    final colorAssignments = <String, Color>{};
    final usedColorValues = <int>{};
    final sectionRangesByKey = dataList == null
        ? const <String, List<(int, int)>>{}
        : _parseDataListSectionMap(dataList);
    final courseInfoByKey = dataList == null
        ? const <String, _CourseListInfo>{}
        : _parseDataListCourseInfo(dataList);

    // 三份数据各补一块，缺一不可：
    // · 打印导出（xskb_print.do）：唯一给出精确周次（含单周调课）与集中实践
    //   的接口——网格会漏掉调课格子（例如 2026-2027-1 第 11 周周三第四大节的
    //   「11[单周]」调课，网格 21 周全无）；
    // · 明细列表（#dataList）：唯一给出精确小节（「星期一(2-3节)」）与
    //   课程号 / 学分的地方；
    // · 页面网格（#kbtable）：周次、教师、教室的兜底来源，还包含导出模板
    //   不画的中午（第 14 节）。
    // 导出不可用时同步不能失败：此时骨架退化成「网格 ∪ 明细列表」。
    final printExport = await _tryFetchSchedulePrintExport(selectedSemester);

    // 集中实践课名 → 实践周次。明细列表只写「全周」不写周次，周次要从
    // 打印导出的实践区取，否则补出来的实践块会铺到整学期每一周。
    final practiceWeeksByName = <String, List<int>>{
      for (final practice in printExport?.practices ?? <XlsPracticeCourse>[])
        _normalizeCourseName(practice.name): practice.weeks,
    };

    final blocks = _mergeScheduleSources(
      xlsLessons: printExport?.lessons ?? const <XlsScheduleLesson>[],
      gridItems: kbItems,
      sectionRangesByKey: sectionRangesByKey,
      courseInfoByKey: courseInfoByKey,
      practiceWeeksByName: practiceWeeksByName,
      colorAssignments: colorAssignments,
      usedColorValues: usedColorValues,
    );

    final courses = _dedupeCourses(_mergeContiguousCourses(blocks));
    final courseTitles = _uniqueTitles(courses.map((course) => course.title));
    final courseTeachers = dataList == null
        ? const <String, String>{}
        : _teachersOfDataList(dataList);
    final practiceCourses =
        printExport?.practices ?? const <XlsPracticeCourse>[];
    final source = printExport == null ? '明细列表+课表网格（无打印导出）' : '打印导出+明细列表+课表网格';
    _recordParsed(
      '解析课表',
      '学期 $selectedSemester（可选 ${semesterNames.length} 个） '
          '数据源 $source  '
          '${courseTitles.length} 门课程（原始 ${blocks.length} 个课块'
          '${printExport == null || printExport.practices.isEmpty ? '' : '，${printExport.practices.length} 门集中实践'}）：'
          '${_joinTitles(courseTitles)}',
      data: {
        'studentName': studentName,
        'semesterName': selectedSemester,
        'semesterNames': semesterNames,
        'source': source,
        'rawBlockCount': blocks.length,
        // 合并前的原始课块与合并去重后的课程都保留，便于对照哪一步丢了数据。
        'rawBlocks': blocks.map((block) => block.toJson()).toList(),
        'courses': courses.map((course) => course.toJson()).toList(),
        'courseTeachers': courseTeachers,
        'practiceCourses': practiceCourses
            .map((practice) => practice.toJson())
            .toList(),
      },
    );

    return ScheduleResult(
      studentName: studentName,
      semesterName: selectedSemester,
      courses: courses,
      semesterNames: semesterNames,
      // 课程号 → 教师取自列表表格：成绩页显示教师靠它，课表网格里的教师不可靠。
      courseTeachers: courseTeachers,
      // 集中实践课只出现在打印导出里（网格和明细列表都没有），
      // 没有具体节次，交由界面单独展示，不混进课时网格。
      practiceCourses: practiceCourses,
    );
  }

  /// 三源合一：把教务课表页上的三份数据拼成一份尽可能完整的课块列表。
  ///
  /// 骨架键是「规范化课程名 | 星期 | 大节」，取三者的**并集**：
  /// - 打印导出 [xlsLessons]：精确周次（含单周调课）、教室、教师；
  /// - 明细列表 [sectionRangesByKey]：精确小节、课程号与学分；
  /// - 页面网格 [gridItems]：周次 / 教师 / 教室的兜底，以及导出模板不画的
  ///   中午（第 14 节）。
  ///
  /// 字段优先级（高 → 低）：
  /// - 节次：明细列表 > 大节默认（只有这时才标「节次待确认」）
  /// - 周次：打印导出 > 页面网格 > 集中实践周次 > 未知（标「周次待确认」）
  /// - 教室 / 教师：打印导出 > 页面网格
  ///
  /// 打印导出不可用时 [xlsLessons] 为空，流程照样成立：骨架退化成
  /// 「网格 ∪ 明细列表」，只是周次要从网格里读、常常标成待确认。
  List<CourseBlockData> _mergeScheduleSources({
    required List<XlsScheduleLesson> xlsLessons,
    required List<_KbScheduleItem> gridItems,
    required Map<String, List<(int, int)>> sectionRangesByKey,
    required Map<String, _CourseListInfo> courseInfoByKey,
    required Map<String, List<int>> practiceWeeksByName,
    required Map<String, Color> colorAssignments,
    required Set<int> usedColorValues,
  }) {
    // 1) 三源各自按骨架键分组
    final lessonsByKey = <String, List<XlsScheduleLesson>>{};
    for (final lesson in xlsLessons) {
      final key = _scheduleKey(
        lesson.courseName,
        _dayName(lesson.dayIndex),
        _bigSectionName(lesson.bigSectionIndex),
      );
      lessonsByKey.putIfAbsent(key, () => []).add(lesson);
    }
    // 同一格可能挂多门课，也可能挂着**同一门课的多段不同周次**
    // （如周六晚上《AI大模型原理与应用》同时有「13(周)」和「14-19(周)」）。
    // 这些段落必须全部留下：只存第一条会把后面几段的周次整片吞掉。
    final gridByKey = <String, List<_KbScheduleItem>>{};
    for (final item in gridItems) {
      gridByKey
          .putIfAbsent(
            _scheduleKey(item.name, item.day, item.bigSection),
            () => <_KbScheduleItem>[],
          )
          .add(item);
    }

    // 2) 按「课程名 | 星期」归组：同一天的大节写法要在组内对齐
    final groupKeys = <String, List<String>>{};
    for (final key in <String>{
      ...lessonsByKey.keys,
      ...gridByKey.keys,
      ...sectionRangesByKey.keys,
    }) {
      final parts = key.split('|');
      if (parts.length != 3) continue;
      groupKeys.putIfAbsent('${parts[0]}|${parts[1]}', () => []).add(key);
    }

    final blocks = <CourseBlockData>[];
    final emitted = <String>{};
    var sectionRangeMisses = 0;
    final sectionRangeMissExamples = <String>[];
    var unknownDayDrops = 0;
    var unknownSectionDrops = 0;

    for (final group in groupKeys.entries) {
      final keys = group.value
        ..sort(
          (left, right) =>
              _bigSectionRank(left).compareTo(_bigSectionRank(right)),
        );
      final tableKeys = keys
          .where(sectionRangesByKey.containsKey)
          .toList(growable: false);

      // 明细列表是节次的权威。同一天里它只给了一个时段时，导出里落在该
      // 时段范围内的那些大节格子（集中实践「1-10 节」会把五大节都占上）
      // 统统并到这个键上，别让同一个时段出好几块。
      final dropped = <String>{};
      if (tableKeys.length == 1) {
        final target = tableKeys.single;
        final targetRanges = sectionRangesByKey[target];
        if (targetRanges != null && targetRanges.isNotEmpty) {
          final covered = unionSectionRange(targetRanges);
          final absorbed = <String>[];
          // 逐格求交，而不是要求整格落在明细时段内：明细给「1-9 节」时，
          // 导出画的第 8-10 节格子只有 8-9 在范围内，整格判定会拒绝吸收，
          // 同一段课就裂成两块。
          for (final key in keys) {
            if (key == target) continue;
            final bigRange = _sectionRangeForBigSection(key.split('|')[2]);
            if (bigRange == null) continue;
            if (math.min(bigRange.$2, covered.$2) <
                math.max(bigRange.$1, covered.$1)) {
              // 与明细时段完全没有重叠，是另一节课，保留成独立块。
              continue;
            }
            absorbed.add(key);
          }
          for (final key in absorbed) {
            final movedLessons = lessonsByKey.remove(key);
            if (movedLessons != null) {
              lessonsByKey.putIfAbsent(target, () => []).addAll(movedLessons);
            }
            // 网格条目一起并过去：只在网格里出现的格子（导出模板不画中午
            // 第 14 节）同样属于这一段课。target 自己已有网格项时以它为准。
            final movedGrid = gridByKey.remove(key);
            if (movedGrid != null) {
              gridByKey
                  .putIfAbsent(target, () => <_KbScheduleItem>[])
                  .addAll(movedGrid);
            }
            dropped.add(key);
          }
        }
      }

      for (final key in keys) {
        if (dropped.contains(key)) continue;
        final parts = key.split('|');
        final name = parts[0];
        final day = parts[1];
        final bigSection = parts[2];
        // 认不出星期就丢掉：画到错误的列上比不画更误导。
        final dayIndex = _dayIndex(day);
        if (dayIndex == null) {
          unknownDayDrops++;
          continue;
        }
        final lessons = lessonsByKey[key] ?? const <XlsScheduleLesson>[];
        final gridItemsOfKey = gridByKey[key] ?? const <_KbScheduleItem>[];
        // 补字段（分组名 / 教室 / 教师）用第一段；周次要逐段处理，见下方。
        final gridItem = gridItemsOfKey.isEmpty ? null : gridItemsOfKey.first;
        final tableRanges = sectionRangesByKey[key];

        // 节次：明细列表原话优先，包括「1-10 节」这种直接铺满全天的写法。
        (int, int)? range;
        if (tableRanges != null && tableRanges.isNotEmpty) {
          range = unionSectionRange(tableRanges);
        }
        if (range == null) {
          final bigRange = _sectionRangeForBigSection(bigSection);
          if (bigRange == null) {
            // 明细没给时段、大节名也认不出来：这块没有任何位置信息，
            // 落到 (1, 1) 只会盖住周一第 1 节的课。丢掉并计数。
            unknownSectionDrops++;
            continue;
          }
          range = bigRange;
          sectionRangeMisses++;
          if (sectionRangeMissExamples.length < 3) {
            sectionRangeMissExamples.add(
              lessons.isNotEmpty ? lessons.first.courseName : name,
            );
          }
        }
        final resolvedRange = range;

        final gridClassroom = gridItem?.classroom.trim() ?? '';
        final gridTeacher = gridItem?.teacher.trim() ?? '';
        final practiceWeeks = practiceWeeksByName[name];
        final hasPracticeWeeks =
            practiceWeeks != null && practiceWeeks.isNotEmpty;

        // 周次与随周次一起变的信息（单周调课可能换教室、换老师）。
        final variants =
            <
              ({
                List<int> weeks,
                bool weeksUnconfirmed,
                String classroom,
                String teacher,
              })
            >[];
        if (lessons.isNotEmpty) {
          for (final lesson in lessons) {
            variants.add((
              weeks: lesson.weeks.isEmpty ? _unknownWeeks() : lesson.weeks,
              weeksUnconfirmed: lesson.weeks.isEmpty,
              classroom: lesson.classroom.isEmpty
                  ? gridClassroom
                  : lesson.classroom,
              teacher: lesson.teacher.isEmpty ? gridTeacher : lesson.teacher,
            ));
          }
        }
        // 网格里同一格可能连着写同一门课的几段**不同周次**（周六晚上
        // 「13(周)」+「14-19(周)」就是这样）。打印导出有时只画其中一段，
        // 另一段就只存在于网格——不能因为「这格已经有导出的课了」而整段丢掉，
        // 否则那几周的课在 App 里彻底消失。
        //
        // 只在两个前提下补：① 这一格确实挂了多段（单段的格子与导出不一致时
        // 仍以导出为准，那是老规则）；② 还有导出没覆盖到的周次。
        final needsGridFallback = lessons.isEmpty && !hasPracticeWeeks;
        if (needsGridFallback || gridItemsOfKey.length > 1) {
          for (final item in gridItemsOfKey) {
            final weeks = _weeksFromGridText(item.weeks);
            if (weeks == null || weeks.isEmpty) continue;
            final remaining = _uncoveredWeeks(variants, weeks);
            if (remaining.isEmpty) continue;
            variants.add((
              weeks: remaining,
              weeksUnconfirmed: false,
              classroom: item.classroom.trim().isEmpty
                  ? gridClassroom
                  : item.classroom.trim(),
              teacher: item.teacher.trim().isEmpty
                  ? gridTeacher
                  : item.teacher.trim(),
            ));
          }
        }
        if (variants.isEmpty) {
          variants.add((
            weeks: hasPracticeWeeks ? practiceWeeks : _unknownWeeks(),
            weeksUnconfirmed: !hasPracticeWeeks,
            classroom: gridClassroom,
            teacher: gridTeacher,
          ));
        }

        // 标题要带上「分组名」，也就是教务的**分班**信息（高等数学（Ⅰ）-B、
        // 体育（Ⅲ）-橄榄球）。这一项只有课表网格「放大」后的完整格子
        // （`.kbcontent` 里的 `<font title='分组名'>`）才有：打印导出与明细列表
        // 都只给课程名。主数据源换成打印导出后曾直接取 `courseName`，分班后缀
        // 因此整片消失——学生看不出自己上的是 A 班还是 B 班。
        // 基础课名单独保留：成绩表只有它（不带分组后缀），分组名本身
        // 包住课名时（高等数学A）也只靠这份原始课名才能对上。
        final baseName = (lessons.isNotEmpty
                ? lessons.first.courseName
                : (gridItem?.name ?? name))
            .trim();
        final title = composeCourseTitle(
          name: baseName,
          groupName: gridItem?.groupName ?? '',
        );
        // 分班名单独留一份：备注 / 课程覆盖的稳定键要用「去掉分班后缀的课名
        // 主体」，只靠 title 反推的话，以后改了拼接规则就再也拆不开。
        final groupName = gridItem?.groupName.trim() ?? '';
        // 优先按时段取课程号/学分；同名课程不同课程号时，名称兜底索引不会
        // 建立，必须靠时段区分，不能退到课名乱配。
        final info =
            courseInfoByKey[_courseInfoSlotKey(key)] ?? courseInfoByKey[name];

        for (final variant in variants) {
          // 同一课程 + 同一天 + 同一段 + 同一批周次只出一个块：集中实践那条
          // 「1-10 节」会被好几个大节各写一遍，不去重就会叠好几层。
          final emitKey =
              '$name|$day|${resolvedRange.$1}-${resolvedRange.$2}'
              '|${variant.weeks.join(',')}';
          if (!emitted.add(emitKey)) continue;
          blocks.add(
            CourseBlockData(
              title: title,
              baseName: baseName,
              note: '',
              location: variant.classroom.isEmpty ? '未知' : variant.classroom,
              teacher: variant.teacher.isEmpty ? '未知' : variant.teacher,
              courseCode: info?.courseCode ?? '',
              credit: info?.credit ?? '',
              groupName: groupName,
              dayIndex: dayIndex,
              startSection: resolvedRange.$1 - 1,
              sectionCount: resolvedRange.$2 - resolvedRange.$1 + 1,
              color: allocateCourseColor(
                name,
                assignedColors: colorAssignments,
                usedColorValues: usedColorValues,
              ),
              activeWeeks: variant.weeks,
              weeksUnconfirmed: variant.weeksUnconfirmed,
              // 明细列表里真的没有这个时段时，节次只能按大节起点算，
              // 界面要如实标「节次待确认」。
              sectionRangeUnconfirmed: tableRanges == null,
            ),
          );
        }
      }
    }

    // 提示不能只躺在日志里：计入 WARN 告警流，诊断页与报告都能看见。
    if (sectionRangeMisses > 0) {
      final examples = sectionRangeMissExamples.join('、');
      _recordEvent(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        step: '课表节次范围不精确',
        detail:
            '明细列表里 $sectionRangeMisses 个时段没有精确小节写法，'
            '已按大节起点显示（$examples'
            '${sectionRangeMisses > sectionRangeMissExamples.length ? ' 等' : ''}）',
      );
    }
    if (unknownDayDrops > 0) {
      _recordEvent(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        step: '课表星期无法识别',
        detail: '$unknownDayDrops 个时段没解析出星期，已跳过（不会强行画到周一）',
      );
    }
    if (unknownSectionDrops > 0) {
      _recordEvent(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        step: '课表节次无法识别',
        detail: '$unknownSectionDrops 个时段既没有明细小节、大节名也认不出来，已跳过',
      );
    }
    return blocks;
  }

  /// 供测试直接跑「三源合一」，不用拼 HTML、不用联网。
  ///
  /// 入参刻意用简单类型（record / Map），把私有的 [_KbScheduleItem]、
  /// [_CourseListInfo] 挡在测试外面。
  @visibleForTesting
  List<CourseBlockData> debugMergeScheduleSources({
    List<XlsScheduleLesson> xlsLessons = const [],
    List<
          ({
            String name,
            String day,
            String bigSection,
            String weeks,
            String classroom,
            String teacher,
            String groupName,
          })
        >
        gridItems =
        const [],
    Map<String, List<(int, int)>> sectionRangesByKey = const {},
    Map<String, ({String courseCode, String credit})> courseInfoByName =
        const {},
    Map<String, ({String courseCode, String credit})> courseInfoByKey =
        const {},
    Map<String, List<int>> practiceWeeksByName = const {},
  }) {
    return _mergeScheduleSources(
      xlsLessons: xlsLessons,
      gridItems: [
        for (final item in gridItems)
          _KbScheduleItem(
            name: item.name,
            groupName: item.groupName,
            day: item.day,
            bigSection: item.bigSection,
            weeks: item.weeks,
            classroom: item.classroom,
            teacher: item.teacher,
          ),
      ],
      sectionRangesByKey: sectionRangesByKey,
      courseInfoByKey: {
        for (final entry in courseInfoByName.entries)
          entry.key: _CourseListInfo(
            courseCode: entry.value.courseCode,
            credit: entry.value.credit,
          ),
        for (final entry in courseInfoByKey.entries)
          entry.key: _CourseListInfo(
            courseCode: entry.value.courseCode,
            credit: entry.value.credit,
          ),
      },
      practiceWeeksByName: practiceWeeksByName,
      colorAssignments: {},
      usedColorValues: {},
    );
  }

  /// 课表卡片标题 = 课程名 + 分组名（教务里的**分班**信息）。
  ///
  /// 分班信息只存在于课表页网格「放大」后的完整格子里
  /// （`.kbcontent` 的 `<font title='分组名'>`，实测取值就是 `A` / `B` /
  /// `游泳1` / `橄榄球`），打印导出与明细列表都只有课程名。因此必须从网格补，
  /// 否则「高等数学（Ⅰ）-B」会退化成「高等数学（Ⅰ）」，学生看不出自己在哪个班。
  ///
  /// 三种写法都要照顾到：
  /// - 分组名是纯后缀（`高等数学（Ⅰ）` + `B`）→ `高等数学（Ⅰ）-B`；
  /// - 分组名已把课程名包进去（`高等数学（Ⅰ）A`）→ 直接用分组名，别拼成
  ///   `高等数学（Ⅰ）-高等数学（Ⅰ）A`；
  /// - 课程名本身已带这段后缀 → 保持原样，不重复拼。
  @visibleForTesting
  static String composeCourseTitle({
    required String name,
    String groupName = '',
  }) {
    final base = name.trim();
    final group = groupName.trim();
    if (group.isEmpty || group == base) return base;
    if (base.isEmpty) return group;
    if (base.contains(group)) return base;
    if (group.contains(base)) return group;
    return '$base-$group';
  }

  /// 明细列表的多段写法收成一段：取最小起点与最大终点。
  ///
  /// 有意保留「铺满」语义：集中实践在明细列表里就是「1-10 节」，单双周拆成
  /// 两段的课（单周 1-2 节、双周 2-3 节）收成 1-3 节也正好落回大节范围。
  @visibleForTesting
  static (int, int) unionSectionRange(List<(int, int)> ranges) {
    var start = ranges.first.$1;
    var end = ranges.first.$2;
    for (final range in ranges) {
      if (range.$1 < start) start = range.$1;
      if (range.$2 > end) end = range.$2;
    }
    return (start, end);
  }

  /// 网格格子里的周次文本（如「9-12(周)」「11[单周]」）→ 周次集合。
  /// 文本缺失或写着「未知」时返回 null，表示这一源给不出周次。
  List<int>? _weeksFromGridText(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty || text.contains('未知')) return null;
    final weeks = _parseWeeks(text);
    return weeks.isEmpty ? null : weeks;
  }

  /// 骨架键在大节上的先后，只用于让同一天多个时段的输出顺序稳定。
  int _bigSectionRank(String key) {
    final parts = key.split('|');
    if (parts.length != 3) return 99;
    final index = _bigSectionNames.indexOf(parts[2]);
    return index >= 0 ? index : _bigSectionNames.length;
  }

  static const _semesterSelectSelector = 'select[name="xnxq01id"] option';

  /// 拉取并解析「课表打印导出」（`xskb_print.do`，BIFF8 .xls）。
  ///
  /// 打印导出是教务系统唯一同时给出「课程 + 时间 + 周次 + 教室」且包含
  /// 单周调课的数据源（页面网格会漏掉调课格子），因此是同步课表的主数据源。
  ///
  /// 只请求 `zc` 为空的一份：导出本身就带每块的周次标注；指定周次反而会把
  /// 该周没课的格子整格隐藏（实测 zc=11 的导出比 zc=空 少了两段课）。
  ///
  /// 返回 null 表示这次导出不可用（响应非 xls / 解析失败），调用方应回退
  /// 到网格解析——导出是增强，不能成为同步的失败点。会话失效时教务同样
  /// 返回 200 + 登录页，xls 解析的魔数校验会识别出来并走这条回退路径。
  Future<XlsScheduleData?> _tryFetchSchedulePrintExport(String semester) async {
    if (semester.isEmpty || semester == '未知') {
      return null;
    }
    try {
      final response = await _post(
        _withQueryParameter(_schedulePrintUrl, 'xnxq01id', semester),
        referer: _courseUrl,
        fields: {'xnxq01id': semester, 'zc': ''},
        label: '课表打印导出',
      );
      if (response.statusCode != 200) {
        _recordEvent(
          module: LogModule.parse,
          eventType: 'schedule_print_fallback',
          step: '打印导出不可用',
          detail: 'HTTP ${response.statusCode}，本次课表回退网格解析',
        );
        return null;
      }
      // 注意不能走 _decodeResponseBody：那是按文本解码，会把二进制 xls 打碎。
      final data = parseScheduleXls(response.bodyBytes);
      _recordEvent(
        module: LogModule.parse,
        eventType: 'decision',
        step: '打印导出解析成功',
        detail:
            '本次课表以三源合一构建（${data.lessons.length} 个导出课块、'
            '${data.practices.length} 门集中实践，另叠加明细列表与页面网格）',
      );
      return data;
    } catch (error) {
      // 打印导出任何失败（网络波动、教务改版、会话刚过期返回登录页）都不
      // 影响同步：回退网格解析。解析器抛的 FormatException 带具体原因。
      _recordEvent(
        module: LogModule.parse,
        eventType: 'schedule_print_fallback',
        step: '打印导出解析失败',
        detail: '$error，本次课表回退网格解析',
      );
      return null;
    }
  }

  /// 大节序号 → 页面用语（与网格表头一致，供明细列表补漏时的键比对）。
  static const _bigSectionNames = ['第一大节', '第二大节', '第三大节', '第四大节', '第五大节'];

  String _bigSectionName(int bigSectionIndex) =>
      bigSectionIndex >= 0 && bigSectionIndex < _bigSectionNames.length
      ? _bigSectionNames[bigSectionIndex]
      : '';

  /// 星期序号 → 页面用语（0 = 星期一）。
  static const _dayNames = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];

  String _dayName(int dayIndex) =>
      dayIndex >= 0 && dayIndex < _dayNames.length ? _dayNames[dayIndex] : '';

  /// 解析课表页可选学期。有 value 属性时以 value 为准（空 value 视为占位项丢弃），
  /// 没有 value 属性时退回选项文本。
  List<String> _parseUndergraduateSemesterNames(dom.Document document) {
    final options = document.querySelectorAll(_semesterSelectSelector);
    final values = <String>[];
    final texts = <String>[];
    final seenValues = <String>{};
    final seenTexts = <String>{};
    for (final option in options) {
      final attribute = option.attributes['value'];
      if (attribute != null) {
        final value = attribute.trim();
        if (value.isEmpty) continue;
        if (seenValues.add(value)) values.add(value);
        continue;
      }
      final text = option.text.trim();
      if (text.isEmpty) continue;
      if (seenTexts.add(text)) texts.add(text);
    }
    if (values.isEmpty) return texts;
    return values;
  }

  /// 解析课表页当前生效学期。兼容 `selected`、`selected="selected"` 等写法，
  /// 找不到标记时返回 null，由调用方退回请求的学期。页面若标记了多个选项，
  /// 优先采用 [preferred] 指定的学期，避免误判成“切换未生效”。
  String? _parseUndergraduateSelectedSemester(
    dom.Document document, {
    String? preferred,
  }) {
    final options = document.querySelectorAll(_semesterSelectSelector);
    String? fallback;
    for (final option in options) {
      final selected = option.attributes['selected'];
      if (selected == null || selected.toLowerCase() == 'false') continue;
      // 带空 value 的占位项（如“请选择”）不代表任何学期。
      final value = _optionValue(option);
      if (value.isEmpty) continue;
      if (preferred != null && value == preferred) {
        return value;
      }
      fallback ??= value;
    }
    return fallback;
  }

  /// 切换本科课表学期。
  ///
  /// 课表页的 `Form1` 除 `xnxq01id` 外还有 `zc`（周次）、`demo`、`cj0701id`、
  /// `pageIndex` 等字段，只提交学期字段会被教务系统当作不完整请求处理，
  /// 表现为“点了没反应”。这里先取一次表单结构，再按浏览器的方式整体提交。
  /// 把教务会话的「当前学期」切回 [semester]，只切不解析。
  ///
  /// 学期报告要临时读取别的学期，而教务把学期存在**服务端会话**里：拉完别的
  /// 学期必须切回来，否则后面默认学期的请求（成绩、考试、后台刷新）会拿到错的
  /// 数据。研究生门户没有这个切换表单，直接返回。
  Future<void> restoreScheduleSemester(String semester) async {
    final value = semester.trim();
    if (value.isEmpty || isGraduatePortal) return;
    await _switchUndergraduateSemester(value);
  }

  Future<http.Response> _switchUndergraduateSemester(String semester) async {
    final baseResponse = await _get(
      _courseUrl,
      referer: _courseUrl,
      label: '课表页（读取表单）',
    );
    final baseBody = _decodeResponseBody(baseResponse.bodyBytes);
    _ensureLoggedIn(baseBody, response: baseResponse);
    final fields =
        _buildUndergraduateScheduleFormFields(baseBody, semester) ??
        <String, String>{'xnxq01id': semester};
    // 学期同时放进查询串，兼容服务端从 URL 取参数的实现。
    return _post(
      _withQueryParameter(_courseUrl, 'xnxq01id', semester),
      referer: _courseUrl,
      fields: fields,
      label: '切换学期 → $semester',
    );
  }

  /// 提取课表页表单字段。返回 null 表示页面结构不符合预期。
  Map<String, String>? _buildUndergraduateScheduleFormFields(
    String body,
    String semester,
  ) {
    if (body.trim().isEmpty) {
      return null;
    }
    final document = html_parser.parse(body);
    dom.Element? form;
    for (final candidate in document.querySelectorAll('form')) {
      if (candidate.querySelector('select[name="xnxq01id"]') != null) {
        form = candidate;
        break;
      }
    }
    if (form == null) {
      return null;
    }

    final fields = <String, String>{};
    for (final input in form.querySelectorAll('input')) {
      final name = input.attributes['name']?.trim() ?? '';
      if (name.isEmpty) {
        continue;
      }
      final type = (input.attributes['type'] ?? 'text').toLowerCase();
      if (const {'submit', 'button', 'reset', 'file', 'image'}.contains(type)) {
        continue;
      }
      if (type == 'checkbox' || type == 'radio') {
        if (!input.attributes.containsKey('checked')) {
          continue;
        }
        fields[name] = input.attributes['value'] ?? 'on';
        continue;
      }
      fields[name] = input.attributes['value'] ?? '';
    }
    for (final select in form.querySelectorAll('select')) {
      final name = select.attributes['name']?.trim() ?? '';
      if (name.isEmpty) {
        continue;
      }
      final options = select.querySelectorAll('option');
      String? selected;
      for (final option in options) {
        if (option.attributes.containsKey('selected')) {
          selected = _optionValue(option);
          break;
        }
      }
      fields[name] =
          selected ?? (options.isEmpty ? '' : _optionValue(options.first));
    }
    for (final textarea in form.querySelectorAll('textarea')) {
      final name = textarea.attributes['name']?.trim() ?? '';
      if (name.isEmpty) {
        continue;
      }
      fields[name] = textarea.text;
    }

    // 客户端自己按周次筛选，始终请求整学期课表。
    if (fields.containsKey('zc')) {
      fields['zc'] = '';
    }
    fields['xnxq01id'] = semester;
    return fields;
  }

  String _optionValue(dom.Element option) {
    final attribute = option.attributes['value'];
    if (attribute != null) {
      return attribute.trim();
    }
    return option.text.trim();
  }

  String _withQueryParameter(String url, String key, String value) {
    final uri = Uri.parse(url);
    return uri
        .replace(queryParameters: {...uri.queryParameters, key: value})
        .toString();
  }

  Future<List<ExamEntry>> fetchExams({
    required String semesterName,
    bool jitter = false,
  }) {
    if (isDemoSession) {
      return Future.value(DemoData.exams(_demoSession!));
    }
    return _withSessionRecovery(
      () => _fetchExams(semesterName: semesterName),
      label: '考试安排',
      jitter: jitter,
    );
  }

  /// 从教务处「教学周历」查询某学期第 1 周周一的日期。
  ///
  /// 教学周历页面上通常只有「月-日」而没有年份，这里由学期标识补全年份：
  /// `2026-2027-1`（秋季学期）的第 1 周在 2026 年，`2026-2027-2`（春季学期）
  /// 在 2027 年，见 [inferAcademicYearForTerm]。页面若给出完整日期则直接采用。
  ///
  /// 返回 null 表示「教务处暂时提供不了」：研究生门户、会话失效、页面改版、
  /// 该学期没有数据都属于这种情况；调用方按“没有这个来源”处理，不区分原因。
  Future<DateTime?> fetchSemesterStartDateFromJxzl({
    required String semesterName,
  }) {
    if (isDemoSession) {
      return Future.value(_demoSession!.semesterStartDate);
    }
    return _withSessionRecovery(
      () => _fetchSemesterStartDateFromJxzl(semesterName: semesterName),
      label: '教学周历',
    );
  }

  Future<DateTime?> _fetchSemesterStartDateFromJxzl({
    required String semesterName,
  }) async {
    if (isGraduatePortal) return null;
    final term = semesterName.trim();
    if (term.isEmpty) return null;

    final response = await _get(_jxzlUrl, referer: _jxzlUrl, label: '教学周历页');
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);

    var document = html_parser.parse(body);
    final marked = _parseUndergraduateSelectedSemester(
      document,
      preferred: term,
    );
    if (marked != term) {
      // 学期还没在教学周历发布（下拉框里没有）→ 直接放弃：强行的切换提交
      // 只会让页面停在默认学期上，把别的学期的日期张冠李戴到本学期头上。
      final hasOption = document
          .querySelectorAll('select[name="xnxq01id"] option')
          .any((option) => _optionValue(option) == term);
      if (!hasOption) {
        _recordParsed('解析教学周历', '教学周历下拉框中尚无 $term，放弃解析');
        return null;
      }
      // 切换学期：与课表页同一套做法——取整份表单整体提交，只提交学期字段
      // 会被强智系统当作不完整请求丢弃；学期同时放进查询串兜底。
      final fields =
          _buildUndergraduateScheduleFormFields(body, term) ??
          <String, String>{'xnxq01id': term};
      final switchResponse = await _post(
        _withQueryParameter(_jxzlUrl, 'xnxq01id', term),
        referer: _jxzlUrl,
        fields: fields,
        label: '教学周历切换学期 → $term',
      );
      final switchBody = _decodeResponseBody(switchResponse.bodyBytes);
      _ensureLoggedIn(switchBody, response: switchResponse);
      document = html_parser.parse(switchBody);
      // 切换没生效（服务端拒绝了该学期）同样视为"没有这个学期"。
      final switched = _parseUndergraduateSelectedSemester(
        document,
        preferred: term,
      );
      if (switched != term) {
        _recordParsed('解析教学周历', '教学周历未能切换到 $term，放弃解析');
        return null;
      }
    }

    final date = parseJxzlFirstWeekStartDate(document.outerHtml, term);
    _recordParsed(
      '解析教学周历',
      date == null
          ? '未从页面解析到 $term 第 1 周的起始日期'
          : '$term 第 1 周周一：${formatSemesterDate(date)}',
      data: {
        'term': term,
        'firstWeekStart': date == null ? null : formatSemesterDate(date),
        'firstWeekStartIso': date?.toIso8601String(),
      },
    );
    return date;
  }

  Future<List<ExamEntry>> _fetchExams({required String semesterName}) async {
    if (isGraduatePortal) {
      return _fetchGraduateExams(semesterName: semesterName);
    }
    if (semesterName.trim().isEmpty) {
      return const [];
    }

    final response = await _postForm(
      _examUrl,
      referer: _examUrl,
      fields: {'xnxqid': semesterName},
      label: '考试安排（$semesterName）',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);

    final document = html_parser.parse(body);
    final table = document.querySelector('#dataList');
    if (table == null) {
      return const [];
    }

    final rows = table.querySelectorAll('tr');
    if (rows.length <= 1) {
      return const [];
    }

    final entries = <ExamEntry>[];
    for (final row in rows.skip(1)) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 7) {
        continue;
      }
      entries.add(
        ExamEntry(
          semester: semesterName,
          courseCode: _cellText(cells, 2),
          courseName: _cellText(cells, 3),
          examTime: _cellText(cells, 4),
          examRoom: _cellText(cells, 5),
          seatNumber: _cellText(cells, 6),
        ),
      );
    }

    entries.sort((left, right) => left.examTime.compareTo(right.examTime));
    _recordParsed(
      '解析考试安排',
      '学期 $semesterName  ${entries.length} 条：'
          '${_joinTitles(_uniqueTitles(entries.map((entry) => entry.examTime.isEmpty ? entry.title : '${entry.title}(${entry.examTime})')))}',
      data: entries.map((entry) => entry.toJson()).toList(),
    );
    return entries;
  }

  Future<List<ExamEntry>> _fetchGraduateExams({
    required String semesterName,
  }) async {
    final examUrl = _graduateExamQueryUrl;
    if (examUrl == null || examUrl.isEmpty) {
      return const [];
    }

    var response = await _get(examUrl, referer: examUrl, label: '考试安排（研究生）');
    var body = _decodeResponseBody(response.bodyBytes);
    _ensureGraduateLoggedIn(body);
    if (SchoolErrorPage.matches(body)) {
      throw Exception(SchoolErrorPage.message);
    }
    var document = html_parser.parse(body);

    final term = semesterName.trim();
    if (term.isNotEmpty) {
      final selectedText = _graduateSelectedSemesterText(
        document,
        selectId: _graduateExamSelectId,
      );
      final optionValue = _graduateSemesterValueByLabel(
        document,
        term,
        selectId: _graduateExamSelectId,
      );
      if (optionValue != null &&
          term != selectedText &&
          optionValue !=
              _graduateSelectedSemesterValue(
                document,
                selectId: _graduateExamSelectId,
              )) {
        response = await _postForm(
          examUrl,
          referer: examUrl,
          fields: _buildGraduateSemesterPostFields(
            document,
            optionValue,
            selectName: _graduateExamSelectName,
          ),
          label: '考试安排（研究生，切换学期）',
        );
        body = _decodeResponseBody(response.bodyBytes);
        _ensureGraduateLoggedIn(body);
        if (SchoolErrorPage.matches(body)) {
          throw Exception(SchoolErrorPage.message);
        }
        document = html_parser.parse(body);
      }
    }

    final table = document.querySelector('#ctl00_contentParent_dgData');
    final rows = table?.querySelectorAll('tr') ?? const <dom.Element>[];
    final headerCells = rows.isNotEmpty
        ? rows.first.querySelectorAll('th, td')
        : const <dom.Element>[];
    final columnIndex = <String, int>{};
    for (var i = 0; i < headerCells.length; i++) {
      final name = _normalizeWhitespace(headerCells[i].text);
      if (name.isNotEmpty) {
        columnIndex[name] = i;
      }
    }

    final selectedSemester =
        _graduateSelectedSemesterText(
          document,
          selectId: _graduateExamSelectId,
        ) ??
        term;
    final entries = <ExamEntry>[];
    for (final row in rows.skip(1)) {
      final cells = row.querySelectorAll('td');
      if (cells.isEmpty) {
        continue;
      }
      String cell(String name) {
        final index = columnIndex[name];
        if (index == null || index >= cells.length) {
          return '';
        }
        return _normalizeWhitespace(
          cells[index].text.replaceAll('\u00a0', ' '),
        );
      }

      final courseName = cell('考试课程');
      if (courseName.isEmpty) {
        continue;
      }
      entries.add(
        ExamEntry(
          semester: selectedSemester,
          courseCode: '',
          courseName: courseName,
          examTime: _normalizeGraduateExamTime(cell('考试日期'), cell('考试时间')),
          examRoom: cell('考试地点'),
          // 页面这一列是「考场人数」，不是本人座位号。座位号只能按学号向
          // 考试信息服务查询，见 _applyExamSeatNumbers。
          seatNumber: '',
        ),
      );
    }

    entries.sort((left, right) => left.examTime.compareTo(right.examTime));
    final seated = await _applyExamSeatNumbers(
      entries,
      semesterName: selectedSemester,
    );
    _recordParsed(
      '解析考试安排（研究生）',
      '学期 $selectedSemester  ${seated.length} 条：'
          '${_joinTitles(_uniqueTitles(seated.map((entry) => entry.examTime.isEmpty ? entry.title : '${entry.title}(${entry.examTime})')))}',
    );
    return seated;
  }

  /// 研究生考试座位号填充与补充。
  ///
  /// 研究生门户的考试页只给考场与考场人数，没有本人座位号；而且它只收录
  /// 统一排考的课程，像综合英语这类由研究生院官网发通知、附签到单的考试并
  /// 不在门户页面里。座位号与这些「门户没收录的考试」都来自考试信息服务
  /// （按学号查询），匹配键是「日期 + 归一课程名」：
  ///
  /// - 命中门户已有考试的：补座位号、空教室、原文链接；
  /// - 命中但门户没有的：新增一条考试（课程名、时间、教室、座位号都来自座位记录）。
  ///
  /// 任一环节失败都原样返回，不阻断考试列表。
  Future<List<ExamEntry>> _applyExamSeatNumbers(
    List<ExamEntry> entries, {
    String semesterName = '',
  }) async {
    final sid = _activeUsername?.trim() ?? '';
    if (sid.isEmpty) {
      return entries;
    }
    final service = _examInfoService;
    if (!service.isConfigured) {
      return entries;
    }
    final hits = await service.fetchSeats(sid);
    if (hits == null || hits.isEmpty) {
      return entries;
    }
    final filled = <ExamEntry>[];
    final usedHits = <ExamSeatHit>{};
    var matched = 0;
    for (final entry in entries) {
      final date = _examDateOf(entry.examTime);
      final course = ExamSeatHit.normalizeCourseName(entry.courseName);
      ExamSeatHit? hit;
      for (final candidate in hits) {
        if (candidate.matches(date: date, normalizedCourse: course)) {
          hit = candidate;
          break;
        }
      }
      if (hit == null || hit.seat.isEmpty) {
        filled.add(entry);
        continue;
      }
      matched++;
      usedHits.add(hit);
      filled.add(
        entry.copyWith(
          seatNumber: hit.seat,
          examRoom: entry.examRoom.isEmpty ? hit.room : entry.examRoom,
          noticeUrl: hit.noticeUrl,
          sourceUrl: hit.sourceUrl,
        ),
      );
    }

    // 门户没收录的考试（例如研究生院官网通知的英语考试）：座位记录里已
    // 带齐课程名、日期时段、教室与座位号，直接补成考试条目。
    final semester = semesterName.trim();
    var added = 0;
    for (final hit in hits) {
      if (usedHits.contains(hit)) {
        continue;
      }
      final course = hit.course.trim();
      final date = hit.examDate.trim();
      if (course.isEmpty || date.isEmpty) {
        continue;
      }
      // 已经有一条同日期同课程的条目（例如教室/名称略有差异未命中）就跳过，
      // 避免同一场考试列两次。
      final normalized = ExamSeatHit.normalizeCourseName(course);
      final exists = filled.any(
        (entry) =>
            _examDateOf(entry.examTime) == date &&
            ExamSeatHit.normalizeCourseName(entry.courseName) == normalized,
      );
      if (exists) {
        continue;
      }
      added++;
      filled.add(
        ExamEntry(
          semester: semester,
          courseCode: '',
          courseName: course,
          examTime: hit.examTimeText,
          examRoom: hit.room,
          seatNumber: hit.seat,
          noticeUrl: hit.noticeUrl,
          sourceUrl: hit.sourceUrl,
        ),
      );
    }

    if (added > 0) {
      filled.sort((left, right) => left.examTime.compareTo(right.examTime));
    }
    _recordParsed(
      '查询考试座位号',
      matched == 0 && added == 0
          ? '学号 $sid 未匹配到座位记录'
          : '学号 $sid 匹配 $matched/${entries.length} 条，补充 $added 场门户未收录的考试',
    );
    return filled;
  }

  /// 从 `YYYY-MM-DD HH:MM~HH:MM` 取出补零后的日期部分。
  String _examDateOf(String examTime) {
    final match = RegExp(
      r'^\s*(\d{4})-(\d{1,2})-(\d{1,2})',
    ).firstMatch(examTime);
    if (match == null) {
      return '';
    }
    final month = int.tryParse(match.group(2) ?? '');
    final day = int.tryParse(match.group(3) ?? '');
    if (month == null || day == null) {
      return '';
    }
    return '${match.group(1)}-${month.toString().padLeft(2, '0')}-'
        '${day.toString().padLeft(2, '0')}';
  }

  /// 把研究生考试页拆成两列的日期与时段拼成通用时间文本。
  ///
  /// [parseExamTimeRange] 要求 `YYYY-MM-DD HH:MM~HH:MM`，研究生页给的是
  /// `2026-12-13` 与 `上午 8:25-10:25`，这里去掉中文时段前缀并补零。
  /// 解析不出时段时保留原文，由 [parseExamTimeRange] 按「只有日期」兜底。
  String _normalizeGraduateExamTime(String date, String time) {
    final normalizedDate = date.trim();
    final normalizedTime = time.trim();
    if (normalizedDate.isEmpty) {
      return normalizedTime;
    }
    if (normalizedTime.isEmpty) {
      return normalizedDate;
    }

    final match = RegExp(
      r'(上午|下午|晚上)?\s*(\d{1,2}):(\d{2})\s*[-~～—]\s*(\d{1,2}):(\d{2})',
    ).firstMatch(normalizedTime);
    if (match == null) {
      return '$normalizedDate $normalizedTime';
    }

    int hour(String? raw) {
      final value = int.tryParse(raw ?? '') ?? 0;
      final period = match.group(1) ?? '';
      if ((period == '下午' || period == '晚上') && value < 12) {
        return value + 12;
      }
      return value;
    }

    final startHour = hour(match.group(2)).toString().padLeft(2, '0');
    final endHour = hour(match.group(4)).toString().padLeft(2, '0');
    return '$normalizedDate $startHour:${match.group(3)}~$endHour:${match.group(5)}';
  }

  Future<String> fetchFreeClassroomsRawHtml({
    required String semesterName,
    required String campusCode,
    required int week,
    required int weekday,
  }) {
    if (isDemoSession) {
      return Future.value('<html><body>本地演示模式</body></html>');
    }
    return _withSessionRecovery(
      () => _fetchFreeClassroomsRawHtml(
        semesterName: semesterName,
        campusCode: campusCode,
        week: week,
        weekday: weekday,
      ),
      label: '空闲教室',
    );
  }

  Future<String> _fetchFreeClassroomsRawHtml({
    required String semesterName,
    required String campusCode,
    required int week,
    required int weekday,
  }) async {
    if (isGraduatePortal) {
      throw Exception('研究生暂不支持空闲教室查询');
    }
    if (semesterName.trim().isEmpty) {
      throw Exception('当前学期信息缺失，请先同步课表');
    }

    final response = await _postForm(
      _freeClassroomUrl,
      referer: _freeClassroomUrl,
      fields: {
        'typewhere': 'jszq',
        'xnxqh': semesterName,
        'xqbh': campusCode,
        'jxqbh': '',
        'jxlbh': '',
        'jsbh': '',
        'jszt': '',
        'jc': '',
        'jc2': '',
        'bjfh': '>',
        'rnrs': '0',
        'zc': week.toString(),
        'zc2': week.toString(),
        'xq': weekday.toString(),
        'xq2': weekday.toString(),
      },
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body);
    return body;
  }

  Future<List<FreeClassroomEntry>> fetchFreeClassrooms({
    required String semesterName,
    required String campusCode,
    required int week,
    required int weekday,
  }) async {
    if (isDemoSession) {
      return DemoData.freeClassrooms();
    }
    final body = await fetchFreeClassroomsRawHtml(
      semesterName: semesterName,
      campusCode: campusCode,
      week: week,
      weekday: weekday,
    );
    return parseFreeClassroomsHtml(body);
  }

  /// 教学楼列表（`getJxlByAjax`）：按校区返回，`dm` 才是查询用的楼栋编号。
  Future<List<ClassroomBuilding>> fetchClassroomBuildings({
    required String campusCode,
  }) {
    if (isDemoSession) {
      return Future.value(DemoData.classroomBuildings(campusCode));
    }
    return _withSessionRecovery(() async {
      final response = await _postForm(
        _classroomBuildingsUrl,
        referer: _classroomSchedulePageUrl,
        fields: {'xqid': campusCode},
        label: '教室课表-教学楼列表',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      _ensureLoggedIn(body, response: response);
      final decoded = jsonDecode(body);
      if (decoded is! List) return const <ClassroomBuilding>[];
      final buildings = <ClassroomBuilding>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final id = (item['dm'] ?? '').toString().trim();
        final name = (item['dmmc'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty) continue;
        buildings.add(ClassroomBuilding(id: id, name: name));
      }
      _recordParsed(
        '解析教学楼列表',
        '校区 $campusCode  ${buildings.length} 栋：'
            '${_joinTitles(buildings.map((building) => building.name).toList())}',
        data: {
          'campusCode': campusCode,
          'buildings': buildings.map((building) => building.toJson()).toList(),
        },
      );
      return buildings;
    }, label: '教室课表-教学楼列表');
  }

  /// 整栋教学楼某一周的**全周**课表（`xq=1..7`）。
  ///
  /// 教务只支持按教学楼查询，但支持按节次收窄（`jc1`/`jc2` 为 1~13 小节）。
  /// [sectionStart] / [sectionEnd] 为 null 表示该侧不限，此时整楼所有有排课的
  /// 教室都会返回；限定节次后响应体积明显变小，列表也不再用不到的格子。
  Future<List<ClassroomCourseEntry>> fetchClassroomSchedule({
    required String semesterName,
    required String campusCode,
    required String buildingId,
    required int week,
    int? sectionStart,
    int? sectionEnd,
  }) {
    if (isDemoSession) {
      return Future.value(
        DemoData.classroomSchedule(buildingId: buildingId, week: week),
      );
    }
    if (isGraduatePortal) {
      throw Exception('研究生暂不支持教室课表查询');
    }
    if (semesterName.trim().isEmpty) {
      throw Exception('当前学期信息缺失，请先同步课表');
    }
    return _withSessionRecovery(() async {
      final response = await _postForm(
        _classroomScheduleUrl,
        referer: _classroomSchedulePageUrl,
        fields: {
          'xnxqh': semesterName,
          'skyx': '',
          'xqid': campusCode,
          'jzwid': buildingId,
          'zc1': week.toString(),
          'zc2': week.toString(),
          'xq': '1',
          'xq2': '7',
          // 空串 = 不限；与教务表单的「请选择」等价。
          'jc1': sectionStart?.toString() ?? '',
          'jc2': sectionEnd?.toString() ?? '',
        },
        label: '教室课表',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      _ensureLoggedIn(body, response: response);
      final entries = parseClassroomScheduleHtml(body);
      _recordParsed(
        '解析教室课表',
        '学期 $semesterName  校区 $campusCode  楼栋 $buildingId  第 $week 周  '
            '节次 ${sectionStart ?? '-'}~${sectionEnd ?? '-'}  '
            '${_uniqueTitles(entries.map((entry) => entry.roomName)).length} 间教室'
            '（${entries.length} 个课程格）',
        data: {
          'semesterName': semesterName,
          'campusCode': campusCode,
          'buildingId': buildingId,
          'week': week,
          'sectionStart': sectionStart,
          'sectionEnd': sectionEnd,
          'entries': entries.map((entry) => entry.toJson()).toList(),
        },
      );
      return entries;
    }, label: '教室课表');
  }

  /// `#kbtable` 网格：每行一间教室，后面是 7 天 × 6 个节次组的 42 个数据列。
  ///
  /// 只包含**有排课**的教室——没有课的教室不会出现在响应里，这一点不能拿来
  /// 判断教室是否空闲。
  @visibleForTesting
  static List<ClassroomCourseEntry> parseClassroomScheduleHtml(String html) {
    final document = html_parser.parse(html);
    final table = document.querySelector('#kbtable');
    if (table == null) {
      return const [];
    }

    final entries = <ClassroomCourseEntry>[];
    for (final row in table.querySelectorAll('tr')) {
      final cells = row.querySelectorAll('td');
      // 表头两行：第一行只有 th，第二行首列是「教室\节次」。
      if (cells.length < 2) {
        continue;
      }
      final roomName = _normalizeWhitespaceStatic(
        cells.first.text.replaceAll('\u00a0', ' '),
      );
      if (roomName.isEmpty || roomName.contains('教室')) {
        continue;
      }
      for (var column = 0; column < cells.length - 1; column++) {
        final contents = cells[column + 1].querySelectorAll(
          '.kbcontent1, .kbcontent',
        );
        for (final content in contents) {
          final entry = _parseClassroomCourseCell(
            roomName: roomName,
            dataColumnIndex: column,
            innerHtml: content.innerHtml,
          );
          if (entry != null) {
            entries.add(entry);
          }
        }
      }
    }
    return entries;
  }

  /// 教室课表的一个课程格：课程名 / 教师 / (周次) / 班级。
  ///
  /// 段序与按课程名查询不同（那边第一段是班级），所以不能共用那个解析函数；
  /// 周次偶尔会和教师挤在同一段，这里一并兜住。
  static ClassroomCourseEntry? _parseClassroomCourseCell({
    required String roomName,
    required int dataColumnIndex,
    required String innerHtml,
  }) {
    final segments = _splitCourseLocationSegments(innerHtml);
    if (segments.isEmpty) {
      return null;
    }
    final courseName = segments[0];
    if (courseName.isEmpty) {
      return null;
    }

    var teacher = segments.length > 1 ? segments[1] : '';
    var weeksText = '';
    var classSegment = '';
    if (segments.length > 2) {
      final weeksMatch = RegExp(r'\(([^)]*周)\)').firstMatch(segments[2]);
      if (weeksMatch != null) {
        weeksText = weeksMatch.group(1)!.trim();
        classSegment = segments.length > 3 ? segments[3] : '';
      } else {
        classSegment = segments[2];
      }
    }
    if (weeksText.isEmpty && teacher.isNotEmpty) {
      final inlineWeeks = RegExp(r'\(([^)]*周)\)').firstMatch(teacher);
      if (inlineWeeks != null) {
        weeksText = inlineWeeks.group(1)!.trim();
        teacher = teacher.replaceFirst(inlineWeeks.group(0)!, ' ').trim();
      }
    }

    return ClassroomCourseEntry(
      roomName: roomName,
      courseName: courseName,
      teacher: teacher,
      weeksText: weeksText,
      classNames: _splitClassNames(classSegment),
      dayIndex: dataColumnIndex ~/ CourseLocationEntry.sectionsPerDay,
      sectionGroupIndex: dataColumnIndex % CourseLocationEntry.sectionsPerDay,
    );
  }

  List<FreeClassroomEntry> parseFreeClassroomsHtml(String html) {
    final document = html_parser.parse(html);
    final table = document.querySelector('#dataList');
    if (table == null) {
      return const [];
    }

    final rows = table.querySelectorAll('tr');
    if (rows.length < 3) {
      return const [];
    }

    final sectionHeaders = rows[1]
        .querySelectorAll('td, th')
        .skip(1)
        .map((cell) => _normalizeWhitespace(cell.text))
        .where((text) => text.isNotEmpty)
        .toList();
    if (sectionHeaders.isEmpty) {
      return const [];
    }

    final entries = <FreeClassroomEntry>[];
    for (final row in rows.skip(2)) {
      if (!row.attributes.containsKey('jsbh')) {
        continue;
      }
      final cells = row.querySelectorAll('td');
      if (cells.length < sectionHeaders.length + 1) {
        continue;
      }

      final roomText = _normalizeWhitespace(cells.first.text);
      if (roomText.isEmpty) {
        continue;
      }

      final roomMatch = RegExp(
        r'^(.*?)(?:\((\d+)\s*/\s*(\d+)\))?$',
      ).firstMatch(roomText);
      final roomName = _normalizeWhitespace(roomMatch?.group(1) ?? roomText);
      if (roomName.isEmpty) {
        continue;
      }

      final freeSections = <String>[];
      for (var index = 0; index < sectionHeaders.length; index++) {
        final cellText = _normalizeWhitespace(cells[index + 1].text);
        if (cellText.isEmpty) {
          freeSections.add(sectionHeaders[index]);
        }
      }

      entries.add(
        FreeClassroomEntry(
          roomId: row.attributes['jsbh']?.trim() ?? '',
          roomName: roomName,
          freeSections: freeSections,
          capacity: int.tryParse(roomMatch?.group(2) ?? ''),
          borrowedCount: int.tryParse(roomMatch?.group(3) ?? ''),
        ),
      );
    }

    return entries;
  }

  /// 抓取全校教师名单（约 4190 名），供 App 本地检索用。
  ///
  /// 教务不提供服务端关键词搜索，名单页的下拉框里就是全部教师；
  /// 这是一次性（长缓存）请求，由仓库决定是否要发起。
  Future<TeacherDirectory> fetchTeacherDirectory() {
    if (isDemoSession) {
      return Future.value(DemoData.teacherDirectory);
    }
    return _withSessionRecovery(_fetchTeacherDirectory, label: '教师名单');
  }

  /// 本科教务官方课程大纲页地址。
  static String officialCourseOutlineUrl(String outlineId) {
    return '$_officialCourseOutlineWebVpnBase'
        '?method=kcdgView'
        '&jx02id=${Uri.encodeQueryComponent(outlineId.trim())}'
        '&isentering\$00';
  }

  /// 培养方案（执行计划）页：整表列着每门课的「课程大纲查看」链接。
  static const _pyfaQueryUrl =
      'https://bkjw.njust.edu.cn/njlgdx/pyfa/pyfa_query';

  /// 课程号 → 官方大纲 `jx02id` 的整表索引缓存。
  Map<String, String>? _outlineIdIndex;
  Future<Map<String, String>>? _outlineIdIndexLoading;

  /// 按课程号查官方大纲的 `jx02id`。
  ///
  /// 镜像没收录这门课（或收录了但没带 source）时，官方页就没有 ID 可用。
  /// 培养方案页的每一行都挂着 `kcdgView('32位ID')`，而整表只有约 100 门、
  /// 每页 20 条、共 5 页，翻一遍就能反查出来，之后查任何课都只是内存查找。
  ///
  /// 未登录或页面不可用时返回空表 / null，由调用方按「没有大纲」处理。
  Future<Map<String, String>> courseOutlineIdIndex({bool force = false}) async {
    if (isDemoSession) return const {};
    if (!force) {
      final cached = _outlineIdIndex;
      if (cached != null) return cached;
    }
    final pending = _outlineIdIndexLoading;
    if (pending != null) return pending;
    final future = _loadCourseOutlineIdIndex();
    _outlineIdIndexLoading = future;
    try {
      final index = await future;
      _outlineIdIndex = index;
      return index;
    } finally {
      _outlineIdIndexLoading = null;
    }
  }

  Future<String?> courseOutlineIdFor(String courseCode) async {
    final code = courseCode.trim().toUpperCase();
    if (code.isEmpty) return null;
    try {
      final hit = (await courseOutlineIdIndex())[code];
      if (hit != null) return hit;
      // 一次没命中就重扫：用户可能刚换过培养方案，缓存还是上一版的课表。
      return (await courseOutlineIdIndex(force: true))[code];
    } catch (error) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'request_failed',
        step: '培养方案大纲索引读取失败',
        detail: '$error',
      );
      return null;
    }
  }

  Future<Map<String, String>> _loadCourseOutlineIdIndex() async {
    final session = _requireSession();
    final index = <String, String>{};
    var pageCount = 1;
    for (var page = 1; page <= pageCount && page <= 40; page++) {
      final response = await session.postForm(
        Uri.parse(_pyfaQueryUrl),
        fields: {'pageIndex': '$page', 'xnxq': '', 'kctxs': '', 'kcsx': ''},
        headers: {
          'Referer': _pyfaQueryUrl,
          'Origin': 'https://bkjw.njust.edu.cn',
        },
        label: '培养方案第 $page 页',
      );
      final html = _decodeResponseBody(response.bodyBytes);
      if (page == 1) {
        pageCount = parsePyfaPageCount(html);
      }
      final parsed = parseCourseOutlineIdIndex(html);
      if (parsed.isEmpty) break;
      index.addAll(parsed);
    }
    return index;
  }

  /// 解析培养方案页里的「课程号 → 大纲 ID」。
  ///
  /// 行结构（实测）：序号 | 学期 | 课程号 | 课程名 | 学院 | 学分 | 学时 |
  /// 考核方式 | 性质 | 是否有 | 课程大纲查看，链接形如
  /// `<a href="#" onclick="kcdgView('5A1FC66005D2432EAFF9E674E4F06B76')">`。
  ///
  /// 括号里**不一定是 32 位 ID**：有一部分课程直接拿课程号当 `jx02id`
  /// （实测 `kcdgView('11123301')` 对应高等数学）。所以这里只要参数非空就收，
  /// **参数为空才表示这门课没有大纲**。
  static Map<String, String> parseCourseOutlineIdIndex(String html) {
    final index = <String, String>{};
    final rowPattern = RegExp(
      r'<tr[^>]*>(.*?)</tr>',
      caseSensitive: false,
      dotAll: true,
    );
    final linkPattern = RegExp(r"kcdgView\('([^']*)'\)");
    final cellPattern = RegExp(
      r'<td[^>]*>(.*?)</td>',
      caseSensitive: false,
      dotAll: true,
    );
    for (final row in rowPattern.allMatches(html)) {
      final segment = row.group(1) ?? '';
      final id = (linkPattern.firstMatch(segment)?.group(1) ?? '').trim();
      // 空参数 = 教务没有为这门课录大纲，不要拿空串去请求大纲页。
      if (id.isEmpty) continue;
      for (final cell in cellPattern.allMatches(segment)) {
        final text = _plainCellText(cell.group(1) ?? '').toUpperCase();
        if (!_courseCodePattern.hasMatch(text)) continue;
        // 同一门课可能在多个学期各出现一次，保留第一次的 ID 即可。
        index.putIfAbsent(text, () => id);
        break;
      }
    }
    return index;
  }

  /// 课程号：5 位以上数字开头，可带最多 5 位字母/数字后缀（如 `1312060D`）。
  ///
  /// 学分、学时是 1~2 位、学期带横线、序号是 1~3 位，都不会误命中。
  static final RegExp _courseCodePattern = RegExp(r'^[0-9]{5,}[0-9A-Z]{0,5}$');

  /// 解析分页文本「共5页」。
  static int parsePyfaPageCount(String html) {
    final match = RegExp(r'共\s*(\d+)\s*页').firstMatch(html);
    final count = int.tryParse(match?.group(1) ?? '');
    return count == null || count < 1 ? 1 : count;
  }

  static String _plainCellText(String html) => html
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// 使用当前本科教务会话读取官方课程大纲 HTML。
  ///
  /// [outlineId] 是源系统 `jx02id`，不是课程编号；调用方必须先从可信源地址
  /// 取得这个 ID。原生端只接受 WebVPN 课程总库里的完整版大纲；WebVPN 不可用
  /// 或页面格式不符时返回 null，由上层继续展示 kcdg.njust.store。
  Future<String?> fetchOfficialCourseOutlineHtml(
    String outlineId, {
    void Function(CourseOutlineStep step)? onStep,
  }) {
    if (isDemoSession) return Future.value(null);
    _outlineFailureReason = null;
    return _withSessionRecovery(() async {
      if (isGraduatePortal) return null;
      final id = outlineId.trim();
      if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) return null;
      return _fetchWebVpnOfficialCourseOutlineHtml(id, onStep: onStep);
    }, label: '官方课程大纲');
  }

  /// 官方大纲最近一次失败的原因，给界面显示。
  ///
  /// 以前这些分支全是裸 `return null`，界面只能笼统地说「暂时打不开」，用户和
  /// 开发者都不知道卡在哪一跳。原因只做展示，不参与流程判断。
  String? _outlineFailureReason;

  String? get outlineFailureReason => _outlineFailureReason;

  String? _outlineFail(String reason) {
    _outlineFailureReason = reason;
    return null;
  }

  Future<String?> _fetchWebVpnOfficialCourseOutlineHtml(
    String id, {
    void Function(CourseOutlineStep step)? onStep,
  }) async {
    if (kIsWeb) return null;
    try {
      final session = _requireSession();
      var basePath = _webVpnOutlineBasePath;
      if (basePath == null || !identical(session, _webVpnOutlineSession)) {
        // 冷启动或换过会话时，先用上次落盘的路径直接试一次。basePath 只是把
        // 校园网主机编成 WebVPN 的路径前缀（`/http-8080/<hex>`，不含任何凭据），
        // 8080 的会话 Cookie 本来就随 CookieJar 落盘——命中就能省掉换票 + 培养
        // 方案页那四五跳；没命中（路径过期、会话失效）再走完整链路，用户无感。
        final cached = _cachedOutlineBasePath();
        if (cached != null) {
          // 这里**不报 document 步骤**：这是「先试试还能不能用」的快路，失败后
          // 还会回到换票重来。先报一个后面才发生的步骤，用户会看到进度从
          // 「正在解析页面内容」倒回「正在换取 WebVPN 票据」。让它保持无步骤，
          // 页面显示中性的「正在读取大纲」即可。
          final cachedHtml = await _loadWebVpnCourseOutline(cached, id);
          if (cachedHtml != null) {
            _webVpnOutlineBasePath = cached;
            _webVpnOutlineSession = session;
            return cachedHtml;
          }
        }
        basePath = await _bootstrapWebVpnCourseOutline(onStep: onStep);
        if (basePath == null) return null;
      }
      onStep?.call(CourseOutlineStep.document);
      var html = await _loadWebVpnCourseOutline(basePath, id);
      if (html != null) return html;

      // Logon.do 的短期令牌或 8080 专网 Cookie 可能已过期，重新走一次总库入口。
      _webVpnOutlineBasePath = null;
      _webVpnOutlineSession = null;
      basePath = await _bootstrapWebVpnCourseOutline(onStep: onStep);
      if (basePath == null) return null;
      onStep?.call(CourseOutlineStep.document);
      html = await _loadWebVpnCourseOutline(basePath, id);
      return html;
    } catch (error) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'request_failed',
        step: 'WebVPN 完整课程大纲读取失败',
        detail: '$error',
      );
      return _outlineFail('请求出错：$error');
    }
  }

  Future<String?> _bootstrapWebVpnCourseOutline({
    void Function(CourseOutlineStep step)? onStep,
  }) async {
    final session = _requireSession();
    // 换票是整条链路最容易卡住的一步（登录态过期就停在 ids 登录页），
    // 所以先报给界面，再动手。
    onStep?.call(CourseOutlineStep.ticket);
    final loginResponse = await _openWebVpnLogin(session);
    final loginBody = _decodeResponseBody(loginResponse.bodyBytes);
    if (_isLoginPageBody(loginBody)) {
      return _outlineFail('WebVPN 门户要求重新登录');
    }

    var ssoResult = await _openWebVpnSsoWithCasTicket(session);
    if (ssoResult == null) {
      final ssoUrl = WebVpnService.convert(_undergraduateSsoUrl);
      if (ssoUrl == null) return _outlineFail('教务地址无法转成 WebVPN 地址');
      ssoResult = await _followWebVpnRedirects(
        session,
        Uri.parse(ssoUrl),
        referer: WebVpnService.homeUrl,
        label: 'WebVPN教务SSO',
      );
      var ssoBody = _decodeResponseBody(ssoResult.response.bodyBytes);
      if (_isLoginPageBody(ssoBody)) {
        final authenticated = await _loginWebVpnCas(
          session,
          loginResponse: ssoResult.response,
          loginUri: ssoResult.uri,
        );
        if (authenticated == null) return _outlineFail('WebVPN 统一认证未通过');
        ssoResult = authenticated;
        ssoBody = _decodeResponseBody(ssoResult.response.bodyBytes);
      }
      if (!ssoBody.contains('Top1_divLoginName')) {
        return _outlineFail('教学平台未登录（票据无效）');
      }
    }

    onStep?.call(CourseOutlineStep.catalog);
    final catalogUrl = WebVpnService.convert(_officialCourseCatalogUrl);
    if (catalogUrl == null) return _outlineFail('课程总库地址无法转换');
    final catalogResponse = await _get(
      catalogUrl,
      referer: ssoResult.uri.toString(),
      label: '课程总库入口',
    );
    final catalogBody = _decodeResponseBody(catalogResponse.bodyBytes);
    if (!catalogBody.contains('课程总库')) {
      return _outlineFail('课程总库打不开');
    }

    final iframe = html_parser
        .parse(catalogBody)
        .querySelector('iframe#llsykb_find');
    final logonUrl = iframe?.attributes['src']?.trim() ?? '';
    if (logonUrl.isEmpty) {
      return _outlineFail('课程总库页面结构变了（找不到入口）');
    }
    final logonResponse = await _get(
      logonUrl,
      referer: catalogUrl,
      label: '课程总库登录',
    );
    final logonBody = _decodeResponseBody(logonResponse.bodyBytes);
    if (!logonBody.contains('课程总库列表')) {
      return _outlineFail('课程总库登录失败');
    }

    final parsedLogon = Uri.tryParse(logonUrl);
    if (parsedLogon == null) return _outlineFail('课程总库入口地址无法解析');
    const logonMarker = '/Logon.do';
    final markerIndex = parsedLogon.path.indexOf(logonMarker);
    if (markerIndex < 0) return _outlineFail('课程总库入口地址格式变了');
    final basePath = parsedLogon.path
        .substring(0, markerIndex)
        .replaceFirst(RegExp(r'/+$'), '');
    if (basePath.isEmpty) return _outlineFail('课程总库路径为空');
    _webVpnOutlineSession = session;
    _webVpnOutlineBasePath = basePath;
    // 落盘供下次冷启动直接复用；写失败只影响下次快慢，不影响本次结果。
    unawaited(_rememberOutlineBasePath(basePath));
    return basePath;
  }

  /// 上次成功拿到的 WebVPN 课程总库路径，落在本地偏好里。
  ///
  /// 只存路径、时间与归属账号：路径是「校园网主机 → WebVPN 前缀」的编码结果，
  /// 本身不含票据；真正的凭据是 CookieJar 里那些 Cookie，按既有机制落盘。
  static const String _outlinePathCacheKey = 'webvpn_outline_path_v1';

  /// 缓存最长复用时间。路径本身不会过期，但它背后那套 8080 专网会话会，
  /// 超过这个时间就不必再白试一次。
  static const Duration _outlinePathMaxAge = Duration(days: 7);

  String? _cachedOutlineBasePath() {
    final raw = _preferences?.getString(_outlinePathCacheKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final path = (decoded['path'] as String?)?.trim() ?? '';
      final savedAt = DateTime.tryParse(decoded['savedAt'] as String? ?? '');
      if (path.isEmpty || savedAt == null) return null;
      // 账号变了也不复用：路径虽然通用，但会话已换，留着只会多一次失败请求。
      final owner = (decoded['username'] as String?)?.trim() ?? '';
      if (owner.isNotEmpty &&
          _activeUsername != null &&
          owner != _activeUsername) {
        return null;
      }
      if (DateTime.now().difference(savedAt) > _outlinePathMaxAge) return null;
      return path;
    } catch (_) {
      return null;
    }
  }

  Future<void> _rememberOutlineBasePath(String path) async {
    final preferences = _preferences;
    if (preferences == null || path.isEmpty) return;
    try {
      // 写之前确保已经打开：open() 幂等，没打开时 setString 会静默返回 false。
      await preferences.open();
      await preferences.setString(
        _outlinePathCacheKey,
        jsonEncode({
          'path': path,
          'savedAt': DateTime.now().toUtc().toIso8601String(),
          'username': _activeUsername ?? '',
        }),
      );
    } catch (_) {
      // 写不进去就当没缓存。
    }
  }

  /// 用当前统一认证会话直接换取本科教务票据，再交给 WebVPN 消费。
  ///
  /// WebVPN 的“代理版 CAS”与直连 CAS 使用不同 Cookie 作用域。依赖门户自动
  /// SSO 时会在代理版登录页打转；显式提交代理版表单又被学校网关返回 500。
  /// 更稳的路径是先向直连 CAS 申请本科教务 service ticket，再把带 ticket 的
  /// 教务 URL 转成 WebVPN 代理 URL，让 WebVPN 自己完成业务会话建立。
  Future<({http.Response response, Uri uri})?> _openWebVpnSsoWithCasTicket(
    NjustSession session,
  ) async {
    final serviceUrl = _undergraduateSsoUrl;
    final casUri = Uri.parse(
      '$_authserverBase/login',
    ).replace(queryParameters: {'service': serviceUrl});
    final ticketResponse = await session.get(
      casUri,
      headers: _buildIdsHeaders(),
      followRedirects: false,
      label: 'WebVPN教务SSO',
    );
    final ticketBody = _decodeResponseBody(ticketResponse.bodyBytes);
    if (_isLoginPageBody(ticketBody)) {
      throw SessionExpiredException('统一身份认证会话已失效');
    }
    final location = ticketResponse.headers['location'] ?? '';
    final ticketUri = Uri.tryParse(location);
    if (ticketUri == null ||
        ticketUri.host != 'bkjw.njust.edu.cn' ||
        !ticketUri.queryParameters.containsKey('ticket')) {
      return null;
    }
    final proxied = WebVpnService.convert(ticketUri.toString());
    if (proxied == null) return null;
    final result = await _followWebVpnRedirects(
      session,
      Uri.parse(proxied),
      referer: WebVpnService.homeUrl,
      label: 'WebVPN教务SSO',
    );
    final body = _decodeResponseBody(result.response.bodyBytes);
    return body.contains('Top1_divLoginName') ? result : null;
  }

  Future<({http.Response response, Uri uri})> _followWebVpnRedirects(
    NjustSession session,
    Uri initialUri, {
    required String referer,
    required String label,
  }) async {
    final response = await session.get(
      initialUri,
      headers: _buildHeaders(referer: referer),
      followRedirects: false,
      label: label,
    );
    return _continueWebVpnRedirects(
      session,
      response: response,
      uri: initialUri,
      referer: referer,
      label: label,
    );
  }

  Future<({http.Response response, Uri uri})> _continueWebVpnRedirects(
    NjustSession session, {
    required http.Response response,
    required Uri uri,
    required String referer,
    required String label,
  }) async {
    var currentUri = uri;
    var currentReferer = referer;
    for (var hop = 0; hop < 15; hop++) {
      final location = response.headers['location'];
      if (location == null || !_isRedirectStatusCode(response.statusCode)) {
        return (response: response, uri: currentUri);
      }
      final next = currentUri.resolve(location);
      if (next.host != WebVpnService.host) {
        throw Exception('WebVPN 跳转到了未知地址：${next.host}');
      }
      currentReferer = currentUri.toString();
      currentUri = next;
      response = await session.get(
        currentUri,
        headers: _buildHeaders(referer: currentReferer),
        followRedirects: false,
        label: label,
      );
    }
    throw Exception('WebVPN 跳转次数过多');
  }

  /// 在 WebVPN 代理后的统一身份认证页面完成一次显式登录。
  ///
  /// WebVPN 门户自己的 CAS 回调可能只让代理会话可用，不会把 CAS 身份带进
  /// 被代理的本科教务。这里复用用户已保存的账号密码，在代理页面提交同一套
  /// CAS 表单，密码字段按页面 salt 加密，诊断日志不记录请求体。
  Future<({http.Response response, Uri uri})?> _loginWebVpnCas(
    NjustSession session, {
    required http.Response loginResponse,
    required Uri loginUri,
  }) async {
    final credentials = silentReloginCredentialsProvider?.call();
    if (credentials == null || credentials.isGraduateAccount) return null;
    final body = _decodeResponseBody(loginResponse.bodyBytes);
    if (isIdsSingleSessionPage(body)) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'login',
        step: 'WebVPN统一身份认证需要先处理单处登录',
      );
      return null;
    }
    final document = html_parser.parse(body);
    final form = document.querySelector('form#pwdFromId');
    final execution =
        form
            ?.querySelector('input[name="execution"]')
            ?.attributes['value']
            ?.trim() ??
        '';
    final passwordSalt =
        document
            .querySelector('#pwdEncryptSalt')
            ?.attributes['value']
            ?.trim() ??
        '';
    final action = form?.attributes['action']?.trim() ?? '';
    if (execution.isEmpty || passwordSalt.isEmpty || action.isEmpty) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'login',
        step: 'WebVPN统一身份认证页面无法解析',
      );
      return null;
    }
    final postUri = loginUri.resolve(action);
    final response = await session.postForm(
      postUri,
      headers: {
        ..._buildIdsHeaders(referer: loginUri.toString()),
        'Origin': WebVpnService.homeOrigin,
      },
      fields: {
        'username': credentials.username,
        'password': _encryptIdsPassword(credentials.password, passwordSalt),
        'execution': execution,
        '_eventId': 'submit',
        'captcha': '',
        'lt': '',
        'cllt': 'userNameLogin',
        'dllt': 'generalLogin',
        'rememberMe': 'true',
      },
      followRedirects: false,
      label: 'WebVPN统一身份认证',
      redactRequestBody: true,
    );
    final result = await _continueWebVpnRedirects(
      session,
      response: response,
      uri: postUri,
      referer: loginUri.toString(),
      label: 'WebVPN统一身份认证',
    );
    final resultBody = _decodeResponseBody(result.response.bodyBytes);
    if (isIdsSingleSessionPage(resultBody) ||
        !resultBody.contains('Top1_divLoginName')) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'login',
        step: 'WebVPN统一身份认证未完成',
        detail: response.statusCode.toString(),
      );
      return null;
    }
    return result;
  }

  /// 手动跟随 WebVPN 登录跳转。
  ///
  /// 不能交给通用 HTTP 会话自动跟随：学校登录入口会先跳到 HTTP 版 IDS，
  /// 而通用会话会按规范跳过 Secure Cookie。这里在每一跳都做域名白名单，
  /// 并把 IDS 跳转升级为 HTTPS。
  Future<http.Response> _openWebVpnLogin(NjustSession session) async {
    var uri = Uri.parse(WebVpnService.homeUrl).resolve('/login');
    var referer = WebVpnService.homeUrl;
    var response = await session.get(
      uri,
      headers: _buildHeaders(referer: referer),
      followRedirects: false,
      label: 'WebVPN登录',
    );
    for (var hop = 0; hop < 10; hop++) {
      final location = response.headers['location'];
      if (location == null ||
          ![301, 302, 303, 307, 308].contains(response.statusCode)) {
        return response;
      }
      final next = WebVpnService.resolveLoginRedirect(uri, location);
      if (next == null) {
        throw Exception('WebVPN 登录跳转到了未知地址：${Uri.parse(location).host}');
      }
      referer = uri.toString();
      uri = next;
      response = await session.get(
        uri,
        headers: _buildHeaders(referer: referer),
        followRedirects: false,
        label: 'WebVPN登录',
      );
    }
    throw Exception('WebVPN 登录跳转次数过多');
  }

  Future<String?> _loadWebVpnCourseOutline(
    String basePath,
    String outlineId,
  ) async {
    final url =
        '${WebVpnService.homeOrigin}$basePath/kcxxAction.do'
        '?method=kcdgView'
        '&jx02id=${Uri.encodeQueryComponent(outlineId)}'
        '&isentering\$00';
    final response = await _get(
      url,
      referer: '${WebVpnService.homeOrigin}$basePath//Logon.do',
      label: '完整官方课程大纲',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    if (!body.contains('课程大纲查看') ||
        !body.contains('name="kcbh"') ||
        !body.contains('name="kcmc"')) {
      // 200 但内容不对：最常见是落到门户登录页，或教务处调整了页面结构。
      return _outlineFail('返回内容不是大纲页（可能落到了登录页）');
    }
    _recordParsed(
      '完整官方课程大纲',
      '${outlineId.length} 位大纲标识',
      data: {'outlineId': outlineId, 'bodyLength': body.length},
    );
    return body;
  }

  Future<TeacherDirectory> _fetchTeacherDirectory() async {
    if (isGraduatePortal) {
      throw Exception('研究生暂不支持教师课表查询');
    }
    final response = await _get(
      _teacherDirectoryUrl,
      referer: _teacherDirectoryUrl,
      label: '教师名单页',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);

    final directory = parseTeacherDirectoryHtml(body);
    // 名单是本地检索的唯一数据来源：拉空等于功能不可用，必须报错让用户能看到。
    if (directory.teachers.isEmpty) {
      throw Exception('未能解析到教师名单（HTTP ${response.statusCode}）');
    }
    _recordParsed(
      '解析教师名单',
      '共 ${directory.teachers.length} 名教师  '
          '院系 ${directory.departments.length} 项',
      data: directory.toJson(),
    );
    return directory;
  }

  /// 名单页里的两个下拉框：
  /// - `<select name="jg0101id">`：教师，value 是内部编号、文本是姓名；
  /// - `<select name="skyx">`：院系，**编号取自选项文本里的 `[065]`**——后来新增的
  ///   院系 value 换成了随机串（`[065]中法工程师学院` 的 value 是 `0VfOo4Byom`），
  ///   只有文本里的编号才对得上教师课表「教师所在院系」那一列给的值。
  ///
  /// 院系会增删改名，所以每次同步名单都一起刷新，不在代码里写死。
  @visibleForTesting
  static TeacherDirectory parseTeacherDirectoryHtml(String html) {
    final document = html_parser.parse(html);
    final select = document.querySelector('select[name="jg0101id"]');
    if (select == null) {
      return const TeacherDirectory();
    }
    final teachers = <TeacherRef>[];
    final seenIds = <String>{};
    for (final option in select.querySelectorAll('option')) {
      final id = (option.attributes['value'] ?? '').trim();
      final name = option.text.replaceAll('\u00a0', ' ').trim();
      // 下拉框里的占位项（「全部」之类）value 为空，不代表真实教师。
      if (id.isEmpty || name.isEmpty) {
        continue;
      }
      if (seenIds.add(id)) {
        teachers.add(TeacherRef(id: id, name: name));
      }
    }
    final departments = <DepartmentRef>[
      for (final option in _parseFilterSelect(document, 'skyx'))
        ?DepartmentRef.fromOption(option.value, option.label),
    ];
    return TeacherDirectory(teachers: teachers, departments: departments);
  }

  /// 查询某教师本学期全部课程（一次 GET，通常只有一页）。
  Future<List<TeacherCourseEntry>> fetchTeacherSchedule({
    required String semesterName,
    required String teacherId,
  }) {
    if (isDemoSession) {
      return Future.value(DemoData.teacherSchedule(teacherId));
    }
    return _withSessionRecovery(
      () => _fetchTeacherSchedule(
        semesterName: semesterName,
        teacherId: teacherId,
      ),
      label: '教师课表',
    );
  }

  Future<List<TeacherCourseEntry>> _fetchTeacherSchedule({
    required String semesterName,
    required String teacherId,
  }) async {
    if (isGraduatePortal) {
      throw Exception('研究生暂不支持教师课表查询');
    }
    final term = semesterName.trim();
    if (term.isEmpty) {
      throw Exception('当前学期信息缺失，请先同步课表');
    }
    final teacher = teacherId.trim();
    if (teacher.isEmpty) {
      throw Exception('未指定要查询的教师');
    }

    final entries = <TeacherCourseEntry>[];
    // 跨页去重：翻页期间数据变动时，同一行可能出现在相邻两页，直接 addAll
    // 会让用户看到两门一模一样的课。
    final seenRows = <String>{};
    String? previousFingerprint;
    for (var page = 1; page <= _maxTeacherSchedulePages; page++) {
      final uri = Uri.parse(_teacherScheduleUrl).replace(
        queryParameters: {
          'xnxqh': term,
          'jg0101id': teacher,
          'pageIndex': '$page',
        },
      );
      final response = await _get(
        uri.toString(),
        referer: _teacherDirectoryUrl,
        label: '教师课表（$teacher 第 $page 页）',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      _ensureLoggedIn(body, response: response);

      final pager = parseTeacherSchedulePager(body);
      // 表格结构缺失又看不到分页信息 → 页面被踢回来了（多为登录失效/拒绝访问）。
      // 只有**第一页**这样才报错；后面几页异常只当"没有更多"，否则一次翻页
      // 失败会把前面已经拿到的课全丢掉。
      if (pager == null && !hasTeacherScheduleTable(body)) {
        if (page == 1) {
          throw Exception(
            SchoolErrorPage.matches(body)
                ? SchoolErrorPage.message
                : '课表页已获取，但页面中没有课表表格。',
          );
        }
        break;
      }
      final pageEntries = parseTeacherScheduleHtml(body);
      final fingerprint = pageEntries.map(_rowFingerprint).join('|');
      // 页码越过最后一页时，教务可能回第一页的内容而不是空页：与上一页完全
      // 相同就到此为止，否则会把第一页的课再收一遍。
      if (page > 1 && fingerprint == previousFingerprint) {
        break;
      }
      previousFingerprint = fingerprint;
      for (final entry in pageEntries) {
        if (seenRows.add(_rowFingerprint(entry))) {
          entries.add(entry);
        }
      }
      if (pageEntries.isEmpty) {
        break;
      }
      // 有分页文案时以它为准；**没有**（文案改版、或页面换了写法）时靠下一页
      // 「空或重复」收尾，不再默认只有一页——那样遇上多页课表会静默漏课。
      if (pager != null && page >= pager.pages) {
        break;
      }
    }

    _recordParsed(
      '解析教师课表',
      '教师 $teacher  学期 $term  ${entries.length} 条记录',
      data: {
        'teacher': teacher,
        'term': term,
        'entries': entries.map((entry) => entry.toJson()).toList(),
      },
    );
    return entries;
  }

  /// 页面是否含课表数据表（`#dataList`）；用于在抛错前确认页面结构正常。
  @visibleForTesting
  static bool hasTeacherScheduleTable(String html) {
    return html_parser.parse(html).querySelector('#dataList') != null;
  }

  /// 页面分页文案「共N页 M条」→ 总页数与总条数。
  ///
  /// 拿不到就返回 null，由调用方按"只有一页"处理；
  /// 按教师查询通常只有 1 页，这里只是为了兜住跨页的大课表。
  @visibleForTesting
  static ({int pages, int count})? parseTeacherSchedulePager(String html) {
    final text = _normalizeWhitespaceStatic(
      html_parser.parse(html).body?.text ?? '',
    );
    final match = RegExp(r'共\s*(\d+)\s*页\s*(\d+)\s*条').firstMatch(text);
    if (match == null) {
      return null;
    }
    final pages = int.tryParse(match.group(1)!);
    final count = int.tryParse(match.group(2)!);
    if (pages == null || count == null) {
      return null;
    }
    return (pages: pages, count: count);
  }

  /// 从课表页解析「课程号 → 教师」。
  ///
  /// 来源是**列表**表格 `#dataList`（不是课表网格）：那里每一行的课程号与教师
  /// 是并列的，列顺序为
  /// 序号 / 课程号 / 课序号 / 课程名称 / 教师 / 时间 / 学分 / 地点 / 课程属性 / 选课阶段。
  /// 课表网格里的教师则可能缺失（统一写成「未知」），所以不能拿它当来源。
  @visibleForTesting
  static Map<String, String> parseCourseTeacherMapHtml(String html) {
    final dataList = html_parser.parse(html).querySelector('#dataList');
    if (dataList == null) {
      return const {};
    }
    return _teachersOfDataList(dataList);
  }

  /// 同 [parseCourseTeacherMapHtml]，但直接吃已经解析好的表格（课表抓取内部用，
  /// 省一次 HTML 解析）。
  ///
  /// 同一课程号出现多次（多个课序号）时保留第一个非空教师：成绩面按课程号查，
  /// 结果才稳定。
  static Map<String, String> _teachersOfDataList(dom.Element dataList) {
    final result = <String, String>{};
    for (final row in dataList.querySelectorAll('tr').skip(1)) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 5) {
        continue;
      }
      final code = _normalizeWhitespaceStatic(cells[1].text);
      final teacher = _normalizeWhitespaceStatic(cells[4].text);
      if (code.isEmpty || teacher.isEmpty) {
        continue;
      }
      result.putIfAbsent(code, () => teacher);
    }
    return result;
  }

  /// 一行课表的指纹：用于跨页去重、以及判断「翻页翻到底了」。
  ///
  /// 刻意**不含序号**：同一行在第 2 页的序号是接着往下数的，带上它会让同一门课
  /// 被当成两行。
  static String _rowFingerprint(TeacherCourseEntry entry) {
    return '${entry.courseCode}|${entry.className}|${entry.timeCode}|'
        '${entry.location}|${entry.weeksText}|${entry.oddEvenText}|'
        '${entry.groupName}';
  }

  /// 教师课表的 `#dataList` 表格：12 列结构化结果。
  ///
  /// 列可能有缺失、为空，缺的按空串处理——教务对网课/未排地点这类记录
  /// 本来就留空，不能因为某一列空就整行丢弃。
  @visibleForTesting
  static List<TeacherCourseEntry> parseTeacherScheduleHtml(String html) {
    final document = html_parser.parse(html);
    final table = document.querySelector('#dataList');
    if (table == null) {
      return const [];
    }

    final entries = <TeacherCourseEntry>[];
    for (final row in table.querySelectorAll('tr')) {
      final cells = row.querySelectorAll('td');
      if (cells.isEmpty) {
        continue;
      }
      final values = List<String>.generate(
        _teacherScheduleColumnCount,
        (index) => _teacherScheduleCellText(cells, index),
      );
      // 全空行是表分页/装饰行：只有序号列有内容时也应当作装饰行跳过。
      if (values.skip(1).every((value) => value.isEmpty)) {
        continue;
      }
      entries.add(
        TeacherCourseEntry(
          serialNo: values[0],
          className: values[1],
          capacity: values[2],
          courseCode: values[3],
          courseName: values[4],
          teacher: values[5],
          department: values[6],
          timeCode: values[7],
          location: values[8],
          weeksText: values[9],
          oddEvenText: values[10],
          groupName: values[11],
        ),
      );
    }
    return entries;
  }

  /// 高级搜索用的下拉选项：上课院系 / 开课院系 / 课程属性。
  ///
  /// 选项**不在代码里写死**：院系会增删，且近一半 value 是随机串
  /// （`0VfOo4Byom` 之类），写死既会过期也会漏院系。代价是多一次 GET
  /// `kbxx_kc`，用 [CourseLocationFilterOptions] 缓存在实例上摊薄。
  ///
  /// [forceRefresh] 用于用户主动重试；失败时保留上一次的结果（如果有），
  /// 让界面至少还能用关键词与周次 / 节次筛选。
  Future<CourseLocationFilterOptions> fetchCourseLocationFilterOptions({
    bool forceRefresh = false,
  }) {
    if (isDemoSession) {
      return Future.value(DemoData.courseFilterOptions);
    }
    final cached = _courseLocationFilterOptions;
    if (!forceRefresh && cached != null) {
      return Future<CourseLocationFilterOptions>.value(cached);
    }
    return _withSessionRecovery(
      _fetchCourseLocationFilterOptions,
      label: '课程查询筛选条件',
    );
  }

  Future<CourseLocationFilterOptions>
  _fetchCourseLocationFilterOptions() async {
    if (isGraduatePortal) {
      throw Exception('研究生暂不支持按课程名查询');
    }
    final response = await _get(
      _courseFilterPageUrl,
      referer: _courseFilterPageUrl,
      label: '课程查询页（读取筛选条件）',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);

    final options = parseCourseLocationFilterHtml(body);
    if (options.isEmpty) {
      throw Exception(
        SchoolErrorPage.matches(body)
            ? SchoolErrorPage.message
            : '未能解析到院系 / 课程属性筛选条件（HTTP ${response.statusCode}）',
      );
    }
    _courseLocationFilterOptions = options;
    _recordParsed(
      '解析课程查询筛选条件',
      '上课院系 ${options.teachingDepartments.length} 项  '
          '开课院系 ${options.offeringDepartments.length} 项  '
          '课程属性 ${options.courseProperties.length} 项',
      data: options.toJson(),
    );
    return options;
  }

  /// 查询页表单里的三个下拉框：`skyx` / `kkyx` / `zzdKcSX`。
  @visibleForTesting
  static CourseLocationFilterOptions parseCourseLocationFilterHtml(
    String html,
  ) {
    final document = html_parser.parse(html);
    return CourseLocationFilterOptions(
      teachingDepartments: _parseFilterSelect(document, 'skyx'),
      offeringDepartments: _parseFilterSelect(document, 'kkyx'),
      courseProperties: _parseFilterSelect(document, 'zzdKcSX'),
    );
  }

  /// [selectName] 的 option 列表；占位项（value 为空，页面上的「全部」）
  /// 不收进来——「不限」由 App 自己的入口表达。
  static List<CourseFilterOption> _parseFilterSelect(
    dom.Document document,
    String selectName,
  ) {
    final select = document.querySelector('select[name="$selectName"]');
    if (select == null) {
      return const [];
    }
    final options = <CourseFilterOption>[];
    final seenValues = <String>{};
    for (final node in select.querySelectorAll('option')) {
      final value = (node.attributes['value'] ?? '').trim();
      final label = node.text.replaceAll('\u00a0', ' ').trim();
      if (value.isEmpty || label.isEmpty) {
        continue;
      }
      if (seenValues.add(value)) {
        options.add(CourseFilterOption(value: value, label: label));
      }
    }
    return options;
  }

  /// 按课程名关键词（+ 可选筛选）查询上课位置 / 教师 / 周次。
  ///
  /// [keyword] 与筛选**至少要有一个非空**：两者都空就是「不加过滤的全量查询」，
  /// 服务端会一次性返回全校全部课程——这是唯一必须挡下来的用法。反过来，
  /// 空关键词 + 有筛选是正常用法（「某院系的必修课」），不拦。
  Future<List<CourseLocationEntry>> fetchCourseLocations({
    required String semesterName,
    required String keyword,
    CourseLocationFilters filters = CourseLocationFilters.empty,
  }) {
    if (isDemoSession) {
      return Future.value(DemoData.courseLocations(keyword));
    }
    return _withSessionRecovery(
      () => _fetchCourseLocations(
        semesterName: semesterName,
        keyword: keyword,
        filters: filters,
      ),
      label: '课程上课位置',
    );
  }

  Future<List<CourseLocationEntry>> _fetchCourseLocations({
    required String semesterName,
    required String keyword,
    required CourseLocationFilters filters,
  }) async {
    if (isGraduatePortal) {
      throw Exception('研究生暂不支持按课程名查询');
    }
    final term = semesterName.trim();
    if (term.isEmpty) {
      throw Exception('当前学期信息缺失，请先同步课表');
    }
    final key = keyword.trim();
    // 准入规则只有一份（界面与服务层共用 [CourseLocationSearchGuard]）：
    // 两处各写一份，就是"按钮能点、请求却被拦"这类分叉的来源。
    final blocker = CourseLocationSearchGuard.blockerFor(keyword, filters);
    if (blocker != null) throw Exception(blocker);
    if (!filters.hasValidRanges) {
      throw Exception('周次 / 节次范围填写有误：起始不能大于结束');
    }

    final weekRange = filters.weekRangeFields;
    final sectionRange = filters.sectionRangeFields;
    final response = await _postForm(
      _courseLocationUrl,
      referer: _courseLocationUrl,
      // 空值字段必须全部带上：实测缺少其中任何一个，教务都当成无效查询返回空结果。
      fields: {
        'xnxqh': term,
        'skyx': filters.teachingDepartment ?? '',
        'kkyx': filters.offeringDepartment ?? '',
        'zzdKcSX': filters.courseProperty ?? '',
        'kc': key,
        'zc1': weekRange[0],
        'zc2': weekRange[1],
        'jc1': sectionRange[0],
        'jc2': sectionRange[1],
      },
      label: '课程上课位置（${key.isEmpty ? '仅筛选' : key}）',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureLoggedIn(body, response: response);

    final entries = parseCourseLocationHtml(body);
    final courseNames = _uniqueTitles(entries.map((entry) => entry.courseName));
    final filterNote = filters.isEmpty
        ? '无筛选'
        : filters
              .summaries(CourseLocationFilterOptions.empty)
              .map((summary) => summary.label)
              .join('  ');
    _recordParsed(
      '解析课程上课位置',
      '关键词「$key」 学期 $term  $filterNote  ${courseNames.length} 门课'
          '（${entries.length} 个时段）：${_joinTitles(courseNames)}',
      data: {
        'key': key,
        'term': term,
        'filters': filters.toJson(),
        'entries': entries.map((entry) => entry.toJson()).toList(),
      },
    );
    return entries;
  }

  /// `#kbtable` 网格：每行一门课程，后面是「天 × 被查询的节次组」若干数据列。
  ///
  /// 关键词宽泛时会命中**多行**（实测 `建筑` 一次返回 9 门课），
  /// 所以这里按「课程列表」而不是单行处理。
  @visibleForTesting
  static List<CourseLocationEntry> parseCourseLocationHtml(String html) {
    final document = html_parser.parse(html);
    final table = document.querySelector('#kbtable');
    if (table == null) {
      return const [];
    }

    final rows = table.querySelectorAll('tr');
    final columns = _courseGridColumns(rows);
    final entries = <CourseLocationEntry>[];
    for (final row in rows) {
      final cells = row.querySelectorAll('td');
      final nameCell = cells.isEmpty ? null : cells.first;
      // 课程名藏在首列的 <nobr> 里；表头行没有它，据此跳过。
      final nameNode = nameCell?.querySelector('nobr');
      final courseName = _normalizeWhitespaceStatic(
        (nameNode ?? nameCell)?.text.replaceAll('\u00a0', ' ') ?? '',
      );
      if (courseName.isEmpty) {
        continue;
      }
      for (var column = 0; column < cells.length - 1; column++) {
        // 表头读不出来时退回「7 天 × 6 组」的固定换算（只在无筛选的整表上成立）。
        final (dayIndex, groupIndex) = column < columns.length
            ? columns[column]
            : (
                column ~/ CourseLocationEntry.sectionsPerDay,
                column % CourseLocationEntry.sectionsPerDay,
              );
        final cell = cells[column + 1];
        for (final content in cell.querySelectorAll(
          '.kbcontent1, .kbcontent',
        )) {
          final entry = _parseCourseLocationCell(
            courseName: courseName,
            dayIndex: dayIndex,
            sectionGroupIndex: groupIndex,
            innerHtml: content.innerHtml,
          );
          if (entry != null) {
            entries.add(entry);
          }
        }
      }
    }
    return entries;
  }

  /// 表头里的节次组标签，下标即 [CourseLocationEntry.sectionGroupIndex]。
  static const List<String> _courseSectionGroupLabels = [
    '010203',
    '0405',
    '0607',
    '080910',
    '111213',
    '14',
  ];

  /// 由表头推导每个数据列的（星期, 节次组）。
  ///
  /// **不能按固定 7×6 = 42 列硬算**：列数 = 7 天 × 本次命中的节次组数，随查询
  /// 变化——实测同一接口，无筛选 43 列（课程 + 42）、`jc=6-10` 15 列
  /// （课程 + 7 天 × 2 组）、只落在一组内（`jc=1-2`）8 列（课程 + 7 天）。按
  /// 42 列硬算会把「星期四 第二大节」读成「星期二 第二大节」，表现就是筛选
  /// 之后时间全错位。
  ///
  /// 表头两行：第一行 7 个星期（每列一个），第二行首列「课程\节次」、其后每列
  /// 一个节次组标签，按「天优先」重复（周一 0607、周一 080910、周二 0607…），
  /// 所以 `天 = 列序 ~/ 每天组数`，组由标签本身查表得到。
  static List<(int, int)> _courseGridColumns(List<dom.Element> rows) {
    for (final row in rows) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 2) continue;
      // 只认真正的表头：首列是「课程\节次」。课程名也可能以「课程」开头
      // （如《课程设计》），靠「没有 <nobr>」再排一次。
      final firstText = _normalizeWhitespaceStatic(cells.first.text);
      if (!firstText.startsWith('课程') || !firstText.contains('节次')) continue;
      if (cells.first.querySelector('nobr') != null) continue;
      final labels = [
        for (var index = 1; index < cells.length; index++)
          _normalizeWhitespaceStatic(cells[index].text),
      ];
      // 标签按天重复（周一 010203、周一 0405、周二 010203…），第一次重复出现
      // 就是「每天几组」；整天只有一组时永远不重复，按 1 处理。
      var groupsPerDay = 1;
      for (var index = 1; index < labels.length; index++) {
        if (labels[index] == labels[0]) {
          groupsPerDay = index;
          break;
        }
      }
      return [
        for (var column = 0; column < labels.length; column++)
          (
            column ~/ groupsPerDay,
            _courseSectionGroupLabels.contains(labels[column])
                ? _courseSectionGroupLabels.indexOf(labels[column])
                : column % groupsPerDay,
          ),
      ];
    }
    return const [];
  }

  /// 一个命中格子 → 结构化结果。
  ///
  /// 单元格按 `<br>` 拆成三段：班级 / 教师 + 周次 / 地点。
  /// 第 3 段可能缺失（网课没有教室），此时地点为空串而不是整条丢弃。
  static CourseLocationEntry? _parseCourseLocationCell({
    required String courseName,
    required int dayIndex,
    required int sectionGroupIndex,
    required String innerHtml,
  }) {
    final segments = _splitCourseLocationSegments(innerHtml);
    if (segments.isEmpty) {
      return null;
    }
    final classNames = _splitClassNames(segments[0]);
    var teacher = '';
    var weeksText = '';
    if (segments.length > 1) {
      final segment = segments[1];
      final match = RegExp(r'\(([^)]*周)\)').firstMatch(segment);
      if (match == null) {
        teacher = segment.trim();
      } else {
        weeksText = match.group(1)!.trim();
        teacher = segment.replaceFirst(match.group(0)!, ' ').trim();
      }
    }
    final location = segments.length > 2 ? segments[2] : '';
    // 空格子是 `&nbsp;`：走到这里说明三段都为空，跳过即可。
    if (classNames.isEmpty && teacher.isEmpty && location.isEmpty) {
      return null;
    }
    return CourseLocationEntry(
      courseName: courseName,
      classNames: classNames,
      teacher: teacher,
      location: location,
      weeksText: weeksText,
      dayIndex: dayIndex,
      sectionGroupIndex: sectionGroupIndex,
    );
  }

  /// `<br>` 分段并去掉 `&nbsp;`，空格子会退化成空列表。
  ///
  /// 关键：先把 `<br>` 换成专用分隔符，再压平其余空白。教务在 `<br>` 之间
  /// 也会有源码换行，直接按行拆分会把「谌瑞宇\n(4-5,7-15周)」拆成两段，
  /// 导致后面的教师 / 周次错位。
  static List<String> _splitCourseLocationSegments(String innerHtml) {
    const separator = '\u0001';
    final marked = innerHtml.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      separator,
    );
    final flattened = _normalizeWhitespaceStatic(
      (html_parser.parseFragment(marked).text ?? '').replaceAll('\u00a0', ' '),
    );
    return flattened
        .split(separator)
        .map(_normalizeWhitespaceStatic)
        .where((segment) => segment.isNotEmpty)
        .toList();
  }

  /// 班级段可能是逗号分隔的多个班（合班课）。
  static List<String> _splitClassNames(String raw) {
    return raw
        .split(RegExp(r'[,，、]+'))
        .map(_normalizeWhitespaceStatic)
        .where((item) => item.isNotEmpty)
        .toList();
  }

  static String _teacherScheduleCellText(List<dom.Element> cells, int index) {
    if (index < 0 || index >= cells.length) {
      return '';
    }
    return _normalizeWhitespaceStatic(cells[index].text);
  }

  Future<http.Response> _get(
    String url, {
    String? referer,
    String label = '',
    Map<String, String>? headers,
  }) async {
    final requestHeaders = _buildHeaders(referer: referer);
    if (headers != null) requestHeaders.addAll(headers);
    return _requireSession().get(
      Uri.parse(url),
      headers: requestHeaders,
      label: label,
    );
  }

  Future<http.Response> _post(
    String url, {
    String? referer,
    Map<String, String> fields = const {},
    String label = '',
  }) async {
    return _postForm(url, referer: referer, fields: fields, label: label);
  }

  Future<http.Response> _postForm(
    String url, {
    String? referer,
    required Map<String, String> fields,
    String label = '',
  }) async {
    return _requireSession().postForm(
      Uri.parse(url),
      headers: _buildHeaders(referer: referer),
      fields: fields,
      label: label,
    );
  }

  /// 清空内存中的登录态。
  ///
  /// [clearPersisted] 为 true 时连本地保存的会话一起删除（退出登录、会话失效），
  /// 避免下次启动继续试探一个已经无效的会话；只有 App 退出这类场景才传 false。
  void clearSession({bool clearPersisted = true}) {
    _session?.close();
    _session = null;
    // Web 端：上游登录态保存在代理服务端（Worker 的 CookieJar），不在本进程里，
    // 光 close 掉本地会话并不会让它失效 —— 换号时下一个会话会直接复用上一个
    // 账号的登录态。这里显式要求下一次建立代理会话时先复位。
    // io 端是空实现（CookieJar 在本地，close 时已清空）。
    NjustSession.requestProxySessionReset();
    _portalType = null;
    _reusedScheduleResponse = null;
    _reusedScheduleSession = null;
    _graduateCourseQueryUrl = null;
    _graduateScoreQueryUrl = null;
    _graduateExamQueryUrl = null;
    _graduateStudentName = null;
    _activeUsername = null;
    _webVpnOutlineSession = null;
    _webVpnOutlineBasePath = null;
    // 换了账号，可见范围可能不同：下一轮高级搜索重新抓一次院系选项。
    _courseLocationFilterOptions = null;
    _clearPendingIdsAuth();
    clearQrLogin();
    if (clearPersisted) {
      unawaited(_clearPersistedSession());
      unawaited(
        credentialSink?.clearCredentials(reason: '退出登录或会话已失效') ??
            Future<void>.value(),
      );
    }
  }

  Future<void> _clearPersistedSession() async {
    await _sessionPersistence?.clear();
  }

  Map<String, String> _buildHeaders({String? referer}) {
    final headers = Map<String, String>.from(_headers);
    if (referer != null) {
      headers['Referer'] = referer;
    }
    return headers;
  }

  void _ensureLoggedIn(String body, {http.Response? response}) {
    if (_isLoginPageBody(body)) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'session_expired',
        step: '会话失效，被踢回登录页',
        detail: response == null ? '' : _responseSummary(response, body),
      );
      clearSession();
      throw SessionExpiredException('会话已失效，请重新登录');
    }
  }

  /// 执行一次业务请求；若期间检测到会话失效，则用本地保存的账号密码静默重登后重放。
  ///
  /// 只要用户没有手动退出（[silentReloginCredentialsProvider] 能提供凭据），
  /// 就会尝试重登若干次，成功则对用户完全无感；只有缺少凭据或重登仍失败时，
  /// 才把 [SessionExpiredException] 抛给上层，由界面提示重新登录。
  Future<T> _withSessionRecovery<T>(
    Future<T> Function() action, {
    String label = '',
    // 默认不延时：绝大多数调用都是用户点出来的（查询、同步、刷新），
    // 只有后台静默路径会显式传 true。详见 [_randomJitterDelay]。
    bool jitter = false,
  }) async {
    await _randomJitterDelay(jitter: jitter);
    for (var attempt = 0; ; attempt++) {
      final sessionBeforeAction = _session;
      try {
        return await action();
      } on SessionExpiredException {
        if (attempt >= _maxSessionRecoveryAttempts) rethrow;
        final recovered = await _attemptSilentRelogin();
        if (!recovered) rethrow;
        // 恢复成功必须体现为「会话被换成新实例」。还拿着触发失效的那一个，
        // 说明这次重登没有建立新的认证状态（典型是复用了同一份落盘会话），
        // 重放只会再撞一次同样的失效，白等一轮。
        if (identical(sessionBeforeAction, _session)) {
          _recordSessionReuse('会话失效，静默重登未替换会话实例，放弃重放');
          rethrow;
        }
        _recordSessionReuse(
          '${label.isEmpty ? '业务请求' : label}：会话失效，已静默重登并重放（第 ${attempt + 1} 次）',
        );
        // 对用户无感也要留痕：否则"偶尔要多等一会儿"永远查不出原因。
        _recordEvent(
          module: LogModule.http,
          eventType: 'retry_succeeded',
          step: '${label.isEmpty ? '业务请求' : label}：会话失效后重登重放成功',
          detail: '第 ${attempt + 1} 轮恢复',
        );
      }
    }
  }

  /// 单飞执行静默重登：并发的失效请求只会触发一次登录。
  Future<bool> _attemptSilentRelogin() {
    final existing = _silentReloginInFlight;
    if (existing != null) return existing;
    final future = _performSilentRelogin();
    _silentReloginInFlight = future;
    future.whenComplete(() {
      if (identical(_silentReloginInFlight, future)) {
        _silentReloginInFlight = null;
      }
    });
    return future;
  }

  Future<bool> _performSilentRelogin() async {
    final credentials = silentReloginCredentialsProvider?.call();
    if (credentials == null) {
      _recordSessionReuse('会话失效，但本地未保存账号密码，无法静默重登');
      return false;
    }
    if (credentials.password.isEmpty) {
      // 扫码登录只有学号与会话，没有密码。此时唯一能用的就是会话复用，
      // 而复用换来的正是刚被判失效的那个会话，重登不可能成功。
      // 直接交回界面提示重新登录（扫码用户重新扫码），不要白白发一轮请求。
      _recordSessionReuse('会话失效，本地没有保存密码（扫码登录），无法静默重登');
      return false;
    }

    for (var attempt = 1; attempt <= _maxSilentReloginAttempts; attempt++) {
      try {
        final ok = await login(
          username: credentials.username,
          password: credentials.password,
          isGraduateAccount: credentials.isGraduateAccount,
          // 必须真正重走统一身份认证：复用落盘会话只会把半失效状态装回来。
          forceFreshAuth: true,
        );
        if (ok) {
          _recordSessionReuse('会话失效，静默重登成功（第 $attempt 次）');
          if (attempt > 1) {
            // 瞬时异常后重试才成功：必须留痕，否则"网络抖了一下"永远看不见。
            _recordEvent(
              module: LogModule.http,
              eventType: 'retry_succeeded',
              step: '静默重登重试后成功',
              detail: '第 $attempt 次尝试',
            );
          }
          onSilentReloginSucceeded?.call();
          return true;
        }
      } catch (error) {
        if (!_isRetryableReloginFailure(error)) {
          // 账号、密码、验证码等确定性失败重试无意义，且可能触发风控锁定，直接放弃。
          _recordSessionReuse(
            '会话失效，静默重登终止（第 $attempt 次）：${_reloginErrorMessage(error)}',
          );
          return false;
        }
        _recordSessionReuse(
          '会话失效，静默重登遇瞬时异常（第 $attempt 次）：${_reloginErrorMessage(error)}',
        );
      }
      if (attempt < _maxSilentReloginAttempts) {
        await Future<void>.delayed(_silentReloginRetryDelay);
      }
    }
    return false;
  }

  /// 是否值得重试的瞬时失败（网络类）；确定性失败（账密/验证码）返回 false。
  bool _isRetryableReloginFailure(Object error) {
    final message = error.toString();
    const retryableMarkers = [
      'SocketException',
      'HttpException',
      'TimeoutException',
      'HandshakeException',
      'ClientException',
      'Connection',
    ];
    return retryableMarkers.any(message.contains);
  }

  String _reloginErrorMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  /// 判断响应体是不是“会话失效被踢回登录页”的页面。
  ///
  /// 本科教务存在两种登录页：新的统一身份认证（IDS，含 `pwdEncryptSalt` /
  /// `authserver/login`）和旧的强智教务登录页（GBK 编码，表单指向 `Verifyservlet`、
  /// 验证码 `verifycode.servlet`）。旧页体被 [ _decodeResponseBody ] 按 UTF-8 解码后
  /// 中文文案全是乱码，原本依赖中文（如“请先登录系统”）的判据会失效；因此这里补上
  /// 编码无关的 ASCII 标记，确保会话过期返回旧登录页时也能被识别，而不是被当成空课表。
  bool _isLoginPageBody(String body) {
    return body.contains('请先登录系统') ||
        body.contains('登录个人中心') ||
        body.contains('pwdEncryptSalt') ||
        body.contains('authserver/login') ||
        body.contains('Verifyservlet') ||
        body.contains('verifycode.servlet');
  }

  /// 错误信息里唯一可用的客观事实：HTTP 状态码。
  ///
  /// 不再拼体积与「页面可能已改版」：体积是 UTF-16 码元数而非字节数，且对定位
  /// 问题没有作用；「改版」是猜测，已由调用方按页面实际内容分支取代。
  String _responseSummary(http.Response response, String body) =>
      'HTTP ${response.statusCode}';

  /// 页面自己给出的提示文本；取不到时返回 null。
  ///
  /// 教务在 200 里返回「有内容但没有课表」的页面时（选课限制、学期未开放等），
  /// 原因只写在页面里。这里原样取出，交给调用方展示，不在客户端猜原因。
  ///
  /// 顺序：先找已知的提示容器；都不命中且全页可见文本很短（提示页的典型形态）
  /// 时，退回用正文。压缩空白并截断到 60 字，避免把整页导航塞进提示。
  @visibleForTesting
  static String? extractPageNotice(dom.Document document) {
    const selectors = [
      '#formErrorTip',
      '.Nsb_prompt',
      '#showErrorTip',
      '.errorMessage',
      '.prompt',
    ];
    for (final selector in selectors) {
      final text = _singleLine(document.querySelector(selector)?.text);
      if (text != null) return text;
    }
    for (final node in document.querySelectorAll('script, style')) {
      node.remove();
    }
    final bodyText = _singleLine(document.body?.text);
    if (bodyText == null || bodyText.runes.length > 200) return null;
    return _truncate(bodyText, 60);
  }

  static String? _singleLine(String? raw) {
    final text = (raw ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? null : text;
  }

  static String _truncate(String text, int maxRunes) =>
      text.runes.length <= maxRunes
      ? text
      : String.fromCharCodes(text.runes.take(maxRunes));

  /// 记录 App 侧解析结果。
  ///
  /// [detail] 只是给人看的摘要；[data] 非空时会把解析出来的完整字段（不省略
  /// 任何条目、不做折叠）以 JSON 追加在摘要后面，方便离线对照原始响应定位
  /// 解析问题。日志里既有摘要，也有全部数据。
  void _recordParsed(String step, String detail, {Object? data}) {
    final buffer = StringBuffer(detail);
    if (data != null) {
      buffer
        ..writeln()
        ..writeln('完整数据（JSON）：')
        ..write(const JsonEncoder.withIndent('  ').convert(data));
    }
    _diagnostics?.add(step: step, detail: buffer.toString(), isResult: true);
  }

  List<String> _uniqueTitles(Iterable<String> titles) {
    final unique = <String>[];
    for (final title in titles) {
      // 课程名可能含分组后缀（如“体育（Ⅳ）-足球2”），日志里统一压平成单行。
      final trimmed = title.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (trimmed.isEmpty || unique.contains(trimmed)) continue;
      unique.add(trimmed);
    }
    return unique;
  }

  /// 把标题列表拼成摘要。默认全部列出，不再只保留前几项。
  ///
  /// 旧版本在这里取前 8 项加“等 N 项”，排查解析时看不到后面的课程 / 成绩；
  /// 现在完整输出（原始字段数据另见 [_recordParsed] 的 JSON 部分）。
  String _joinTitles(List<String> titles, {int? maxItems}) {
    if (titles.isEmpty) return '无';
    if (maxItems == null || titles.length <= maxItems) {
      return titles.join('、');
    }
    return titles.take(maxItems).join('、');
  }

  NjustSession _requireSession() {
    final session = _session;
    if (session == null) {
      throw SessionExpiredException('当前未登录，请重新登录');
    }
    return session;
  }

  Future<void> refreshIdsCaptcha(
    String username, {
    required bool isGraduateAccount,
  }) async {
    final normalizedUsername = username.trim();
    if (normalizedUsername.isEmpty) return;
    await _prepareIdsAuth(
      normalizedUsername,
      forceRefresh: true,
      requireCaptcha: true,
      accountType: isGraduateAccount
          ? _PortalType.graduate
          : _PortalType.undergraduate,
    );
  }

  Future<Uint8List?> checkIdsCaptchaRequirement(
    String username, {
    required bool isGraduateAccount,
  }) async {
    final normalizedUsername = username.trim();
    if (normalizedUsername.isEmpty) return null;
    final authContext = await _prepareIdsAuth(
      normalizedUsername,
      forceRefresh: true,
      accountType: isGraduateAccount
          ? _PortalType.graduate
          : _PortalType.undergraduate,
    );
    return authContext.captchaImageBytes;
  }

  void clearPendingIdsAuth() {
    _clearPendingIdsAuth();
  }

  // ---------------------------------------------------------------------------
  // 失物招领（ehall 旧门户的 swzlxt 微应用，移动端 api）
  // ---------------------------------------------------------------------------

  /// 移动端接口前缀。
  ///
  /// PC 端的 `itemFind/*`、`modelpage/*` 会被 nginx 兜底成 403 图片，只有
  /// `api/*` 是移动端在用的正式接口；`type` 也随之为 `xw`（失物）而不是
  /// PC 端的 `sw`。
  static const _ehallSwzlBase =
      'https://ehall.njust.edu.cn/publicappnew/sys/swzlxt/api';
  static const _ehallSwzlPageUrl =
      'https://ehall.njust.edu.cn/publicappnew/sys/swzlxt/mobile/lostFound/index.html';

  /// 用师生服务平台自己的初始化接口当 CAS service。
  ///
  /// service 只用来让 ehall 网关种下域级 `MOD_AUTH_CAS`（换到的 ST 不参与后续
  /// 业务请求），因此任意 ehall 下的地址都能用。这里选 `getRouteConfig.do`：
  /// 它就是该微应用的初始化接口，不需要参数，且不需要长版 `_WEU` 就能返回 200
  /// （实测 408 字节）；换成 `consult/*` 这类 PC 端接口会在换票最后一跳拿到
  /// 403 错误页，换成失物招领的列表接口则会顺带触发一次无关查询。
  static const _idsEhallLoginUrl =
      'https://ids.njust.edu.cn/authserver/login?service=https%3A%2F%2Fehall.njust.edu.cn%2Fpublicappnew%2Fsys%2Fzxzxapp%2FconfigSet%2Fnoraml%2FgetRouteConfig.do';

  /// 正在进行的 ehall 换票；并发调用共享同一次，避免各换一张 ST。
  Future<void>? _ehallSessionFuture;

  /// [_ehallSessionFuture] 是为哪个会话实例发起的。
  ///
  /// 换会话后旧换票的结论不能转嫁给新会话，因此必须记住它的归属。
  NjustSession? _ehallSessionFutureOwner;

  /// 已经在本进程内确认过 ehall 会话的会话实例。
  ///
  /// 用它代替「本地有无 `MOD_AUTH_CAS`」当判据：换会话（登录、静默重登、
  /// 退出）时 `_session` 换成新实例，这里的 identity 自然不再匹配，下一次
  /// ehall 请求会重新换票，不需要在每个赋值点手动复位。
  NjustSession? _ehallVerifiedSession;

  /// 确保 ehall 旧门户已有 CAS 会话。
  ///
  /// 登录流程只覆盖了 ehall2，ehall 需要单独换一次票据；换到之后 CookieJar
  /// 会保存 `MOD_AUTH_CAS`，同一会话后续请求不再重复跳转。
  ///
  /// **判据是「这个会话实例已经确认过」，不是「CookieJar 里有没有票」。**
  /// `MOD_AUTH_CAS` 是服务端的会话票：服务端超时判它失效后，客户端那张票
  /// 依然在（session cookie 没有 expires，`hasCookieFor` 恒为 true），于是
  /// 换票被永久跳过，后续请求一直带着废票敲 ehall — 表现就是这两个功能长期
  /// 打不开、只有清应用数据才恢复（2026-11-24 手机端实测）。
  ///
  /// 代价是每个会话周期多一次 CAS 往返（实测 200~500ms），换来的是不依赖
  /// 一张可能已经作废的票。
  ///
  /// **并发保护**：CAS 的 ST 一次性有效，多个请求同时换票会让后一张把前一张
  /// 作废，表现就是「重登重放成功」但下一次请求仍然 302。这里把并发调用合并
  /// 成一次，完成后再放开。
  Future<void> _ensureEhallSession(NjustSession session) {
    if (identical(_ehallVerifiedSession, session)) {
      return Future<void>.value();
    }
    // 正在进行的换票只能给发起它的那个会话复用。登录或静默重登换成新实例后，
    // 旧会话的换票可能还在飞：让它继续等，新会话就要白等一次超时，然后拿到
    // 一个属于旧会话的结论。
    final inFlight = _ehallSessionFuture;
    if (inFlight != null && identical(_ehallSessionFutureOwner, session)) {
      return inFlight;
    }
    late final Future<void> future;
    future = _doEnsureEhallSession(session).whenComplete(() {
      if (identical(_ehallSessionFuture, future)) {
        _ehallSessionFuture = null;
        _ehallSessionFutureOwner = null;
      }
    });
    _ehallSessionFuture = future;
    _ehallSessionFutureOwner = session;
    return future;
  }

  static final Uri _ehallOrigin = Uri.parse('https://ehall.njust.edu.cn/');

  Future<void> _doEnsureEhallSession(NjustSession session) async {
    final ehall = _ehallOrigin;
    // 换票前先丢掉这一张。这一轮换票成功与否只能由这一轮的响应证明；
    // 留着上一轮的 `MOD_AUTH_CAS`，「换到票没有」的检查就恒为真。
    //
    // 只删这一张，不动同域的 `_WEU` 等状态：那些是业务接口在用的凭据，
    // 换票失败时它们未必无效，一并清掉会扩大影响面（彻底重置在
    // [_resetEhallSession] 里做）。
    _diagnostics?.add(
      step: 'ehall 会话',
      detail:
          '开始换票（换票前 ehall 现有 Cookie：'
          '${_describeCookieNames(session, ehall)}）',
    );
    session.dropCookiesFor(ehall, name: 'MOD_AUTH_CAS');
    _ehallVerifiedSession = null;
    final response = await session.get(
      Uri.parse(_idsEhallLoginUrl),
      headers: _buildHeaders(),
      label: 'ehall 登录',
    );
    final body = _decodeResponseBody(response.bodyBytes);
    // 三个判据缺一不可：
    // 1. 换票后拿到了票。Cookie 已在换票前清空，这张票只能是本次签发的；
    // 2. 最终响应是 200。3xx 说明跟随跳转没有走完；
    // 3. 正文不是登录页。CASTGC 失效时 authserver 直接回 200 登录页、不跳转，
    //    只看前两条会把它误判成换票成功。
    // 通道模式（WebVPN 或 Web 端代理）下，业务系统的 Cookie 由上游保存，
    // 本地只有网关门票，`hasCookieFor` 必然为 false。此时这条判据没有意义，
    // 只能以「响应是否为登录页」为准，否则每次换票都会被误判成失败。
    final hasTicket = session.cookiesManagedFor(ehall)
        ? response.statusCode == 200
        : session.hasCookieFor(ehall, 'MOD_AUTH_CAS');
    final expired =
        !hasTicket || response.statusCode != 200 || _isLoginPageBody(body);
    if (expired) {
      // 这一轮换票写回来的 Cookie 同样不能用，一并丢掉，避免下一轮又被当成有效票。
      session.dropCookiesFor(ehall);
      _diagnostics?.add(
        step: 'ehall 会话',
        detail:
            '换票失败（HTTP ${response.statusCode}）；换票后 ehall Cookie：'
            '${_describeCookieNames(session, ehall)}',
        isError: true,
      );
      throw SessionExpiredException(
        '统一身份认证会话已失效，请重新登录'
        '（换票后 ehall 仅有 Cookie：'
        '${_describeCookieNames(session, ehall)}；'
        '${_responseSummary(response, body)}）',
      );
    }
    _ehallVerifiedSession = session;
    _diagnostics?.add(
      step: 'ehall 会话',
      detail:
          '换票成功（HTTP ${response.statusCode}）；'
          'ehall Cookie：${_describeCookieNames(session, ehall)}',
    );
  }

  /// 把某个域的 Cookie 名称拼成一行，供诊断日志判断「哪张票没拿到」。
  String _describeCookieNames(NjustSession session, Uri uri) {
    final names = session.cookieNamesFor(uri);
    return names.isEmpty ? '（无）' : names.join(', ');
  }

  /// ehall 旧门户的业务响应是不是「已经被踢回统一身份认证」。
  ///
  /// 两个判据，都不依赖本地 Cookie 是否存在：
  /// 1. 3xx 且 Location 指向 CAS 登录（票还在，但网关不认）；
  /// 2. 200 但正文是登录页（网关直接回登录页而不是跳转）。
  ///
  /// 之所以必须单独判：swzlxt 的接口用的是 `followRedirects: false`，
  /// 被踢回时拿到的是一个干净的 302，服务端既没报错也没返回业务数据。
  bool _isEhallSessionExpired(http.Response response, String body) {
    if (response.statusCode >= 300 && response.statusCode < 400) {
      final location = response.headers['location']?.toLowerCase() ?? '';
      if (location.contains('authserver/login') ||
          location.contains('cas/login') ||
          location.contains('/login?service=') ||
          location.contains('ehall.njust.edu.cn/login')) {
        return true;
      }
    }
    return response.statusCode == 200 && _isLoginPageBody(body);
  }

  /// 丢掉 ehall 旧门户的本地凭据，让下一次请求必须重新换票。
  ///
  /// 一起清掉整个域而不是只删 `MOD_AUTH_CAS`：同域还有 `_WEU`（PC 接口的
  /// 长版凭据）等状态，留着旧的照样会被当成可用。
  void _resetEhallSession() {
    _session?.dropCookiesFor(_ehallOrigin);
    _ehallVerifiedSession = null;
  }

  /// 记录并抛出「ehall 会话失效」，同时丢掉本地那张废票。
  ///
  /// 必须抛 [SessionExpiredException] 而不是普通异常：只有它会走进
  /// [_withSessionRecovery] 的静默重登 + 重放。普通异常会直接把页面钉在
  /// 错误态，用户只能重装或清数据。
  Never _throwEhallSessionExpired(
    String action,
    http.Response response,
    String body,
  ) {
    // 不清掉的话，下一次换票又会因为"本地已有票"而被跳过 —— 这正是
    // 2026-11-24 手机端长期打不开失物招领的根因。
    _resetEhallSession();
    _diagnostics?.add(
      step: 'ehall 会话',
      detail: '$action 被踢回统一身份认证，已丢弃本地 ehall 凭据，等待重新认证',
      isError: true,
    );
    throw SessionExpiredException(
      '$action 被踢回统一身份认证（${_responseSummary(response, body)}）',
    );
  }

  Map<String, String> get _ehallSwzlHeaders => {
    'Accept': 'application/json, text/plain, */*',
    'User-Agent': _desktopUserAgent,
    'Referer': _ehallSwzlPageUrl,
    'X-Requested-With': 'XMLHttpRequest',
  };

  /// 失物招领列表。
  ///
  /// [type] 区分招领（zl）与失物（xw）；[itemType] 为类别代码，`all` 表示不过滤。
  Future<({List<LostFoundItem> items, int total})> fetchLostFoundItems({
    required LostFoundType type,
    String itemType = 'all',
    String searchText = '',
    int pageNumber = 1,
    int pageSize = 10,
  }) {
    if (isDemoSession) {
      final items = DemoData.lostFoundItems(_demoSession!, type)
          .where(
            (item) =>
                (itemType == 'all' || item.categoryCode == itemType) &&
                (searchText.trim().isEmpty ||
                    item.title.contains(searchText.trim()) ||
                    item.description.contains(searchText.trim())),
          )
          .toList(growable: false);
      return Future.value((items: items, total: items.length));
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final uri = Uri.parse('$_ehallSwzlBase/getLostAndFoundPagiNation.do')
          .replace(
            queryParameters: {
              'type': type.code,
              'itemType': itemType,
              'searchText': searchText,
              'pageNumber': '$pageNumber',
              'pageSize': '$pageSize',
            },
          );
      final response = await session.get(
        uri,
        headers: _ehallSwzlHeaders,
        followRedirects: false,
        label: '失物招领列表',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('失物招领请求', response, body);
      }
      if (response.statusCode != 200) {
        throw Exception('失物招领请求失败（${_responseSummary(response, body)}）');
      }
      final payload = jsonDecode(body);
      if (payload is! Map) {
        throw Exception('失物招领数据格式异常（${_responseSummary(response, body)}）');
      }
      final rawItems = payload['items'];
      final items = rawItems is List
          ? [
              for (final item in rawItems)
                if (item is Map) LostFoundItem.fromJson(item),
            ]
          : const <LostFoundItem>[];
      final total = (payload['total'] as num?)?.toInt() ?? items.length;
      // 条数单独记一条：HTTP 200 + 0 条 与 HTTP 200 + 10 条 在报文里要看半天，
      // 这一行直接回答「到底拿到数据没有」。
      _recordParsed(
        '失物招领列表',
        '${type.code} 第 $pageNumber 页：${items.length} 条，共 $total 条'
            '（itemType=$itemType，关键词=${searchText.isEmpty ? '无' : searchText}）',
        data: {
          'type': type.code,
          'pageNumber': pageNumber,
          'itemType': itemType,
          'search': searchText,
          'total': total,
          'items': items.map((item) => item.toJson()).toList(),
        },
      );
      return (items: items, total: total);
    }, label: '失物招领');
  }

  /// 我发布的记录；响应字段是 totalSize / rows，与公共列表不同。
  Future<({List<LostFoundItem> items, int total})> fetchMyLostFoundItems({
    required LostFoundType type,
    int pageNumber = 1,
    int pageSize = 10,
  }) {
    if (isDemoSession) {
      final items = DemoData.lostFoundItems(_demoSession!, type)
          .where((item) => item.ownerId == DemoSession.studentId)
          .toList(growable: false);
      return Future.value((items: items, total: items.length));
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final uri = Uri.parse('$_ehallSwzlBase/getMyItemPagination.do').replace(
        queryParameters: {
          'type': type.code,
          'pageNumber': '$pageNumber',
          'pageSize': '$pageSize',
        },
      );
      final response = await session.get(
        uri,
        headers: _ehallSwzlHeaders,
        followRedirects: false,
        label: '我发布的失物招领',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('读取我发布的内容', response, body);
      }
      if (response.statusCode != 200) {
        throw Exception('读取我发布的内容失败（${_responseSummary(response, body)}）');
      }
      final payload = jsonDecode(body);
      if (payload is! Map) {
        throw Exception('我发布的内容格式异常（${_responseSummary(response, body)}）');
      }
      final rawItems = payload['rows'] ?? payload['items'];
      final items = rawItems is List
          ? [
              for (final item in rawItems)
                if (item is Map) LostFoundItem.fromJson(item),
            ]
          : const <LostFoundItem>[];
      final total =
          (payload['totalSize'] as num?)?.toInt() ??
          (payload['total'] as num?)?.toInt() ??
          items.length;
      _recordParsed(
        '我发布的失物招领',
        '${type.code} 第 $pageNumber 页：${items.length} 条，共 $total 条',
        data: {
          'type': type.code,
          'pageNumber': pageNumber,
          'pageSize': pageSize,
          'total': total,
          'items': items.map((item) => item.toJson()).toList(),
        },
      );
      return (items: items, total: total);
    }, label: '我发布的失物招领');
  }

  /// 我发布的全部记录，**包含已关闭（`ZT=OFF`）的历史**。
  ///
  /// 移动端 `getMyItemPagination.do` 只返回进行中的记录；历史在 PC 端
  /// `modelpage/*` 里，且必须用 **POST**（GET 会被 nginx 兜底成 403 图片）。
  ///
  /// ⚠️ 这个接口是**管理端列表**，返回全校所有记录，必须按 `DJRGH`
  /// （登记人工号）筛出自己发布的那部分，否则会看到所有人的失物招领。
  Future<({List<LostFoundItem> items, int total})> fetchMyAllLostFound({
    required LostFoundType type,
  }) {
    if (isDemoSession) {
      return fetchMyLostFoundItems(type: type, pageSize: 100);
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final userId = await _currentEhallUserId(session);
      if (userId.isEmpty) {
        throw Exception('读取学号失败，无法筛选出我发布的记录');
      }
      final isFound = type == LostFoundType.found;
      final uri = Uri.parse(
        'https://ehall.njust.edu.cn/publicappnew/sys/swzlxt/modelpage/'
        '${isFound ? 'swzlxxgl/zl_select' : 'xwxxgl/xwxx_select'}.do',
      );
      final response = await session.postForm(
        uri,
        headers: _ehallSwzlHeaders,
        label: '我发布的全部记录',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('读取历史记录', response, body);
      }
      if (response.statusCode != 200) {
        throw Exception('读取历史记录失败（${_responseSummary(response, body)}）');
      }
      final payload = jsonDecode(body);
      if (payload is! Map) {
        throw Exception('历史记录格式异常（${_responseSummary(response, body)}）');
      }
      final datas = payload['datas'];
      final section = datas is Map
          ? datas[isFound ? 'zl_select' : 'xwxx_select']
          : null;
      final rawItems = section is Map ? section['rows'] : null;
      final items = rawItems is List
          ? [
              for (final item in rawItems)
                if (item is Map &&
                    (item['DJRGH']?.toString() ?? '').trim() == userId)
                  LostFoundItem.fromJson(item),
            ]
          : const <LostFoundItem>[];
      // 接口的 totalSize 是全校条数，不能直接用。
      _recordParsed(
        '我发布的历史失物招领',
        '${type.code}：${items.length} 条',
        data: {
          'type': type.code,
          'userId': userId,
          'items': items.map((item) => item.toJson()).toList(),
        },
      );
      return (items: items, total: items.length);
    }, label: '我发布的历史');
  }

  /// 写操作前的归属校验。
  ///
  /// 学校接口只认 URL 里的 `WID`，**不校验归属**：拿到别人的 WID 就能改
  /// 能关，编辑还会把 `DJRGH` 覆盖成操作者学号。App 侧必须自己补一道。
  Future<void> _assertOwnership(
    NjustSession session, {
    required String wid,
    required String ownerId,
  }) async {
    final currentId = await _currentEhallUserId(session);
    if (currentId.isEmpty) {
      throw Exception('无法确认当前登录学号，已中止操作');
    }
    if (ownerId.isEmpty) {
      throw Exception('无法确认这条记录的发布人，已中止操作（WID=$wid）');
    }
    if (ownerId != currentId) {
      throw Exception('这条记录不是你发布的，已中止操作');
    }
  }

  /// 当前 ehall 用户的学号；失败返回空串。
  ///
  /// 唯一的例外是「被踢回统一身份认证」：那个必须往上抛，否则调用方只看到
  /// 「读取学号失败」这种业务文案，静默重登永远不会触发。
  Future<String> _currentEhallUserId(NjustSession session) async {
    try {
      final response = await session.get(
        Uri.parse(
          'https://ehall.njust.edu.cn/publicappnew/sys/itservicecommon/api/'
          'getUserDetails.do',
        ),
        headers: _ehallSwzlHeaders,
        label: 'ehall 用户信息',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('读取学号', response, body);
      }
      if (response.statusCode != 200) return '';
      final payload = jsonDecode(body);
      if (payload is! Map) return '';
      final info = payload['info'];
      if (info is! List || info.isEmpty) return '';
      return (info[0] ?? '').toString().trim();
    } on SessionExpiredException {
      rethrow;
    } catch (_) {
      return '';
    }
  }

  /// 把一条已关闭（`ZT=OFF`）的记录重新置为进行中。
  ///
  /// 接口是 `saveOrUpdateItemInfo.do` 带 `ZT=ON`。注意两个副作用：
  /// - `FBSJ` 会被刷新为当前时间，前台看起来像刚发布；
  /// - 图片（`WPZP`）不传也会保留。
  Future<void> reactivateLostFound({
    required LostFoundType type,
    required LostFoundDetail detail,
  }) {
    if (isDemoSession) return Future.value();
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      await _assertOwnership(session, wid: detail.wid, ownerId: detail.ownerId);
      final user = await fetchEhallUser();
      // 联系方式原样回传，不再补 `86-`：前缀只是历史数据里的噪音，
      // 微信 / QQ 类联系方式被加上去后前台会显示成「86-微信号」。
      final phone = detail.contactPhone.trim();
      final uri = Uri.parse('$_ehallSwzlBase/saveOrUpdateItemInfo.do').replace(
        queryParameters: {
          'type': type.code,
          'userId': user.id,
          'WID': detail.wid,
          'BT': detail.title,
          'LXFS': phone,
          'LXFSLX': detail.contactTypeCode.isEmpty
              ? 'LXFS_SJ'
              : detail.contactTypeCode,
          'LXRXM': detail.contactName,
          'WPLX': detail.categoryCode.isEmpty ? 'WP_QT' : detail.categoryCode,
          'WPMS': detail.description,
          'LQDD': detail.pickupPlace.isEmpty ? '线下联系自取' : detail.pickupPlace,
          'ZT': 'ON',
        },
      );
      final response = await session.get(
        uri,
        headers: _ehallSwzlHeaders,
        followRedirects: false,
        label: '重新发布失物招领',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('重新发布', response, body);
      }
      final payload = jsonDecode(body);
      if (payload is! Map || payload['success'] != true) {
        throw Exception('重新发布失败（${_responseSummary(response, body)}）');
      }
    }, label: '重新发布失物招领');
  }

  /// 删除（关闭）一条自己发布的记录。
  ///
  /// `type` 必须与记录类型一致：失物用 `sw`，招领用 `zl`（已实测可删除）。
  /// 传错时接口仍返回 `success: true`，但什么都不会删——表现就是
  /// 「提示成功、刷新又回来」。
  Future<void> removeLostFoundItem(
    String wid, {
    required bool isLost,
    required String ownerId,
  }) {
    if (isDemoSession) return Future.value();
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      await _assertOwnership(session, wid: wid, ownerId: ownerId);
      final uri = Uri.parse(
        '$_ehallSwzlBase/itemRemoveByWid.do',
      ).replace(queryParameters: {'WID': wid, 'type': isLost ? 'sw' : 'zl'});
      final response = await session.get(
        uri,
        headers: _ehallSwzlHeaders,
        followRedirects: false,
        label: '关闭失物招领',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('关闭失物招领', response, body);
      }
      final payload = jsonDecode(body);
      if (payload is! Map || payload['success'] != true) {
        throw Exception('关闭失败（${_responseSummary(response, body)}）');
      }
    }, label: '关闭失物招领');
  }

  /// 失物招领详情；找不到返回 null。
  Future<LostFoundDetail?> fetchLostFoundDetail(
    String wid, {
    required LostFoundType type,
  }) {
    if (isDemoSession) {
      return Future.value(DemoData.lostFoundDetail(_demoSession!, wid, type));
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final uri = Uri.parse(
        '$_ehallSwzlBase/getItemDetailById.do',
      ).replace(queryParameters: {'WID': wid, 'type': type.code});
      final response = await session.get(
        uri,
        headers: _ehallSwzlHeaders,
        followRedirects: false,
        label: '失物招领详情',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('失物招领详情', response, body);
      }
      if (response.statusCode != 200) {
        throw Exception('失物招领详情请求失败（${_responseSummary(response, body)}）');
      }
      final payload = jsonDecode(body);
      if (payload is! Map) return null;
      // 移动端直接返回记录本身；保留一层 data 兼容后续包装。
      final data = payload['data'];
      final map = data is Map ? data : payload;
      final detail = LostFoundDetail.fromJson(map);
      return detail.wid.isEmpty ? null : detail;
    }, label: '失物招领详情');
  }

  static const _ehallFileBase =
      'https://ehall.njust.edu.cn/publicappnew/sys/emapcomponent/file';

  /// 附件列表缓存：同一个 WPZP 在列表和详情里只查一次。
  final Map<String, List<LostFoundAttachment>> _lostFoundAttachments = {};

  /// WPZP → 附件列表。`WPZP` 是业务外键，必须 POST 才能拿到 `items`。
  Future<List<LostFoundAttachment>> fetchLostFoundAttachments(String token) {
    if (isDemoSession) return Future.value(const []);
    final cached = _lostFoundAttachments[token];
    if (cached != null) return Future.value(cached);
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final response = await session.postForm(
        Uri.parse('$_ehallFileBase/getUploadedAttachment/$token.do'),
        headers: _ehallSwzlHeaders,
        followRedirects: false,
        label: '失物招领附件',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (response.statusCode != 200) return const <LostFoundAttachment>[];
      final payload = jsonDecode(body);
      if (payload is! Map) return const <LostFoundAttachment>[];
      final items = payload['items'];
      if (items is! List) return const <LostFoundAttachment>[];
      final result = [
        for (final item in items)
          if (item is Map) LostFoundAttachment.fromJson(item),
      ];
      _lostFoundAttachments[token] = result;
      return result;
    }, label: '失物招领附件');
  }

  /// 下载一张附件图片；只接受 PNG / JPEG，避免把错误页当成图片。
  Future<Uint8List?> fetchLostFoundImage(String path) {
    if (isDemoSession) return Future.value(DemoData.noImage);
    if (path.isEmpty) return Future.value(null);
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final uri = Uri.parse(
        path.startsWith('http') ? path : 'https://ehall.njust.edu.cn$path',
      );
      final response = await session.get(
        uri,
        headers: _ehallSwzlHeaders,
        label: '失物招领图片',
      );
      if (response.statusCode != 200) return null;
      final bytes = response.bodyBytes;
      if (bytes.length < 8) return null;
      final isPng = bytes[0] == 0x89 && bytes[1] == 0x50;
      final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8;
      return isPng || isJpeg ? bytes : null;
    }, label: '失物招领图片');
  }

  /// 列表缩略图（小图优先）。
  Future<Uint8List?> fetchLostFoundThumbnail(String token) async {
    if (isDemoSession) return DemoData.noImage;
    final attachments = await fetchLostFoundAttachments(token);
    if (attachments.isEmpty) return null;
    final image = attachments.firstWhere(
      (item) => item.isImage,
      orElse: () => attachments.first,
    );
    // 列表用中图：小图只有 128px 左右，88dp 在 3x 屏上会明显发糊。
    final url = image.middleUrl.isNotEmpty
        ? image.middleUrl
        : (image.smallUrl.isNotEmpty ? image.smallUrl : image.fileUrl);
    return fetchLostFoundImage(url);
  }

  /// 详情原图。
  Future<Uint8List?> fetchLostFoundOriginalImage(String token) async {
    if (isDemoSession) return DemoData.noImage;
    final attachments = await fetchLostFoundAttachments(token);
    if (attachments.isEmpty) return null;
    final image = attachments.firstWhere(
      (item) => item.isImage,
      orElse: () => attachments.first,
    );
    return fetchLostFoundImage(image.fileUrl);
  }

  /// 发布者信息：学号、姓名、手机号。
  ///
  /// 手机号是接口原值，历史上带 `86-` 前缀；需要展示时走
  /// `stripPhoneCountryPrefix` 剥掉。
  Future<({String id, String name, String phone})> fetchEhallUser() {
    if (isDemoSession) {
      return Future.value((
        id: DemoSession.studentId,
        name: DemoSession.studentName,
        phone: '13800000000',
      ));
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final response = await session.get(
        Uri.parse(
          'https://ehall.njust.edu.cn/publicappnew/sys/itservicecommon/api/getUserDetails.do',
        ),
        headers: _ehallSwzlHeaders,
        label: 'ehall 用户信息',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('读取用户信息', response, body);
      }
      if (response.statusCode != 200) {
        throw Exception('读取用户信息失败（${_responseSummary(response, body)}）');
      }
      final payload = jsonDecode(body);
      if (payload is! Map) return (id: '', name: '', phone: '');
      final info = payload['info'];
      final id = info is List && info.isNotEmpty
          ? info[0]?.toString() ?? ''
          : '';
      final name = info is List && info.length > 1
          ? info[1]?.toString() ?? ''
          : '';
      return (id: id, name: name, phone: payload['phone']?.toString() ?? '');
    }, label: 'ehall 用户信息');
  }

  /// 发布一条失物 / 招领。
  ///
  /// 接口是 GET，参数全部放在 query string；联系方式原样提交，不再补
  /// `86-` 前缀。返回新记录的 WID。
  Future<String> publishLostFound({
    required LostFoundType type,
    required String title,
    required String description,
    required String categoryCode,
    required String contactName,
    required String contactPhone,
    required String contactType,
    String pickupPlace = '线下联系自取',
    String? imageToken,
    String? wid,
    String? ownerId,
  }) {
    if (isDemoSession) {
      return Future.value(
        wid?.trim().isNotEmpty == true ? wid! : 'demo-found-new',
      );
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      // 带 WID 就是编辑既有记录：先确认它是自己的，避免误改他人内容
      // （学校接口会直接把 DJRGH 覆盖成操作者学号，不可还原）。
      if (wid != null && wid.isNotEmpty) {
        await _assertOwnership(session, wid: wid, ownerId: ownerId ?? '');
      }
      final user = await fetchEhallUser();
      // 联系方式按用户输入原样提交。早期版本会补 `86-` 前缀，结果微信 /
      // QQ 这类非手机号也被加了国家码，详情页只能再剥一遍。
      final phone = contactPhone.trim();
      final uri = Uri.parse('$_ehallSwzlBase/saveOrUpdateItemInfo.do').replace(
        queryParameters: {
          'type': type.code,
          'userId': user.id,
          'BT': title,
          'LXFS': phone,
          'LXFSLX': contactType,
          'LXRXM': contactName,
          'WPLX': categoryCode,
          'WPMS': description,
          'LQDD': pickupPlace,
          // 部分更新：不传 WPZP 时原图保留；WID 为空会变成“更新空记录”，
          // 所以只在编辑且确实有 WID 时带上。
          if (imageToken != null && imageToken.isNotEmpty) 'WPZP': imageToken,
          if (wid != null && wid.isNotEmpty) 'WID': wid,
        },
      );
      final response = await session.get(
        uri,
        headers: _ehallSwzlHeaders,
        followRedirects: false,
        label: '发布失物招领',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      if (_isEhallSessionExpired(response, body)) {
        _throwEhallSessionExpired('发布失物招领', response, body);
      }
      final payload = jsonDecode(body);
      if (payload is! Map || payload['success'] != true) {
        throw Exception('发布失败（${_responseSummary(response, body)}）');
      }
      final data = payload['data'];
      return data is Map ? (data['WID']?.toString() ?? '') : '';
    }, label: '发布失物招领');
  }

  /// 上传一张配图并转正，返回可写入 `WPZP` 的 fileToken。
  ///
  /// 两步缺一不可：只上传文件在临时区，查询附件时拿不到 `items`；绑定之后
  /// 才会生成三级图。
  Future<String> uploadLostFoundImage({
    required Uint8List bytes,
    required String filename,
  }) {
    if (isDemoSession) return Future.value('demo-lost-found-image-token');
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final scope =
          '${DateTime.now().millisecondsSinceEpoch}'
          '${math.Random().nextInt(90) + 10}';
      final fileToken = '${scope}1';
      final boundary =
          '----PearSchedule${DateTime.now().microsecondsSinceEpoch}';
      final mime = filename.toLowerCase().endsWith('.png')
          ? 'image/png'
          : 'image/jpeg';

      final upload = BytesBuilder(copy: false);
      void field(String name, String value) {
        upload.add(
          utf8.encode(
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="$name"\r\n\r\n'
            '$value\r\n',
          ),
        );
      }

      field('scope', scope);
      field('fileToken', fileToken);
      field('storeId', 'image');
      upload.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; '
          'filename="$filename"\r\n'
          'Content-Type: $mime\r\n\r\n',
        ),
      );
      upload.add(bytes);
      upload.add(utf8.encode('\r\n--$boundary--\r\n'));
      final uploadResponse = await session.sendBytes(
        'POST',
        Uri.parse('$_ehallFileBase/uploadTempFile.do'),
        headers: {
          ..._ehallSwzlHeaders,
          'Content-Type': 'multipart/form-data; boundary=$boundary',
        },
        bodyBytes: upload.takeBytes(),
        followRedirects: false,
        label: '失物招领图片上传',
      );
      final uploadBody = _decodeResponseBody(uploadResponse.bodyBytes);
      final uploadJson = jsonDecode(uploadBody);
      if (uploadJson is! Map || uploadJson['success'] != true) {
        throw Exception(
          '图片上传失败（${_responseSummary(uploadResponse, uploadBody)}）',
        );
      }

      final bind = BytesBuilder(copy: false);
      void bindField(String name, String value) {
        bind.add(
          utf8.encode(
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="$name"\r\n\r\n'
            '$value\r\n',
          ),
        );
      }

      bindField('scope', scope);
      bindField('fileToken', fileToken);
      bindField('attachmentParam', '{"storeId":"image"}');
      bind.add(utf8.encode('--$boundary--\r\n'));
      final bindResponse = await session.sendBytes(
        'POST',
        Uri.parse('$_ehallFileBase/saveAttachment.do'),
        headers: {
          ..._ehallSwzlHeaders,
          'Content-Type': 'multipart/form-data; boundary=$boundary',
        },
        bodyBytes: bind.takeBytes(),
        followRedirects: false,
        label: '失物招领图片绑定',
      );
      final bindBody = _decodeResponseBody(bindResponse.bodyBytes);
      final bindJson = jsonDecode(bindBody);
      if (bindJson is! Map || bindJson['success'] != true) {
        throw Exception('图片绑定失败（${_responseSummary(bindResponse, bindBody)}）');
      }
      return fileToken;
    }, label: '失物招领图片上传');
  }

  // ---------------------------------------------------------------------------
  // 师生服务平台（ehall 旧门户的 zxzxapp 微应用，移动端 api）
  // ---------------------------------------------------------------------------

  /// 移动端接口前缀。
  ///
  /// 一律走 `/api/*`（移动端命名空间）：它只要求网关认证（`MOD_AUTH_CAS`），
  /// 兑换票据时顺手种下的 `_WEU` 就够用。PC 端 `/consult/*` 需要长版 `_WEU`，
  /// 且列表响应会把他人手机号一并返回，App 不使用该命名空间。
  static const _ehallZxzxBase =
      'https://ehall.njust.edu.cn/publicappnew/sys/zxzxapp';

  /// PC 端命名空间：`/consult/*`。
  ///
  /// 与移动端 `/api/*` 的区别：PC 端返回的记录**带最终回复正文**
  /// （`HFFINAL` / `HFFINALSTR` / `HFRXMFINAL`）与 `ZT`、`ZXQID` 等完整字段，
  /// 移动端那套只给简表。代价是它要求长版 `_WEU`——这正是
  /// [seedZxzxSession] 调 `getRouteConfig.do` 的原因。
  static const _ehallZxzxPcApi = '$_ehallZxzxBase/consult';

  static const _ehallZxzxApi = '$_ehallZxzxBase/api';
  static const _ehallZxzxPageUrl =
      '$_ehallZxzxBase/mobile/onlineconsultation/index.html';

  Map<String, String> get _ehallZxzxHeaders => {
    'Accept': 'application/json, text/plain, */*',
    'User-Agent': _desktopUserAgent,
    'Referer': _ehallZxzxPageUrl,
    'X-Requested-With': 'XMLHttpRequest',
  };

  /// 这套业务接口从不主动重定向；一旦 302 就是网关把我们踢回 CAS 登录页。
  bool _isZxzxRedirect(http.Response response) =>
      const [301, 302, 303, 307, 308].contains(response.statusCode);

  /// `302 → error.njust.edu.cn/errorpage/*`（PC_API_SPEC §2/§6）：upstream
  /// 已停的元数据类端点，视为接口不存在——**不是**会话失效，绝不能清会话。
  bool _isZxzxErrorPageRedirect(http.Response response) =>
      response.headers['location']?.contains('error.njust.edu.cn') ?? false;

  /// 清会话并抛会话失效，交给 [_withSessionRecovery] 静默重登后重放。
  void _throwZxzxSessionExpired(String detail) {
    // 原来这里直接 clearSession()，会连教务会话一起清掉：师生服务平台失效
    // 不该强迫用户重新登录教务。真正要丢的只是 ehall 旧门户那套凭据。
    _resetEhallSession();
    throw SessionExpiredException('师生服务平台会话已失效，请重新登录（$detail）');
  }

  /// 重签 `_WEU`：`getRouteConfig.do` 是它的签发点（官方拼写就是 noraml），
  /// 纯网关会话 GET 一次即种，无需浏览器。`_WEU` 失效（网关 403 错误图）时
  /// 重签一次即可自愈；PC 命名空间的写接口调用前也会先做这一步。
  /// 正在进行的凭据续签；并发调用共享同一次。
  Future<void>? _zxzxWeuFuture;

  /// 续签长版 `_WEU`（PC 端 `/consult/*` 的门票）。
  ///
  /// 签发点就是 `getRouteConfig.do`：一次 GET 即种出 120 字符长版。
  /// 同样要防并发——多个请求同时续签会互相覆盖，且这条请求实测较慢，
  /// 并发时容易被上游掐断（`Connection closed before full header`）。
  Future<void> _seedZxzxWeu(NjustSession session) {
    return _zxzxWeuFuture ??= _doSeedZxzxWeu(session).whenComplete(() {
      _zxzxWeuFuture = null;
    });
  }

  Future<void> _doSeedZxzxWeu(NjustSession session) async {
    final response = await session.get(
      Uri.parse('$_ehallZxzxBase/configSet/noraml/getRouteConfig.do'),
      headers: _ehallZxzxHeaders,
      followRedirects: false,
      label: '师生服务平台凭据续签',
    );
    if (_isZxzxRedirect(response) || response.statusCode == 403) {
      _throwZxzxSessionExpired('凭据续签被拒（HTTP ${response.statusCode}）');
    }
  }

  /// zxzx 业务请求统一包装。
  ///
  /// 失效信号按 PC_API_SPEC §2/§6 分三类：`403 + 网关错误图`（`_WEU` 失效，
  /// 重签后重试一次）；`302 踢回 CAS`（`MOD_AUTH_CAS` 失效，清会话交静默
  /// 重登重放）；`302 → error.njust.edu.cn`（端点已停，视为接口不存在，
  /// 不动会话）。
  Future<http.Response> _zxzxSend(
    NjustSession session, {
    required Uri uri,
    Map<String, String> fields = const {},
    required String label,
    bool isPost = true,
    bool redactResponse = false,
  }) async {
    Future<http.Response> once() => isPost
        ? session.postForm(
            uri,
            headers: _ehallZxzxHeaders,
            fields: fields,
            followRedirects: false,
            label: label,
            redactResponse: redactResponse,
          )
        : session.get(
            uri,
            headers: _ehallZxzxHeaders,
            followRedirects: false,
            label: label,
            redactResponse: redactResponse,
          );

    var response = await once();
    if (_isZxzxErrorPageRedirect(response)) {
      throw Exception('$label：学校端点已停用（error.njust.edu.cn）');
    }
    if (_isZxzxRedirect(response)) {
      _throwZxzxSessionExpired('$label 被踢回统一身份认证');
    }
    if (response.statusCode == 403) {
      await _seedZxzxWeu(session);
      response = await once();
      if (_isZxzxErrorPageRedirect(response)) {
        throw Exception('$label：学校端点已停用（error.njust.edu.cn）');
      }
      if (_isZxzxRedirect(response)) {
        _throwZxzxSessionExpired('$label 被踢回统一身份认证');
      }
      if (response.statusCode == 403) {
        _throwZxzxSessionExpired('$label 重签凭据后仍被网关拒绝');
      }
    }
    return response;
  }

  /// 解码 zxzx 接口的 JSON 响应；状态码或格式异常时给出中文错误。
  ///
  /// 学校接口有第四类「正常」响应：HTTP 200 + 业务层错误包裹
  /// `{"logId":"...","code":"#E2140600091","msg":"系统异常,请联系管理员"}`。
  /// 实测（2026-11-04 诊断日志）PC 端 `queryMyConsultingList.do` 会稳定返回
  /// 它——不识别的话列表就被当成空数据处理，界面无任何错误提示。
  Object? _decodeZxzxJson(http.Response response, String label) {
    final body = _decodeResponseBody(response.bodyBytes);
    if (response.statusCode != 200) {
      throw Exception('$label失败（${_responseSummary(response, body)}）');
    }
    final Object? payload;
    try {
      payload = jsonDecode(body);
    } catch (_) {
      throw Exception('$label数据格式异常（${_responseSummary(response, body)}）');
    }
    if (payload is Map &&
        payload['list'] == null &&
        payload['datas'] == null &&
        payload['items'] == null &&
        payload['rows'] == null &&
        payload['msg'] is String &&
        (payload['msg'] as String).isNotEmpty) {
      final code = payload['code']?.toString() ?? '';
      throw Exception('$label：${payload['msg']}（学校接口 $code）');
    }
    return payload;
  }

  /// 咨询区列表（各部门专区）。
  Future<List<ZxzxZone>> fetchConsultZones() {
    if (isDemoSession) return Future.value(DemoData.consultZones);
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final response = await _zxzxSend(
        session,
        uri: Uri.parse('$_ehallZxzxPcApi/queryConsultZoneByUser.do'),
        label: '咨询区列表',
      );
      return ZxzxZone.listFromResponse(_decodeZxzxJson(response, '咨询区列表'));
    }, label: '咨询区列表');
  }

  /// 咨询类型字典（咨询 / 建议 / 投诉……）。
  ///
  /// PC 端**没有**独立的类型字典端点（PC 页面走 emap 模型
  /// `T_IT_ZXZX_ZXLX_QUERY`），所以从列表数据里收集：PC 端每条记录都带
  /// `ZXLXID` / `ZXLX`（类型 ID 与名称），一页 50 条足够覆盖全部类型。
  Future<List<ZxzxConsultType>> fetchConsultTypes() async {
    if (isDemoSession) return DemoData.consultTypes;
    final result = await fetchConsultingList(pageSize: 50);
    final seen = <String, ZxzxConsultType>{};
    for (final item in result.items) {
      if (item.typeId.isEmpty) continue;
      seen.putIfAbsent(
        item.typeId,
        () => ZxzxConsultType(wid: item.typeId, name: item.typeName),
      );
    }
    return seen.values.toList();
  }

  /// 咨询列表（全校公开）。[zone] 为 `'ALL'` 或咨询区 WID。
  ///
  /// ⚠️ 响应会夹带提问人联系方式（`LXFS`/`TWRPHONE`，学校接口固有设计，
  /// 见 PC_API_SPEC §2 合规红线）：模型解析只读白名单字段，联系方式不进入
  /// 数据对象；诊断日志对该响应整体脱敏，不落盘。
  Future<({List<ZxzxConsultItem> items, int total})> fetchConsultingList({
    String zone = 'ALL',
    String search = '',
    int pageNumber = 1,
    int pageSize = 10,
  }) {
    if (isDemoSession) {
      final items = DemoData.consultItems(_demoSession!)
          .where(
            (item) =>
                (zone == 'ALL' || item.zoneId == zone) &&
                (search.trim().isEmpty ||
                    item.displayTitle.contains(search.trim()) ||
                    item.content.contains(search.trim())),
          )
          .toList(growable: false);
      return Future.value((items: items, total: items.length));
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final response = await _zxzxSend(
        session,
        uri: Uri.parse('$_ehallZxzxPcApi/queryConsultingList.do'),
        fields: {
          'consultZone': zone,
          // 类型/状态**不要传**：PC 端按 ID 精确匹配，传 '0' 会筛成 0 条
          // （实测响应 {"total":"0","list":[]}）。
          // `search` 即使为空也**必须带上**：少了这个键服务端返回空列表。
          'search': search,
          'isFinalReply': 'ALL',
          'pageNumber': '$pageNumber',
          'pageSize': '$pageSize',
        },
        label: '咨询列表',
        redactResponse: true,
      );
      final payload = _decodeZxzxJson(response, '咨询列表');
      final items = ZxzxConsultItem.listFromResponse(payload);
      final total = zxzxExtractTotal(payload, items.length);
      _recordParsed(
        '咨询列表',
        '第 $pageNumber 页：${items.length} 条，共 $total 条'
            '（区=$zone，关键词=${search.isEmpty ? '无' : search}）',
        data: {
          'pageNumber': pageNumber,
          'zone': zone,
          'search': search,
          'total': total,
          'items': items.map((item) => item.toJson()).toList(),
        },
      );
      return (items: items, total: total);
    }, label: '咨询列表');
  }

  /// 我的咨询（仅本人发布的）。
  ///
  /// 参数以学校页面实际请求为准（2026-11-04 浏览器抓包）：
  /// `consultState=0&search=&pageNumber=1&pageSize=10`。`consultState=0`
  /// 表示全部状态——**缺这个参数服务端直接抛系统异常**（此前两个参数组合
  /// 各试一次均返回 `#E2140600091`，当时误判为学校侧故障）；`search` 为空
  /// 也要带上。响应行带 `HFFINALSTR`（最终回复）、`subList`（追问记录），
  /// 另有本人 LXFS：只读白名单字段。
  Future<({List<ZxzxConsultItem> items, int total})> fetchMyConsultingList({
    String search = '',
    int pageNumber = 1,
    int pageSize = 10,
  }) {
    if (isDemoSession) {
      final items = DemoData.consultItems(_demoSession!)
          .where(
            (item) =>
                item.askerId == DemoSession.studentId &&
                (search.trim().isEmpty ||
                    item.displayTitle.contains(search.trim()) ||
                    item.content.contains(search.trim())),
          )
          .toList(growable: false);
      return Future.value((items: items, total: items.length));
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final response = await _zxzxSend(
        session,
        uri: Uri.parse('$_ehallZxzxPcApi/queryMyConsultingList.do'),
        fields: {
          'consultState': '0',
          'search': search,
          'pageNumber': '$pageNumber',
          'pageSize': '$pageSize',
        },
        label: '我的咨询',
      );
      final payload = _decodeZxzxJson(response, '我的咨询');
      final items = ZxzxConsultItem.listFromResponse(payload);
      final total = zxzxExtractTotal(payload, items.length);
      _recordParsed(
        '我的咨询',
        '第 $pageNumber 页：${items.length} 条，共 $total 条',
        data: {
          'pageNumber': pageNumber,
          'search': search,
          'total': total,
          'items': items.map((item) => item.toJson()).toList(),
        },
      );
      return (items: items, total: total);
    }, label: '我的咨询');
  }

  /// 定向取一条咨询的回复正文（规范 §3.2 的 `search` 参数 + WID 匹配）。
  ///
  /// 用途：我的咨询走移动端备用通道时，行内没有回复字段（HF 恒 null），
  /// 详情页需要单独补正文。PC 列表接口没有按 WID 查单条的能力，只能用
  /// 「咨询区 + 标题精确词」把结果集收敛到个位数行再按 WID 匹配。响应含
  /// 他人联系方式（合规红线）：只解析匹配行的回复字段，其余行立即丢弃，
  /// 诊断日志整体脱敏。
  Future<ZxzxReply?> fetchConsultReplyText({
    required String wid,
    required String title,
    required String zoneId,
  }) {
    if (isDemoSession) {
      final detail = DemoData.consultDetail(_demoSession!, wid);
      final replies = detail?.replies ?? const <ZxzxReply>[];
      return Future.value(replies.isEmpty ? null : replies.first);
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final response = await _zxzxSend(
        session,
        uri: Uri.parse('$_ehallZxzxPcApi/queryConsultingList.do'),
        fields: {
          'consultZone': zoneId.isEmpty ? 'ALL' : zoneId,
          'search': title,
          'isFinalReply': 'ALL',
          'pageNumber': '1',
          'pageSize': '20',
        },
        label: '咨询回复正文',
        redactResponse: true,
      );
      final payload = _decodeZxzxJson(response, '咨询回复正文');
      for (final row in zxzxExtractRows(payload)) {
        if (zxzxField(row, const ['WID', 'wid']) != wid) continue;
        final reply = ZxzxReply.fromJson(row);
        _recordParsed(
          '咨询回复正文',
          'WID=$wid ${reply.content.isEmpty ? '无回复正文' : '已取到回复'}',
          data: reply.toJson(),
        );
        if (reply.content.isNotEmpty) return reply;
        return null;
      }
      _recordParsed('咨询回复正文', 'WID=$wid 未在响应中找到该记录');
      return null;
    }, label: '咨询回复正文');
  }

  /// 咨询详情（提问 + 回复记录）；识别不出记录时返回 null。
  ///
  /// 这是唯一保留在移动端命名空间的接口：**PC 端接口表（`consult/*`）里
  /// 没有详情端点**，PC 页面是用列表返回的字段（`WT`/`HFFINAL`/`HFRXM`…）
  /// 拼出详情的。而列表分页两万多条，按 WID 反查并不可靠，所以详情仍走
  /// `/api/queryConsultByWid.do`。
  Future<ZxzxConsultDetail?> fetchConsultDetail(String wid) {
    if (isDemoSession) {
      return Future.value(DemoData.consultDetail(_demoSession!, wid));
    }
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final response = await _zxzxSend(
        session,
        uri: Uri.parse('$_ehallZxzxApi/queryConsultByWid.do'),
        fields: {'wid': wid},
        label: '咨询详情',
      );
      final detail = ZxzxConsultDetail.fromPayload(
        _decodeZxzxJson(response, '咨询详情'),
      );
      _recordParsed(
        '咨询详情',
        'WID=$wid ${detail == null ? '未解析到记录' : '回复 ${detail.replies.length} 条'}',
        data: detail?.toJson(),
      );
      return detail;
    }, label: '咨询详情');
  }

  /// 发布一条咨询（移动端 `saveConsult` 是 GET，参数全在 query string）。
  ///
  /// 服务端校验：标题 ≤20 字、内容 ≤200 字。[imageToken] 为配图的
  /// fileToken（客户端自生成，见 [uploadConsultImage]），无图时留空；
  /// [phone] 可选，填了学校会用于联系与消息提醒；[complaintRequest] 仅在
  /// 「投诉」类型下提交，对应学校的处理诉求字段 `HOW_TODO`。
  Future<void> createConsult({
    required String title,
    required String content,
    required String zoneId,
    required String typeId,
    String phone = '',
    String complaintRequest = '',
    String imageToken = '',
  }) async {
    if (isDemoSession) return Future.value();
    // 提问人学号 / 姓名：PC 端表单里是两个**由页面自动填充**的输入框，服务端
    // 不会按会话回填。不传的话记录里 `TWRXM` 为 null，列表会显示成
    // 「学号（学号）」，网页端因为页面帮用户填了所以看不到这个问题。
    // 取不到用户信息时照常发布，只是署名退化成学号。
    var askerId = '';
    var askerName = '';
    try {
      final user = await fetchEhallUser();
      askerId = user.id;
      askerName = user.name;
    } catch (_) {
      // 用户信息是署名用的附加信息，失败不该拦住发布本身。
    }
    await _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      // PC 端的发布接口是 emapForm 表单，字段名与移动端完全不同：
      // ZXBT 标题 / WT 正文 / ZXLXID 类型 / ZXQID 咨询区 / LXFS 联系方式 /
      // TWR 提问人学号 / TWRXM 提问人姓名。
      final uri = Uri.parse('$_ehallZxzxPcApi/saveConsultInfo.do');
      final response = await _zxzxSend(
        session,
        uri: uri,
        fields: {
          'ZXBT': title,
          'WT': content,
          'ZXLXID': typeId,
          'ZXQID': zoneId,
          'LY': '0',
          'GK': 'YES',
          'XXTX': '1',
          if (askerId.isNotEmpty) 'TWR': askerId,
          if (askerName.isNotEmpty) 'TWRXM': askerName,
          if (phone.isNotEmpty) 'LXFS': phone,
          if (complaintRequest.isNotEmpty) 'HOW_TODO': complaintRequest,
          if (imageToken.isNotEmpty) 'TP': imageToken,
        },
        label: '发布咨询',
      );
      final payload = _decodeZxzxJson(response, '发布咨询');
      // emap 接口成功时返回 {code:"0", datas:{...}}；老接口用 success/status。
      final ok =
          payload is Map &&
          (payload['code']?.toString() == '0' ||
              payload['success'] == true ||
              payload['status']?.toString() == 'success');
      if (!ok) {
        final msg = payload is Map
            ? (payload['msg'] ?? payload['errmsg'] ?? '').toString()
            : '';
        throw Exception(msg.isEmpty ? '发布失败，请稍后重试' : '发布失败：$msg');
      }
    }, label: '发布咨询');
  }

  /// 删除自己的咨询（发布后的回滚通路）。
  ///
  /// 属于 PC 命名空间（`modules/myConsultingList/*`），要求长版 `_WEU`，
  /// 调用前先重签一次；响应是 emap 风格的 `{"code":"0"}`。
  Future<void> removeConsult(String wid) {
    if (isDemoSession) return Future.value();
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      await _seedZxzxWeu(session);
      final response = await _zxzxSend(
        session,
        uri: Uri.parse(
          '$_ehallZxzxBase/modules/myConsultingList/T_IT_ZXZX_WT_DELETE.do',
        ),
        fields: {'WID': wid},
        label: '删除咨询',
      );
      final payload = _decodeZxzxJson(response, '删除咨询');
      if (payload is! Map) throw Exception('删除失败，请稍后重试');
      final code = payload['code']?.toString();
      final ok =
          code == '0' ||
          payload['status'] == 'success' ||
          payload['success'] == true;
      if (!ok) {
        final msg = payload['msg']?.toString() ?? '';
        throw Exception(msg.isEmpty ? '删除失败，请稍后重试' : '删除失败：$msg');
      }
    }, label: '删除咨询');
  }

  /// 追问（对自己的咨询补充说明，服务端限 1200 字）。
  ///
  /// 同属 PC 命名空间，调用前先重签 `_WEU`。
  Future<void> appendConsultQuestion({
    required String wid,
    required String content,
  }) {
    if (isDemoSession) return Future.value();
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      await _seedZxzxWeu(session);
      final response = await _zxzxSend(
        session,
        uri: Uri.parse(
          '$_ehallZxzxBase/modules/myConsultingList/T_IT_ZXZX_BCWT_ADD.do',
        ),
        fields: {'WTID': wid, 'WT': content},
        label: '追问',
      );
      final payload = _decodeZxzxJson(response, '追问');
      if (payload is! Map) throw Exception('追问失败，请稍后重试');
      final code = payload['code']?.toString();
      final ok =
          code == '0' ||
          payload['status'] == 'success' ||
          payload['success'] == true;
      if (!ok) {
        final msg = payload['msg']?.toString() ?? '';
        throw Exception(msg.isEmpty ? '追问失败，请稍后重试' : '追问失败：$msg');
      }
    }, label: '追问');
  }

  /// 上传一张咨询配图并转正。
  ///
  /// 多张图共用同一个客户端自生成的 [fileToken]（发布时 `consultPic` 直接带
  /// 它，不是服务端签发）。与失物招领共用 emapcomponent 附件组件，两步缺一
  /// 不可：只上传停在临时区，绑定之后才生成可展示的图片。
  Future<void> uploadConsultImage({
    required Uint8List bytes,
    required String filename,
    required String fileToken,
  }) {
    if (isDemoSession) return Future.value();
    return _withSessionRecovery(() async {
      final session = _requireSession();
      await _ensureEhallSession(session);
      final boundary =
          '----PearSchedule${DateTime.now().microsecondsSinceEpoch}';
      final mime = filename.toLowerCase().endsWith('.png')
          ? 'image/png'
          : 'image/jpeg';

      final upload = BytesBuilder(copy: false);
      void field(BytesBuilder sink, String name, String value) {
        sink.add(
          utf8.encode(
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="$name"\r\n\r\n'
            '$value\r\n',
          ),
        );
      }

      field(upload, 'scope', fileToken);
      field(upload, 'fileToken', fileToken);
      field(upload, 'storeId', 'image');
      upload.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; '
          'filename="$filename"\r\n'
          'Content-Type: $mime\r\n\r\n',
        ),
      );
      upload.add(bytes);
      upload.add(utf8.encode('\r\n--$boundary--\r\n'));
      final uploadResponse = await session.sendBytes(
        'POST',
        Uri.parse('$_ehallFileBase/uploadTempFile.do'),
        headers: {
          ..._ehallZxzxHeaders,
          'Content-Type': 'multipart/form-data; boundary=$boundary',
        },
        bodyBytes: upload.takeBytes(),
        followRedirects: false,
        label: '咨询配图上传',
      );
      final uploadBody = _decodeResponseBody(uploadResponse.bodyBytes);
      final uploadJson = jsonDecode(uploadBody);
      if (uploadJson is! Map || uploadJson['success'] != true) {
        throw Exception(
          '配图上传失败（${_responseSummary(uploadResponse, uploadBody)}）',
        );
      }

      final bind = BytesBuilder(copy: false);
      field(bind, 'scope', fileToken);
      field(bind, 'fileToken', fileToken);
      field(bind, 'attachmentParam', '{"storeId":"image"}');
      bind.add(utf8.encode('--$boundary--\r\n'));
      final bindResponse = await session.sendBytes(
        'POST',
        Uri.parse('$_ehallFileBase/saveAttachment.do'),
        headers: {
          ..._ehallZxzxHeaders,
          'Content-Type': 'multipart/form-data; boundary=$boundary',
        },
        bodyBytes: bind.takeBytes(),
        followRedirects: false,
        label: '咨询配图绑定',
      );
      final bindBody = _decodeResponseBody(bindResponse.bodyBytes);
      final bindJson = jsonDecode(bindBody);
      if (bindJson is! Map || bindJson['success'] != true) {
        throw Exception('配图绑定失败（${_responseSummary(bindResponse, bindBody)}）');
      }
    }, label: '咨询配图上传');
  }

  /// 咨询配图与失物招领共用同一个 emapcomponent 附件组件，查询与下载直接复用。
  Future<List<LostFoundAttachment>> fetchConsultAttachments(String token) =>
      fetchLostFoundAttachments(token);

  Future<Uint8List?> fetchConsultImage(String path) =>
      fetchLostFoundImage(path);

  Future<Uint8List?> fetchConsultThumbnail(String token) =>
      fetchLostFoundThumbnail(token);

  /// ehall2「新个人数据」卡片：一卡通 / 网络计费（校园网）/ 图书馆 / 邮箱。
  static const _ehall2Base = 'https://ehall2.njust.edu.cn';
  static const _ehall2DefaultPageUrl =
      'https://ehall2.njust.edu.cn/default/index.html#/';
  static const _ehall2PersonalDataCardCode = 'CUS_CARD_NEW_PERSONALDATA';

  /// 查询 ehall2 首页「新个人数据」卡片的各条目（余额、图书、邮箱等）。
  ///
  /// 严格只读：只有一次页面配置 GET 和每条目一次明细查询，无任何写操作。
  /// 会话在登录跳转链中已覆盖 ehall2 域，无需额外登录；会话失效时沿用
  /// 静默重登机制。查不到的条目直接跳过，由上层决定整块是否展示。
  Future<List<Ehall2PersonalDataItem>> fetchEhall2PersonalData() {
    if (isDemoSession) return Future.value(DemoData.personalData);
    return _withSessionRecovery(_fetchEhall2PersonalData, label: 'ehall2 个人数据');
  }

  Future<List<Ehall2PersonalDataItem>> _fetchEhall2PersonalData() async {
    final session = _requireSession();
    // 第一步：首页布局配置里找「新个人数据」卡片的实例 ID（cardWid）。
    final pageViewUri = Uri.parse(
      '$_ehall2Base/getPageView?pageCode='
      '&originalUrl=${Uri.encodeQueryComponent(_ehall2DefaultPageUrl)}'
      '&lang=zh_CN',
    );
    final pageViewResponse = await session.get(
      pageViewUri,
      headers: _buildHeaders(referer: _ehall2DefaultPageUrl),
      label: 'ehall2 页面配置',
    );
    final pageViewBody = _decodeResponseBody(pageViewResponse.bodyBytes);
    _ensureLoggedIn(pageViewBody, response: pageViewResponse);
    final cardWid = Ehall2PersonalDataItem.extractCardWid(pageViewBody);
    if (cardWid == null || cardWid.isEmpty) {
      // 页面配置改版属于「暂不可用」而非「会话失效」：不触发重登，由上层隐藏。
      throw Exception('ehall2 个人数据卡片暂不可用');
    }
    // 第二步：列表一次拿到全部条目。邮箱条目（needRetrieve=0）的未读数由
    // 服务端在这里直接回填（未绑定时 mainInfo 为空）；其余条目只有模板。
    final listItems = await _fetchEhall2PersonalDataList(session, cardWid);
    // 第三步：needRetrieve=1 的条目再逐个取明细（可并行；失败回退列表数据）。
    final items = await Future.wait(
      Ehall2PersonalDataItem.widgetIds.map((wid) async {
        final fromList = listItems[wid];
        if (fromList == null) return null;
        if (fromList.needRetrieve != '1') return fromList;
        return await _fetchEhall2PersonalDataItem(session, cardWid, fromList) ??
            fromList;
      }),
    );
    return items.whereType<Ehall2PersonalDataItem>().toList();
  }

  /// 拉取条目列表，返回 wid → 条目 的映射；失败返回空映射。
  Future<Map<String, Ehall2PersonalDataItem>> _fetchEhall2PersonalDataList(
    NjustSession session,
    String cardWid,
  ) async {
    try {
      final uri = Uri.parse(
        '$_ehall2Base/execCardMethod/$cardWid/$_ehall2PersonalDataCardCode',
      );
      final requestBody = jsonEncode({
        'cardId': _ehall2PersonalDataCardCode,
        'method': 'getPersonalDataList',
        'param': {'lang': 'zh_CN', 'platformType': 0},
      });
      final response = await postJson(
        session,
        uri,
        headers: {
          'Accept': 'application/json, text/plain, */*',
          'Content-Type': 'application/json',
          'User-Agent': _desktopUserAgent,
          'Referer': _ehall2DefaultPageUrl,
        },
        body: requestBody,
        followRedirects: false,
        label: 'ehall2 个人数据列表',
      );
      final text = _decodeResponseBody(response.bodyBytes);
      final payload = jsonDecode(text);
      if (payload is! Map || payload['errcode']?.toString() != '0') return {};
      final data = payload['data'];
      if (data is! List) return {};
      return {
        for (final entry in data)
          if (entry is Map &&
              Ehall2PersonalDataItem.fromDetailJson(entry).wid.isNotEmpty)
            Ehall2PersonalDataItem.fromDetailJson(entry).wid:
                Ehall2PersonalDataItem.fromDetailJson(entry),
      };
    } catch (_) {
      return {};
    }
  }

  Future<Ehall2PersonalDataItem?> _fetchEhall2PersonalDataItem(
    NjustSession session,
    String cardWid,
    Ehall2PersonalDataItem listItem,
  ) async {
    try {
      final uri = Uri.parse(
        '$_ehall2Base/execCardMethod/$cardWid/$_ehall2PersonalDataCardCode',
      );
      // param 必须带 extraInfo（来自列表条目；邮箱为绑定地址，其余为空），
      // 漏传服务端会返回「参数异常」。
      final requestBody = jsonEncode({
        'cardId': _ehall2PersonalDataCardCode,
        'method': 'getPersonalDataDetail',
        'param': {'wid': listItem.wid, 'extraInfo': listItem.extraInfo},
      });
      final response = await postJson(
        session,
        uri,
        headers: {
          'Accept': 'application/json, text/plain, */*',
          'Content-Type': 'application/json',
          'User-Agent': _desktopUserAgent,
          'Referer': _ehall2DefaultPageUrl,
        },
        body: requestBody,
        followRedirects: false,
        label: 'ehall2 个人数据明细(wid=${listItem.wid})',
      );
      final text = _decodeResponseBody(response.bodyBytes);
      final payload = jsonDecode(text);
      if (payload is! Map || payload['errcode']?.toString() != '0') return null;
      final data = payload['data'];
      if (data is! Map) return null;
      return Ehall2PersonalDataItem.fromDetailJson(data);
    } catch (_) {
      // 单个条目失败（如邮箱未绑定）不影响其余条目。
      return null;
    }
  }

  Future<bool> _loginIds({
    required String username,
    required String password,
    required String captcha,
    required _PortalType accountType,
    bool retryAfterSessionReset = true,
  }) async {
    final hasPreparedContext = _pendingIdsAuth?.username == username;
    late final _IdsAuthContext authContext;
    try {
      authContext = await _prepareIdsAuth(
        username,
        forceRefresh: false,
        accountType: accountType,
      );
    } on _IdsAlreadyAuthenticated catch (existing) {
      if (existing.username == username) {
        // CAS 里登录的就是这个账号：不用再提交密码，直接换票进业务门户。
        return _loginWithExistingIdsSession(
          username: username,
          accountType: accountType,
        );
      }
      // CAS 里登录的是**别人**：代理侧还留着上一个人的登录态。先把整个上游
      // CookieJar 丢掉，再用干净的会话重走一遍表单登录——不重试的话，用户只会
      // 看到一句「有其它账号登录着」，还得自己再点一次登录。
      NjustSession.requestProxySessionReset();
      _recordEvent(
        module: LogModule.http,
        eventType: 'session_reuse_anomaly',
        step: '统一身份认证已登录其它账号，已复位代理侧会话',
        detail: retryAfterSessionReset ? '改用账号密码重新登录' : '重试后仍拿到已登录页面',
      );
      if (!retryAfterSessionReset) {
        throw Exception('浏览器中还留着其它账号的登录态，已重置，请重新登录');
      }
      return _loginIds(
        username: username,
        password: password,
        captcha: captcha,
        accountType: accountType,
        retryAfterSessionReset: false,
      );
    }
    if (authContext.captchaImageBytes != null &&
        (!hasPreparedContext || captcha.isEmpty)) {
      throw Exception('统一身份认证需要验证码');
    }
    // 走到这里说明「本地会话复用」和「CAS 已登录本账号」都没接上，只剩提交表单
    // 这一条路。密码为空（扫码登录的静默续期）时提交只会换回一次失败登录，
    // 对账号没有任何好处，还可能在账号保护策略里攒失败次数——直接结束，
    // 让上层把界面切到「登录状态已失效，请重新登录」。
    if (password.isEmpty) {
      _clearPendingIdsAuth();
      throw Exception('登录状态已失效，请重新登录');
    }
    late http.Response response;
    try {
      response = await authContext.session.postForm(
        Uri.parse(_idsLoginUrl),
        headers: {
          ..._buildIdsHeaders(referer: _idsLoginUrl),
          'Origin': 'https://ids.njust.edu.cn',
        },
        fields: {
          'username': username,
          'password': _encryptIdsPassword(password, authContext.passwordSalt),
          'execution': authContext.execution,
          '_eventId': 'submit',
          'captcha': captcha,
          'lt': '',
          'cllt': 'userNameLogin',
          'dllt': 'generalLogin',
          // 勾上登录页的「30 天免登录」：CAS 会给这个客户端下发长有效期票据
          // （页面复选框 name=rememberMe，值 true；不勾时浏览器根本不提交该
          // 字段）。票据随 Cookie 一起落盘，教务 JSP 会话空闲过期后仍能凭它
          // 静默重认（见 [_recoverSavedIdsSession]），省掉重复输密码。
          'rememberMe': 'true',
        },
        followRedirects: false,
      );
    } catch (_) {
      _clearPendingIdsAuth();
      rethrow;
    }
    // Web 直连由浏览器自动跟随跳转，可能直接返回大厅最终页面。
    final responseBody = _decodeResponseBody(response.bodyBytes);
    final reachedPortal = _isReachedPortal(response, responseBody);

    // 账号开启「仅在单处登录」且已有其它活跃会话时，CAS 返回 200 的
    // 「单处登录提示」页。这里只记录待决定状态，不自动踢人；用户选择
    // 「继续登录」后才会提交 continue（见 [continueSingleSessionLogin]）。
    _throwIfSingleSession(responseBody, accountType, username);

    if (!_isRedirectStatusCode(response.statusCode) && !reachedPortal) {
      final message = _idsLoginErrorMessage(responseBody);
      // 本次 execution 已消费；仅由用户再次提交触发新一轮认证。
      _clearPendingIdsAuth();
      throw Exception(message);
    }
    return _completeIdsLogin(
      session: authContext.session,
      authContext: authContext,
      response: response,
      accountType: accountType,
      username: username,
    );
  }

  /// CAS 里已经登录着**当前账号**、但教务侧会话已过期时的收尾。
  ///
  /// 典型场景（Web）：代理侧的上次登录还没到期，教务的 JSESSIONID 先过期了，
  /// 于是「取登录页」被 CAS 直接 302 到业务门户，拿不到表单——过去这里会报
  /// 「统一身份认证登录页解析失败」，静默重登随之终止，课表 / 考试 / 成绩全部
  /// 变成未登录。既然 CAS 已经认了这个身份，就不必再要一次密码，直接用这份
  /// 登录态换票进本科教务 / 研究生门户。
  ///
  /// **调用前必须已确认 CAS 里的身份就是 [username]**：共用浏览器时，别人的
  /// 登录态同样会让登录页变成「已认证」。
  Future<bool> _loginWithExistingIdsSession({
    required String username,
    required _PortalType accountType,
  }) async {
    final session = _sessionFactory();
    late final http.Response entry;
    try {
      entry = await session.get(
        Uri.parse(_idsLoginUrl),
        headers: _buildIdsHeaders(),
        followRedirects: false,
      );
    } catch (_) {
      session.close();
      rethrow;
    }
    _ensureNotBlockedPage(_decodeResponseBody(entry.bodyBytes));
    if (entry.statusCode != 200 && !_isRedirectStatusCode(entry.statusCode)) {
      session.close();
      throw Exception('统一身份认证状态异常，请重新登录');
    }
    _recordSessionReuse('统一身份认证已登录当前账号，跳过密码直接换票');
    return _completeIdsLogin(
      session: session,
      response: entry,
      accountType: accountType,
      username: username,
    );
  }

  /// 登录凭证提交成功后，跟随 IDS 跳转、校验办事大厅 / 本科 SSO 并落会话。
  ///
  /// 密码登录、「单处登录 → 继续登录」与「CAS 已登录当前账号」共用这一段，
  /// 避免几条路径的跳转/校验逻辑分叉。
  ///
  /// [authContext] 只在密码登录路径上有值：它带着这张 `execution` 已被消费的
  /// 待定上下文，失败时要一并清掉；免密路径没有上下文可清。
  Future<bool> _completeIdsLogin({
    required NjustSession session,
    required http.Response response,
    required _PortalType accountType,
    required String username,
    _IdsAuthContext? authContext,
  }) async {
    try {
      final body = _decodeResponseBody(response.bodyBytes);
      // continue 之后可能又冒出一个新的「单处登录提示」（其它设备刚登录），
      // 仍然保持待决定状态，交给用户再次选择。
      _throwIfSingleSession(body, accountType, username);
      final portalResponse = await _followIdsRedirectChain(
        session,
        initialResponse: response,
        referer: _idsLoginUrl,
      );
      final portalBody = _decodeResponseBody(portalResponse.bodyBytes);
      _ensureNotBlockedPage(portalBody);
      // 统一身份认证已经放行，落回教务却拿到 502 提示页：这不是登录问题，
      // 报「登录未完成」会让用户以为密码错了，反复重试。
      if (SchoolErrorPage.matches(portalBody)) {
        throw Exception(SchoolErrorPage.message);
      }
      if (portalResponse.statusCode != 200 ||
          portalBody.contains('pwdEncryptSalt')) {
        throw Exception('统一身份认证未完成，请重新登录');
      }
      if (accountType == _PortalType.undergraduate) {
        final entry = await session.get(
          Uri.parse(_undergraduateSsoUrl),
          headers: _buildIdsHeaders(),
          followRedirects: false,
        );
        final main = await _followIdsRedirectChain(
          session,
          initialResponse: entry,
          referer: _undergraduateSsoUrl,
        );
        final body = _decodeResponseBody(main.bodyBytes);
        _ensureNotBlockedPage(body);
        if (SchoolErrorPage.matches(body)) {
          throw Exception(SchoolErrorPage.message);
        }
        if (main.statusCode != 200 ||
            !(body.contains('Top1_divLoginName') || body.contains('学生个人中心'))) {
          throw Exception('本科教务系统登录未完成，请重新登录');
        }
      }
      _session?.close();
      _session = session;
      _portalType = accountType;
      _graduateCourseQueryUrl = null;
      _graduateScoreQueryUrl = null;
      _pendingIdsAuth = null;
      _pendingSingleSession = null;
      if (accountType == _PortalType.graduate) {
        try {
          await _initializeGraduatePortal(username);
        } catch (_) {
          clearSession();
          rethrow;
        }
      }
      // 保存会话，下次冷启动可直接复用，省掉整段统一身份认证。
      await _persistSession(reason: '账号密码登录');
      _recordEvent(
        module: LogModule.http,
        eventType: 'login',
        step: '账号密码登录完成',
        detail: _describeTicketLifetime(),
      );
      return true;
    } on IdsSingleSessionRequiredException {
      // 保留 pending auth / pending single-session，供用户再次决定。
      rethrow;
    } catch (_) {
      if (authContext != null && identical(_pendingIdsAuth, authContext)) {
        // 这张 execution 已被消费，连同会话一起丢弃（会一并 close）。
        _clearPendingIdsAuth();
      } else if (!identical(_session, session)) {
        // 还没接管就失败了：这个会话不该继续挂着。
        session.close();
      }
      _pendingSingleSession = null;
      rethrow;
    }
  }

  /// 记录「单处登录提示」并抛出待决定异常；不是该页面时什么都不做。
  void _throwIfSingleSession(
    String body,
    _PortalType accountType,
    String username,
  ) {
    if (!isIdsSingleSessionPage(body)) return;
    _pendingSingleSession = _PendingSingleSession(
      form: parseIdsSingleSessionForm(body),
      accountType: accountType,
      username: username,
    );
    throw IdsSingleSessionRequiredException(_pendingSingleSession!.form);
  }

  /// 本机公网 IP（学校接口，无需登录）。
  ///
  /// 用于免密登录的安全提醒：告诉用户「这条授权链接是从哪个网络发起的」。
  Future<String?> fetchClientIp() async {
    if (isDemoSession) return '127.0.0.1';
    final client = DiagnosticHttpClient(sink: _diagnostics, label: '本机公网 IP');
    try {
      final response = await client.get(
        Uri.parse('https://ehall2.njust.edu.cn/common/clientIp'),
        headers: _headers,
      );
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final data = jsonDecode(body);
      if (data is Map && data['data'] is String) {
        final ip = (data['data'] as String).trim();
        if (ip.isNotEmpty) return ip;
      }
    } catch (error) {
      debugPrint('[ip] fetchClientIp failed: $error');
    } finally {
      client.close();
    }
    return null;
  }

  /// IP 归属地（pconline，GBK 编码）。
  ///
  /// 返回形如「河北省沧州市 联通」；失败返回 null。
  Future<String?> fetchIpLocation(String ip) async {
    if (isDemoSession) return '本地演示网络';
    final client = DiagnosticHttpClient(sink: _diagnostics, label: 'IP 归属地');
    try {
      final response = await client.get(
        Uri.parse(
          'https://whois.pconline.com.cn/jsFunction.jsp'
          '?callback=jsShow&ip=${Uri.encodeComponent(ip)}',
        ),
        headers: {
          'User-Agent': _desktopUserAgent,
          'Referer': 'https://whois.pconline.com.cn/',
        },
      );
      // 响应是 GBK，必须先转码再匹配，否则中文全是替换字符。
      final text = await GbkCodecService.decode(response.bodyBytes);
      final match = RegExp(r"jsShow\('([^']*)'").firstMatch(text);
      final location = match?.group(1)?.trim();
      if (location != null && location.isNotEmpty) return location;
      debugPrint('[ip] location empty, raw=${text.trim()}');
    } catch (error) {
      debugPrint('[ip] fetchIpLocation failed: $error');
    } finally {
      client.close();
    }
    return null;
  }

  /// 二维码图片（PNG）：`getCode?uuid=` 匿名可取，只需带上 Referer。
  Future<Uint8List?> fetchQrCodeImage(String uuid) async {
    if (isDemoSession) return null;
    final client = DiagnosticHttpClient(sink: _diagnostics, label: '登录二维码');
    try {
      final response = await client.get(
        Uri.parse(
          '$_authserverBase/qrCode/getCode'
          '?uuid=${Uri.encodeComponent(uuid)}',
        ),
        headers: {'User-Agent': _desktopUserAgent, 'Referer': _idsLoginUrl},
      );
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        return response.bodyBytes;
      }
    } catch (error) {
      debugPrint('[qr] fetchQrCodeImage failed: $error');
    } finally {
      client.close();
    }
    return null;
  }

  /// 为指定的 `service` 单独签发一张 CAS service ticket。
  ///
  /// 每张票据只对签发它的 `service` 有效且只能用一次，因此不同下游服务必须各
  /// 自签发，不能复用同一张。实现只有一步：「GET 登录页 → 从 302 的
  /// `Location` 里取 `ticket`」，不碰任何业务页面。
  ///
  /// 返回 null 表示当前会话没有可用的 CAS 登录态，或学校未对该 service 放行；
  /// 两种情况对调用方是同一件事：拿不到票据就不建号，不影响用户继续用课表。
  Future<String?> issueServiceTicket(String service) async {
    if (isDemoSession) return null;
    final session = _session;
    if (session == null) return null;
    final ticket = await _issueServiceTicketOf(session, service);
    await credentialSink?.recordServiceTicket(
      service: service,
      success: ticket != null,
      fingerprint: ticket == null ? null : credentialFingerprint(ticket),
      secret: ticket,
      message: ticket == null ? '签发 ST 失败（本地会话可能已失效）' : null,
    );
    return ticket;
  }

  /// 测试一次性 ST 的完整链路：签发一张 ehall 专用票据，再用 CAS
  /// `serviceValidate` 校验一次。票据原文只在本方法内使用，日志只记指纹与结果。
  ///
  /// 校验必然消费掉这张一次性票据；这是本测试的预期行为，不会影响业务会话。
  Future<ServiceTicketProbeResult> probeServiceTicket() async {
    if (isDemoSession) {
      return const ServiceTicketProbeResult(
        issued: false,
        valid: false,
        skipped: true,
        message: '演示模式',
      );
    }
    final session = _session;
    if (session == null) {
      return const ServiceTicketProbeResult(
        issued: false,
        valid: false,
        message: '未登录',
      );
    }

    final stopwatch = Stopwatch()..start();
    String? ticket;
    try {
      final issue = await _requestServiceTicketForProbe(session);
      ticket = issue.ticket;
      if (ticket == null) {
        stopwatch.stop();
        if (issue.receivedResponse) {
          // CAS 明确返回了响应（例如登录页）却不肯签票，才算 CASTGC 不可用；
          // 网络异常时只报测试失败，不能把仍可能有效的凭据标死。
          await credentialSink?.markCastgcInvalid(reason: issue.message);
        }
        final result = ServiceTicketProbeResult(
          issued: false,
          valid: false,
          message: issue.message,
          durationMs: stopwatch.elapsedMilliseconds,
        );
        await credentialSink?.recordServiceTicket(
          service: _casDiagnosticService,
          success: false,
          message: result.message,
        );
        return result;
      }

      final activeTicket = ticket;

      final response = await session.get(
        Uri.parse(
          '$_authserverBase/serviceValidate'
          '?service=${Uri.encodeComponent(_casDiagnosticService)}'
          '&ticket=${Uri.encodeComponent(activeTicket)}',
        ),
        headers: _buildIdsHeaders(),
        followRedirects: false,
        label: 'ST 自检校验',
      );
      final body = _decodeResponseBody(response.bodyBytes);
      final user = parseCasValidationUser(body);
      stopwatch.stop();
      if (response.statusCode == 200 && user != null) {
        final result = ServiceTicketProbeResult(
          issued: true,
          valid: true,
          userLabel: _maskCasUser(user),
          message: 'ST 校验通过',
          durationMs: stopwatch.elapsedMilliseconds,
        );
        await credentialSink?.recordServiceTicket(
          service: _casDiagnosticService,
          success: true,
          fingerprint: credentialFingerprint(activeTicket),
          secret: activeTicket,
          message: result.message,
        );
        return result;
      }

      final result = ServiceTicketProbeResult(
        issued: true,
        valid: false,
        message: response.statusCode == 200
            ? 'ST 校验失败'
            : 'ST 校验失败，HTTP ${response.statusCode}',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      await credentialSink?.recordServiceTicket(
        service: _casDiagnosticService,
        success: false,
        fingerprint: credentialFingerprint(activeTicket),
        secret: activeTicket,
        message: result.message,
      );
      return result;
    } catch (error) {
      stopwatch.stop();
      // 异常文本可能包含带 ticket 的 URL；这里只保留错误类型，绝不把原文写进日志。
      final result = ServiceTicketProbeResult(
        issued: ticket != null,
        valid: false,
        message: ticket == null ? 'ST 签发失败：网络异常' : 'ST 校验失败：网络异常',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      await credentialSink?.recordServiceTicket(
        service: _casDiagnosticService,
        success: false,
        fingerprint: ticket == null ? null : credentialFingerprint(ticket),
        secret: ticket,
        message: result.message,
      );
      return result;
    }
  }

  Future<_ServiceTicketIssue> _requestServiceTicketForProbe(
    NjustSession session,
  ) async {
    try {
      final response = await session.get(
        Uri.parse(
          '$_authserverBase/login'
          '?service=${Uri.encodeComponent(_casDiagnosticService)}',
        ),
        headers: _buildIdsHeaders(),
        followRedirects: false,
        label: '凭据测试/签发 ST',
      );
      final location =
          response.headers['location'] ?? response.headers['Location'];
      if (location != null && location.isNotEmpty) {
        final ticket = Uri.tryParse(location)?.queryParameters['ticket'];
        if (ticket != null && ticket.isNotEmpty) {
          return _ServiceTicketIssue(
            ticket: ticket,
            message: '',
            receivedResponse: true,
          );
        }
      }
      return _ServiceTicketIssue(
        ticket: null,
        message: response.statusCode == 200
            ? 'CASTGC 已失效或未放行该服务'
            : 'CAS 返回 HTTP ${response.statusCode}',
        receivedResponse: true,
      );
    } catch (_) {
      return const _ServiceTicketIssue(
        ticket: null,
        message: 'ST 签发失败：网络异常',
        receivedResponse: false,
      );
    }
  }

  static String _maskCasUser(String user) {
    final trimmed = user.trim();
    if (trimmed.length <= 4) return '***';
    return '${trimmed.substring(0, 2)}***${trimmed.substring(trimmed.length - 2)}';
  }

  /// [issueServiceTicket] 的实现，可指定会话（登录页里会话尚未被接管时用）。
  Future<String?> _issueServiceTicketOf(
    NjustSession session,
    String service,
  ) async {
    try {
      final response = await session.get(
        Uri.parse(
          '$_authserverBase/login?service=${Uri.encodeComponent(service)}',
        ),
        headers: _buildIdsHeaders(),
        followRedirects: false,
      );
      final location =
          response.headers['location'] ?? response.headers['Location'];
      if (location == null || location.isEmpty) return null;
      final ticket = Uri.tryParse(location)?.queryParameters['ticket'];
      if (ticket == null || ticket.isEmpty) return null;
      return ticket;
    } catch (_) {
      return null;
    }
  }

  /// 从 CAS 读回当前登录账号的学号（`cas:user`）。
  ///
  /// 登录时那张 service ticket 已经被目标服务消费掉了，再校验只会得到
  /// `INVALID_TICKET`（CAS 票据一次性），所以这里用一个独立 service 重新签发
  /// 一张，专门用来读用户标识：两个 GET，不碰任何业务页面。
  Future<String?> fetchCasUsername() async {
    if (isDemoSession) return DemoSession.studentId;
    final session = _session;
    if (session == null) return null;
    final username = await _fetchCasUsernameOf(session);
    // 只有「已接管的正式会话」的身份才写回账号状态：探测别人会话时覆盖它，会让
    // 界面显示上一个账号的学号。
    if (username != null) _activeUsername ??= username;
    return username;
  }

  /// 用**指定会话**读回 CAS 里的登录身份（`cas:user`）；没登录时返回 null。
  ///
  /// 与 [fetchCasUsername] 的唯一区别是「问哪个会话」：登录页里没有表单时，
  /// 手上那个会话还没被接管；归属校验也必须问待接管的那个，否则问出来的成了
  /// 另一个身份。
  Future<String?> _fetchCasUsernameOf(NjustSession session) async {
    const service = 'https://ehall2.njust.edu.cn/login';
    try {
      final ticket = await _issueServiceTicketOf(session, service);
      if (ticket == null) return null;

      final validateResponse = await session.get(
        Uri.parse(
          '$_authserverBase/serviceValidate'
          '?service=${Uri.encodeComponent(service)}'
          '&ticket=${Uri.encodeComponent(ticket)}',
        ),
        headers: _buildIdsHeaders(),
      );
      final body = _decodeResponseBody(validateResponse.bodyBytes);
      final match = RegExp(r'<cas:user>([^<]+)</cas:user>').firstMatch(body);
      final username = match?.group(1)?.trim();
      if (username == null || username.isEmpty) return null;
      _recordEvent(
        module: LogModule.http,
        eventType: 'login',
        step: 'CAS 取学号',
        detail: '已取到账号标识（${username.length} 位）',
      );
      return username;
    } catch (_) {
      // 取不到不算登录失败：由上层决定是否让用户补填。
      return null;
    }
  }

  /// 二维码登录：申请一张待授权的 uuid，并把这次会话保留下来。
  ///
  /// 先用一个全新的匿名会话打开登录页（拿 Cookie），再取 uuid——二维码
  /// 授权成功后，CAS 是把登录态写进**这个会话**的，所以必须全程复用同一个
  /// [NjustSession]。
  Future<String?> requestQrLoginToken() async {
    clearQrLogin();
    final session = _sessionFactory();
    try {
      await session.get(Uri.parse(_idsLoginUrl), headers: _buildIdsHeaders());
      final tokenResponse = await session.get(
        Uri.parse(
          '$_authserverBase/qrCode/getToken'
          '?ts=${DateTime.now().millisecondsSinceEpoch}',
        ),
        headers: _buildIdsHeaders(referer: _idsLoginUrl),
      );
      final uuid = _decodeResponseBody(tokenResponse.bodyBytes).trim();
      if (!uuid.startsWith('QR-')) {
        session.close();
        return null;
      }
      _qrLoginSession = session;
      _qrLoginUuid = uuid;
      _recordEvent(
        module: LogModule.http,
        eventType: 'login',
        step: '二维码登录：申请 uuid',
        detail: uuid,
      );
      return uuid;
    } catch (_) {
      session.close();
      return null;
    }
  }

  /// 二维码登录要展示给用户的链接（手机端打开后点「确认登录」）。
  static String qrLoginLink(String uuid) =>
      '$_authserverBase/qrCode/qrCodeLogin.do'
      '?uuid=${Uri.encodeComponent(uuid)}';

  /// 轮询二维码状态：0 未扫、1 已确认、2 已扫描待确认、3 已失效。
  Future<int?> pollQrLoginStatus() async {
    final session = _qrLoginSession;
    final uuid = _qrLoginUuid;
    if (session == null || uuid == null) return null;
    try {
      final response = await session.get(
        Uri.parse(
          '$_authserverBase/qrCode/getStatus.htl'
          '?uuid=${Uri.encodeComponent(uuid)}'
          '&ts=${DateTime.now().millisecondsSinceEpoch}',
        ),
        headers: _buildIdsHeaders(referer: _idsLoginUrl),
      );
      return int.tryParse(_decodeResponseBody(response.bodyBytes).trim());
    } catch (_) {
      return null;
    }
  }

  /// 用户在手机上确认后，提交 `qrLoginForm` 完成登录。
  Future<bool> completeQrLoginLogin() async {
    final session = _qrLoginSession;
    final uuid = _qrLoginUuid;
    if (session == null || uuid == null) return false;
    const service = 'https://ehall2.njust.edu.cn/login';
    try {
      final response = await session.postForm(
        Uri.parse(
          '$_authserverBase/login'
          '?display=qrLogin&service=${Uri.encodeComponent(service)}',
        ),
        headers: {
          ..._buildIdsHeaders(referer: _idsLoginUrl),
          'Origin': 'https://ids.njust.edu.cn',
        },
        fields: {
          'uuid': uuid,
          'cllt': 'qrLogin',
          'dllt': 'generalLogin',
          'execution': 'e1s1',
          '_eventId': 'submit',
          'rmShown': '1',
          // 扫码这条流程原本只带 `rmShown`（"显示记住我"的标记），换来的
          // 是普通 TGT：有效期只有服务端那点空闲/绝对上限，隔天打开就必须
          // 重新扫码。这里补上 rememberMe，与账密登录要同一张长效票据。
          //
          // 天数以服务端下发的 `Max-Age` 为准：实测账密登录拿到的是
          // `Max-Age=2592000`（30 天）。登录页那句 `rememberMeTip = '7 天'`
          // 是学校改策略后没更新的旧文案，别拿它当依据；CAS 认不认扫码的
          // rememberMe 由服务端决定，不认也只是退回会话级，不会更差。
          'rememberMe': 'true',
        },
        followRedirects: false,
        label: '二维码登录（提交）',
      );
      final ok = await _finalizeQrLogin(session, response);
      // 成功后这个会话已经是正式会话，只松开引用，绝不能 close。
      if (ok) _detachQrLogin();
      return ok;
    } catch (_) {
      clearQrLogin();
      rethrow;
    }
  }

  /// 二维码登录的收尾：跟随跳转、校验门户、落会话。
  ///
  /// 与密码登录的 `_completeIdsLogin` 做同样的事，但不依赖账号密码上下文
  /// （扫码时还没有学号），因此单独一份；学号在登录成功后再用
  /// [fetchCasUsername] 补。
  Future<bool> _finalizeQrLogin(
    NjustSession session,
    http.Response response,
  ) async {
    final body = _decodeResponseBody(response.bodyBytes);
    // 单处登录提示与门户无关，扫码场景里不弹决策卡片（此时还不知道账号类型，
    // 贸然继续会进错门户），直接要求用户先关掉该设置。
    if (isIdsSingleSessionPage(body)) {
      throw Exception('账号已开启单处登录，请先在统一身份认证中关闭后再扫码登录');
    }
    final portalResponse = await _followIdsRedirectChain(
      session,
      initialResponse: response,
      referer: _idsLoginUrl,
    );
    final portalBody = _decodeResponseBody(portalResponse.bodyBytes);
    _ensureNotBlockedPage(portalBody);
    if (portalResponse.statusCode != 200 ||
        portalBody.contains('pwdEncryptSalt')) {
      throw Exception('二维码登录未完成，请重试');
    }

    // CAS 会话此时已建立，但学号还不知道：先落到 _session，再用 CAS 协议取回，
    // 由学号决定进哪个门户——扫码本身与本科/研究生无关。
    _session?.close();
    _session = session;
    final username = await fetchCasUsername();
    if (username == null || username.isEmpty) {
      // 学号决定门户类型，也决定会话落盘的归属。取不到就别硬走下去：空串会把
      // 研究生误判成本科门户，且 _activeUsername 为空会让 _persistSession 直接
      // 返回，扫码用户从此没有落盘会话、静默续期永久失效。
      throw Exception('二维码登录未完成，请重试');
    }
    // fetchCasUsername 内部用 ??=，可能还留着上一个账号的学号；扫码是全新会话，
    // 必须强制写回本次取到的学号，落盘的 Cookie 才会归到当前账号。
    _activeUsername = username;
    final accountType = _portalTypeOf(username);

    if (accountType == _PortalType.undergraduate) {
      final entry = await session.get(
        Uri.parse(_undergraduateSsoUrl),
        headers: _buildIdsHeaders(),
        followRedirects: false,
      );
      final main = await _followIdsRedirectChain(
        session,
        initialResponse: entry,
        referer: _undergraduateSsoUrl,
      );
      final mainBody = _decodeResponseBody(main.bodyBytes);
      _ensureNotBlockedPage(mainBody);
      if (main.statusCode != 200 ||
          !(mainBody.contains('Top1_divLoginName') ||
              mainBody.contains('学生个人中心'))) {
        throw Exception('本科教务系统登录未完成，请重试');
      }
    } else {
      await _initializeGraduatePortal(username);
    }

    _portalType = accountType;
    _graduateCourseQueryUrl = null;
    _graduateScoreQueryUrl = null;
    _pendingIdsAuth = null;
    _pendingSingleSession = null;
    await _persistSession(reason: '二维码登录');
    _recordEvent(
      module: LogModule.http,
      eventType: 'login',
      step: '二维码登录完成',
      detail:
          '${accountType == _PortalType.graduate ? '研究生门户' : '本科教务'}；'
          '${_describeTicketLifetime()}',
    );
    return true;
  }

  /// 描述本次会话里最长的票据能活多久（只用于诊断，不含任何 Cookie 值）。
  ///
  /// 扫码登录是否能拿到「记住我」的长效票据，只能从落盘 Cookie 的过期时间看：
  /// 有 `expires` 说明 CAS 给了长效 TGT，没有就只是会话级（几小时后必须重扫）。
  String _describeTicketLifetime() {
    final cookies = _session?.exportSessionCookies() ?? const [];
    var longest = Duration.zero;
    for (final cookie in cookies) {
      final expires = (cookie['expires'] as num?)?.toInt();
      if (expires == null) continue;
      final left = DateTime.fromMillisecondsSinceEpoch(
        expires,
      ).difference(DateTime.now());
      if (left > longest) longest = left;
    }
    if (longest <= Duration.zero) {
      return '会话 Cookie ${cookies.length} 个，均无有效期（会话级，关掉就要重登）';
    }
    return '最长票据还剩 ${longest.inHours ~/ 24} 天（会话 Cookie ${cookies.length} 个）';
  }

  /// 丢弃二维码登录的临时会话（取消、超时、失败后都要调）。
  void clearQrLogin() {
    _qrLoginSession?.close();
    _detachQrLogin();
  }

  /// 只松开引用、不关闭会话：登录成功后它已经是正式会话了。
  void _detachQrLogin() {
    _qrLoginSession = null;
    _qrLoginUuid = null;
  }

  /// 用户确认「继续登录（踢出其他设备）」后，提交 continue 表单。
  ///
  /// 返回 false 表示依赖的待决定状态已失效（例如会话已被清理）；
  /// 由上层提示用户重新登录。
  Future<bool> continueSingleSessionLogin() async {
    final pending = _pendingSingleSession;
    final authContext = _pendingIdsAuth;
    final form = pending?.form;
    if (pending == null || authContext == null || form == null) return false;
    final base = Uri.parse(_idsLoginUrl);
    final action = form.action.trim();
    final uri = action.isEmpty ? base : base.resolve(action);
    try {
      final response = await authContext.session.postForm(
        uri,
        headers: {
          ..._buildIdsHeaders(referer: _idsLoginUrl),
          'Origin': 'https://ids.njust.edu.cn',
        },
        fields: form.fields,
        followRedirects: false,
        label: '单处登录提示（继续登录）',
      );
      _recordEvent(
        module: LogModule.http,
        eventType: 'decision',
        step: '单处登录提示：用户确认继续登录，提交 continue',
        detail: 'execution=${form.fields['execution'] ?? ''}',
      );
      return await _completeIdsLogin(
        session: authContext.session,
        authContext: authContext,
        response: response,
        accountType: pending.accountType,
        username: pending.username,
      );
    } on IdsSingleSessionRequiredException {
      rethrow;
    } catch (_) {
      if (identical(_pendingIdsAuth, authContext)) _clearPendingIdsAuth();
      _pendingSingleSession = null;
      rethrow;
    }
  }

  bool _isRedirectStatusCode(int statusCode) {
    return statusCode == 301 ||
        statusCode == 302 ||
        statusCode == 303 ||
        statusCode == 307 ||
        statusCode == 308;
  }

  /// Web 直连时浏览器可能已跟随跳转，直接返回办事大厅最终页。
  bool _isReachedPortal(http.Response response, String body) =>
      response.statusCode == 200 &&
      body.contains('网上办事服务大厅') &&
      !body.contains('pwdEncryptSalt');

  /// 用户取消处理「单处登录」：丢弃已消费的 execution，允许重新登录。
  void cancelSingleSessionDecision() {
    _clearPendingIdsAuth();
  }

  Future<http.Response> _followIdsRedirectChain(
    NjustSession session, {
    required http.Response initialResponse,
    required String referer,
  }) async {
    var response = initialResponse;
    var currentUri = Uri.parse(referer);
    for (var count = 0; _isRedirectStatusCode(response.statusCode); count++) {
      if (count >= 15) throw Exception('登录跳转次数过多，请稍后重试');
      final location =
          response.headers['location'] ?? response.headers['Location'];
      if (location == null || location.isEmpty) throw Exception('登录跳转地址缺失');
      final nextUri = currentUri.resolve(location);
      response = await session.get(
        nextUri,
        headers: _buildIdsHeaders(referer: currentUri.toString()),
        followRedirects: false,
      );
      currentUri = nextUri;
    }
    return response;
  }

  Future<_IdsAuthContext> _prepareIdsAuth(
    String username, {
    required bool forceRefresh,
    required _PortalType accountType,
    bool requireCaptcha = false,
  }) async {
    // 单处登录提示页已经消费了 execution，绝不能把它当成可复用的登录上下文：
    // 否则用户再点一次「登录」会拿旧 execution 重放，最后在本科 SSO 报
    // 「本科教务系统登录未完成」。
    if (_pendingSingleSession != null &&
        _pendingIdsAuth != null &&
        _pendingSingleSession!.username == username) {
      // 会话正卡在「单处登录提示」：无论谁来要登录上下文（登录按钮、验证码
      // 探测、刷新验证码——后两者 forceRefresh=true），都直接把决定权交回
      // 用户，绝不重新 GET 登录页。CAS 的 webflow 是「同浏览器同一时间只有
      // 一份」，任何一次 GET 都会把流程重置回第一步，保留的 execution 随即
      // 作废（诊断日志 20261022_145430 14:53:36 一例：等待用户决定的窗口里
      // 并发流程 GET 了一次登录页，之后提交 continue 报「统一身份认证未完
      // 成」）。决定完成或取消后 pending 会被清理，此处自然放行。
      throw IdsSingleSessionRequiredException(_pendingSingleSession!.form);
    }
    if (!forceRefresh &&
        _pendingSingleSession == null &&
        _pendingIdsAuth != null &&
        _pendingIdsAuth!.username == username) {
      return _pendingIdsAuth!;
    }

    _clearPendingIdsAuth();
    final generation = _authGeneration;
    final session = _sessionFactory();
    try {
      final loginUri = Uri.parse(_idsLoginUrl);
      var response = await session.get(loginUri, headers: _buildIdsHeaders());
      var body = _decodeResponseBody(response.bodyBytes);
      // CAS 会话里已有待处理的「单处登录」流程时（如一次登录 POST 已触发过
      // 提示、或 Web 端代理侧 CookieJar 还留着上游 TGT），GET 登录页不会再
      // 返回登录表单，而是再次返回「单处登录提示」页。这里必须把 continue
      // 表单登记为待决定状态交给用户；否则下面就会报「登录页解析失败」，
      // 登录按钮永远走不到 _loginIds 里的踢出页检测，用户被卡死。
      if (isIdsSingleSessionPage(body)) {
        final form = parseIdsSingleSessionForm(body);
        if (generation != _authGeneration) {
          session.close();
          throw Exception('登录输入已变更，请重新提交');
        }
        _pendingIdsAuth = _IdsAuthContext(
          username: username,
          session: session,
          execution: '',
          passwordSalt: '',
          captchaImageBytes: null,
        );
        _pendingSingleSession = _PendingSingleSession(
          form: form,
          accountType: accountType,
          username: username,
        );
        throw IdsSingleSessionRequiredException(form);
      }
      if (!body.contains('execution') || !body.contains('pwdEncryptSalt')) {
        // 拦截页重试也不会变好，只会继续消耗已被冻结的出口，直接给出提示。
        _ensureNotBlockedPage(body);
        response = await session.get(loginUri, headers: _buildIdsHeaders());
        body = _decodeResponseBody(response.bodyBytes);
      }
      _ensureNotBlockedPage(body);

      final document = html_parser.parse(body);
      final execution =
          document
              .querySelector('input[name="execution"]')
              ?.attributes['value']
              ?.trim() ??
          '';
      final passwordSalt =
          document
              .querySelector('#pwdEncryptSalt')
              ?.attributes['value']
              ?.trim() ??
          '';
      if (execution.isEmpty || passwordSalt.isEmpty) {
        // 登录页里没有表单，最常见的原因是 CAS 认为这个会话「已经登录过」：
        // 带着有效的 TGC 访问 /authserver/login?service=... 会被直接 302 到业务
        // 门户，拿回来的是办事大厅的前端外壳，自然没有 execution。这既不是页面
        // 改版也不是网络问题，先读回 CAS 里的身份，交给上层决定后面怎么走。
        final casUsername = await _fetchCasUsernameOf(session);
        if (casUsername != null) throw _IdsAlreadyAuthenticated(casUsername);
        throw Exception('统一身份认证登录页解析失败');
      }

      Uint8List? captchaImageBytes;
      final needsCaptcha =
          requireCaptcha || await _idsLoginNeedsCaptcha(session, username);
      if (needsCaptcha) {
        captchaImageBytes = await _fetchIdsCaptchaImage(session);
      }

      final authContext = _IdsAuthContext(
        username: username,
        session: session,
        execution: execution,
        passwordSalt: passwordSalt,
        captchaImageBytes: captchaImageBytes,
      );
      if (generation != _authGeneration) throw Exception('登录输入已变更，请重新提交');
      _pendingIdsAuth = authContext;
      return authContext;
    } on IdsSingleSessionRequiredException {
      // 会话已登记进 pending auth，用户「继续登录」还要用它，不能 close。
      rethrow;
    } catch (_) {
      session.close();
      rethrow;
    }
  }

  Future<bool> _idsLoginNeedsCaptcha(
    NjustSession session,
    String username,
  ) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final response = await session.get(
      Uri.parse(
        'https://ids.njust.edu.cn/authserver/checkNeedCaptcha.htl?username=${Uri.encodeQueryComponent(username)}&_=$timestamp',
      ),
      headers: _buildIdsHeaders(referer: _idsLoginUrl),
    );
    try {
      if (response.statusCode != 200) throw const FormatException();
      final data =
          jsonDecode(_decodeResponseBody(response.bodyBytes))
              as Map<String, dynamic>;
      if (data['isNeed'] is! bool) throw const FormatException();
      return data['isNeed'] == true;
    } catch (_) {
      // 出口被冻结时这个接口也可能直接返回拦截页（HTML 而不是 JSON），
      // 先识别出来，别把它报成「验证码状态查询失败」。
      final blocked = WebProxyFailureHint.describeBlockedBody(
        _decodeResponseBody(response.bodyBytes),
      );
      if (blocked != null) throw Exception(blocked);
      throw Exception('验证码状态查询失败，请稍后重试');
    }
  }

  Future<Uint8List> _fetchIdsCaptchaImage(NjustSession session) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final captchaResponse = await session.get(
      Uri.parse(
        'https://ids.njust.edu.cn/authserver/getCaptcha.htl?$timestamp',
      ),
      headers: _buildIdsHeaders(referer: _idsLoginUrl),
    );
    if (captchaResponse.statusCode != 200 ||
        captchaResponse.bodyBytes.isEmpty) {
      throw Exception('验证码图片加载失败，请重试');
    }
    return Uint8List.fromList(captchaResponse.bodyBytes);
  }

  String _encryptIdsPassword(String password, String passwordSalt) {
    final key = encrypt.Key.fromUtf8(passwordSalt);
    final iv = encrypt.IV.fromUtf8(_randomIdsPadding(16));
    final plaintext = '${_randomIdsPadding(64)}$password';
    final encrypter = encrypt.Encrypter(
      encrypt.AES(key, mode: encrypt.AESMode.cbc, padding: 'PKCS7'),
    );
    return encrypter.encrypt(plaintext, iv: iv).base64;
  }

  String _randomIdsPadding(int length) {
    const alphabet = 'ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678';
    final random = math.Random.secure();
    return List.generate(
      length,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  /// 建立研究生系统的应用会话：从门户授权入口进系统，再从左侧菜单取课表入口。
  ///
  /// 只有这条路径会注册 `ASP.NET_SessionId` 与 `MOD_AUTH_CAS`（见
  /// [GraduateLoginPage]）。直接打开业务页只拿到 CAS 票据，业务页会把自己
  /// 踢回登录页，所以这里进不去就等于会话没建起来。
  Future<void> _initializeGraduatePortal(String username) async {
    var serviceUrl = await _fetchGraduateGrantUrl();
    var serviceReferer = await _enterGraduateServiceUrl(serviceUrl);
    var leftMenuBody = await _fetchGraduateLeftMenu(
      username,
      referer: serviceReferer,
    );

    // 门户会话刚建立时，授权入口偶发还没生效：落地页仍是系统自己的登录页。
    // 重新取一次授权再进；只重试一次，会话确实失效时不能反复撞登录。
    if (GraduateLoginPage.matches(leftMenuBody)) {
      _recordEvent(
        module: LogModule.http,
        eventType: 'graduate_portal_retry',
        step: '研究生门户会话未建立',
        detail: '授权入口落地页仍是系统登录页，换新授权重试一次',
      );
      await Future<void>.delayed(const Duration(seconds: 1));
      serviceUrl = await _fetchGraduateGrantUrl();
      serviceReferer = await _enterGraduateServiceUrl(serviceUrl);
      leftMenuBody = await _fetchGraduateLeftMenu(
        username,
        referer: serviceReferer,
      );
      if (GraduateLoginPage.matches(leftMenuBody)) {
        clearSession();
        throw SessionExpiredException('研究生会话已失效，请重新登录');
      }
    }

    _graduateStudentName = _parseGraduateStudentName(leftMenuBody);
    _graduateStudentName ??= await _fetchGraduateStudentNameFallback(
      username: username,
      referer: serviceReferer,
      leftMenuBody: leftMenuBody,
    );
    final courseQueryUrl = _findGraduateMenuAbsoluteUrl(
      leftMenuBody,
      targetName: _graduateCourseEntryName,
      baseUrl: _graduateMenuBaseUrl,
    );
    final scoreQueryUrl = _findGraduateMenuAbsoluteUrl(
      leftMenuBody,
      targetName: _graduateScoreEntryName,
      baseUrl: _graduateMenuBaseUrl,
    );
    // 考试入口是附加功能：找不到时考试列表为空，不能阻断登录与课表同步。
    final examQueryUrl = _findGraduateExamUrl(
      leftMenuBody,
      baseUrl: _graduateMenuBaseUrl,
    );
    if (courseQueryUrl == null || courseQueryUrl.isEmpty) {
      throw Exception('未找到研究生课表入口');
    }
    _graduateCourseQueryUrl = courseQueryUrl;
    _graduateScoreQueryUrl = scoreQueryUrl;
    _graduateExamQueryUrl = examQueryUrl != null && examQueryUrl.isNotEmpty
        ? examQueryUrl
        : null;
  }

  /// 取研究生系统的门户授权入口 `ulogin.aspx?gid_=...`。
  ///
  /// `serviceShow` 依赖门户会话（`ehall2` 的 Cookie），返回的 `serviceUrl`
  /// 是一次性的 SSO 令牌。
  Future<String> _fetchGraduateGrantUrl() async {
    final response = await _get(
      '$_graduateServiceShowUrl&_t=${math.Random().nextDouble()}',
      referer: _idsLoginUrl,
    );
    final body = _decodeResponseBody(response.bodyBytes);
    final json = jsonDecode(body) as Map<String, dynamic>;
    final grantData =
        ((json['data'] as Map<String, dynamic>?)?['grantData']
            as List<dynamic>?) ??
        const [];
    final serviceUrl = grantData.isEmpty
        ? ''
        : (grantData.first as Map<String, dynamic>)['serviceUrl']?.toString() ??
              '';
    if (serviceUrl.isEmpty) {
      throw Exception('研究生服务授权失败');
    }
    return serviceUrl;
  }

  Future<String> _fetchGraduateLeftMenu(
    String username, {
    required String referer,
  }) async {
    final response = await _get(
      'https://yjs.njust.edu.cn/Gstudent/leftmenu.aspx?UID=$username',
      referer: referer,
    );
    return _decodeResponseBody(response.bodyBytes);
  }

  /// 从门户授权入口进研究生系统，返回落地页地址，供后续请求当 Referer。
  ///
  /// 这里自己跟随跳转（`followRedirects: false`），拿到的 Location 在通道模式下
  /// 是网关改写过的包装地址，必须先用 [WebVpnChannel.followUri] 还原。否则指向
  /// 统一身份认证的那一跳会被直接发到网关，网关侧没有 CAS 会话，只会渲染登录页。
  Future<String> _enterGraduateServiceUrl(String serviceUrl) async {
    final session = _requireSession();
    var currentUri = Uri.parse(serviceUrl);
    var currentReferer = _idsLoginUrl;

    var response = await session.get(
      currentUri,
      headers: _buildIdsHeaders(referer: currentReferer),
      followRedirects: false,
    );

    for (var redirectCount = 0; redirectCount < 8; redirectCount++) {
      if (!_isRedirectStatusCode(response.statusCode)) {
        return currentUri.toString();
      }

      final location =
          response.headers['location'] ?? response.headers['Location'] ?? '';
      if (location.isEmpty) {
        return currentUri.toString();
      }

      final nextUri = WebVpnChannel.followUri(currentUri.resolve(location));
      currentReferer = currentUri.toString();
      currentUri = nextUri;
      response = await session.get(
        currentUri,
        headers: _buildIdsHeaders(referer: currentReferer),
        followRedirects: false,
      );
    }

    return currentUri.toString();
  }

  Future<ScheduleResult> _fetchGraduateSchedule({String? semesterName}) async {
    final courseQueryUrl = _graduateCourseQueryUrl;
    if (courseQueryUrl == null || courseQueryUrl.isEmpty) {
      throw Exception('研究生课表入口未初始化');
    }

    var response = await _get(courseQueryUrl, referer: courseQueryUrl);
    var body = _decodeResponseBody(response.bodyBytes);
    _ensureGraduateLoggedIn(body);
    if (SchoolErrorPage.matches(body)) {
      throw Exception(SchoolErrorPage.message);
    }
    var document = html_parser.parse(body);

    if (semesterName?.isNotEmpty ?? false) {
      final selectedText = _graduateSelectedSemesterText(document);
      final optionValue = _graduateSemesterValueByLabel(
        document,
        semesterName!,
      );
      if (optionValue != null &&
          semesterName != selectedText &&
          optionValue != _graduateSelectedSemesterValue(document)) {
        response = await _postForm(
          courseQueryUrl,
          referer: courseQueryUrl,
          fields: _buildGraduateSemesterPostFields(document, optionValue),
        );
        body = _decodeResponseBody(response.bodyBytes);
        _ensureGraduateLoggedIn(body);
        if (SchoolErrorPage.matches(body)) {
          throw Exception(SchoolErrorPage.message);
        }
        document = html_parser.parse(body);
      }
    }

    final semesterNames = document
        .querySelectorAll('#ctl00_contentParent_drpXq option')
        .map((option) => option.text.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList();
    final selectedSemester = _graduateSelectedSemesterText(document) ?? '未知学期';
    final studentName = _graduateDisplayName();
    final courses = _dedupeCourses(
      _mergeContiguousCourses(_parseGraduateScheduleTable(document)),
    );
    final courseTitles = _uniqueTitles(courses.map((course) => course.title));
    _recordParsed(
      '解析课表（研究生）',
      '学期 $selectedSemester（可选 ${semesterNames.length} 个） '
          '${courseTitles.length} 门课程：${_joinTitles(courseTitles)}',
      data: {
        'studentName': studentName,
        'semesterName': selectedSemester,
        'semesterNames': semesterNames,
        'courses': courses.map((course) => course.toJson()).toList(),
      },
    );

    return ScheduleResult(
      studentName: studentName,
      semesterName: selectedSemester,
      courses: courses,
      semesterNames: semesterNames,
    );
  }

  Future<List<ScoreEntry>> _fetchGraduateScores() async {
    final scoreQueryUrl = _graduateScoreQueryUrl;
    if (scoreQueryUrl == null || scoreQueryUrl.isEmpty) {
      return const [];
    }

    final response = await _get(scoreQueryUrl, referer: scoreQueryUrl);
    final body = _decodeResponseBody(response.bodyBytes);
    _ensureGraduateLoggedIn(body);
    final document = html_parser.parse(body);
    final table = document.querySelector('#ctl00_contentParent_dgData');
    if (table == null) {
      return const [];
    }

    final rows = table.querySelectorAll('tr');
    if (rows.length <= 1) {
      return const [];
    }

    final entries = <ScoreEntry>[];
    for (final row in rows.skip(1)) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 12) {
        continue;
      }
      entries.add(
        ScoreEntry(
          semester: _graduateScoreSemesterLabel(_cellText(cells, 3)),
          courseCode: '',
          courseName: _cellText(cells, 0),
          score: _cellText(cells, 7),
          scoreFlag: _cellText(cells, 8),
          credit: _cellText(cells, 2),
          totalHours: _cellText(cells, 1),
          assessmentMethod: _cellText(cells, 6),
          courseAttribute: _cellText(cells, 9),
          courseNature: _cellText(cells, 10),
        ),
      );
    }

    _recordParsed(
      '解析成绩（研究生）',
      '${entries.length} 条：'
          '${_joinTitles(_uniqueTitles(entries.map((entry) => entry.score.isEmpty ? entry.title : '${entry.title}(${entry.score})')))}',
      data: entries.map((entry) => entry.toJson()).toList(),
    );
    return entries;
  }

  void _ensureGraduateLoggedIn(String body) {
    if (GraduateLoginPage.matches(body) ||
        body.contains('统一身份认证') ||
        body.contains('用户登录') ||
        body.contains('authserver/login')) {
      clearSession();
      throw SessionExpiredException('研究生会话已失效，请重新登录');
    }
  }

  void _clearPendingIdsAuth() {
    ++_authGeneration;
    _pendingIdsAuth?.session.close();
    _pendingIdsAuth = null;
    _pendingSingleSession = null;
  }

  Map<String, String> _buildIdsHeaders({String? referer}) {
    return {
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'User-Agent': _desktopUserAgent,
      'Referer': ?referer,
    };
  }

  String _idsLoginErrorMessage(String body) {
    // 单处登录提示页没有 #formErrorTip；如果自动 continue 仍未完成，
    // 说明其他会话没有被成功踢出，不能退化成「账号密码错误」。
    if (isIdsSingleSessionPage(body)) {
      return '账号已在其他设备登录，请先处理单处登录设置后重试';
    }
    // 冻结页没有 #formErrorTip，若不先识别，会退化成「请检查账号和密码」，
    // 把服务端的拦截误导成用户的输入问题。
    final blocked = WebProxyFailureHint.describeBlockedBody(body);
    if (blocked != null) return blocked;
    final document = html_parser.parse(body);
    final tip = document.querySelector('#formErrorTip')?.text.trim();
    if (tip != null && tip.isNotEmpty) return tip;
    return '登录失败，请检查账号、密码或验证码';
  }

  /// 响应正文是学校的 IP 冻结 / 访问拦截说明页时，抛出可直接展示给用户的错误。
  ///
  /// 只在**本该是登录表单**的位置调用：正常业务页面里可能出现「冻结」「屏蔽」
  /// 等字样（课程名、脚本），拿全文扫业务页面会误伤。
  void _ensureNotBlockedPage(String body) {
    final message = WebProxyFailureHint.describeBlockedBody(body);
    if (message != null) throw Exception(message);
  }

  String _graduateScoreSemesterLabel(String rawValue) {
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty) {
      return '未分类学期';
    }
    final numeric = int.tryParse(trimmed);
    if (numeric == null) {
      return trimmed;
    }
    return '第 $numeric 学期';
  }

  /// 研究生门户 leftmenu.aspx 顶部的「欢迎您:姓名」。
  ///
  /// 姓名与学期、登录时长在同一行文本里。先让 HTML 解析器解掉标签与实体，
  /// 再按标签截取，避免把后面的「2026-2027秋学期」一起吞进去。
  /// 研究生账号在界面上显示的姓名，格式与本科一致。
  ///
  /// 本科取自正方课表页的 `.Nsb_top_menu_nc`，原文就是「张三（2021123456）」，
  /// 姓名与学号在同一段文本里，界面原样显示，不再另拼。研究生门户顶栏只给
  /// 姓名，这里补上括号里的学号，两边显示格式才一致。
  String _graduateDisplayName() {
    final name = _graduateStudentName?.trim() ?? '';
    final sid = _activeUsername?.trim() ?? '';
    if (name.isEmpty) {
      return sid.isEmpty ? '未知' : sid;
    }
    if (sid.isEmpty) {
      return name;
    }
    return '$name($sid)';
  }

  /// 研究生门户顶栏「欢迎您:姓名」。
  ///
  /// 姓名与学期、登录时长在同一行文本里。先让 HTML 解析器解掉标签与实体，
  /// 再按标签截取，避免把后面的「2026-2027秋学期」一起吞进去。
  ///
  /// 优先按 2 到 6 个汉字匹配（少数民族姓名允许带间隔号），命中不了再退回
  /// 到宽松规则。顶栏里姓名后面可能紧贴「退出」「同学」这类文字，只靠
  /// 「非空白非数字」截断会多吞字符。
  String? _parseGraduateStudentName(String html) {
    if (html.trim().isEmpty) {
      return null;
    }
    final text = html_parser.parse(html).body?.text ?? html;
    final strict = RegExp(
      r'欢迎您[:：]\s*([\u4e00-\u9fa5]{2,6}(?:[·•][\u4e00-\u9fa5]{2,10})?)',
    ).firstMatch(text);
    final strictName = strict?.group(1)?.trim();
    if (strictName != null && strictName.isNotEmpty) {
      return strictName;
    }
    final loose = RegExp(r'欢迎您[:：]\s*([^\s\d<，,。]{2,16})').firstMatch(text);
    final looseName = loose?.group(1)?.trim();
    if (looseName == null || looseName.isEmpty) {
      return null;
    }
    return looseName;
  }

  /// 姓名在 leftmenu 里解析不到时的回退。
  ///
  /// 门户首页 `Default.aspx` 是框架页，脚本里给三个 iframe 赋 src：
  /// `leftmenu.aspx`（zTree 菜单数据）、`loging.aspx`（内容区）、
  /// `topmenu.aspx`（顶栏）。姓名只在顶栏那一帧里。
  ///
  /// 注意文件名是全小写的 `topmenu.aspx`，写成 `Top.aspx` 会 302 到
  /// `error.njust.edu.cn` 的 404 页。
  Future<String?> _fetchGraduateStudentNameFallback({
    required String username,
    required String referer,
    required String leftMenuBody,
  }) async {
    for (final page in const <String>['topmenu.aspx', 'loging.aspx']) {
      try {
        final response = await _get(
          '$_graduateMenuBaseUrl$page?UID=$username',
          referer: referer,
          label: '研究生门户姓名（$page）',
        );
        final name = _parseGraduateStudentName(
          _decodeResponseBody(response.bodyBytes),
        );
        if (name != null) {
          _recordParsed('研究生门户姓名', '取自 $page');
          return name;
        }
      } catch (_) {
        continue;
      }
    }
    _recordParsed(
      '研究生门户姓名',
      leftMenuBody.contains('欢迎您')
          ? 'leftmenu 含「欢迎您」但未匹配，顶栏帧也未取到'
          : 'leftmenu 与顶栏帧均不含「欢迎您」，姓名回退学号',
    );
    return null;
  }

  /// 考试入口先按菜单名找，找不到再按页面路径找。
  ///
  /// 菜单名属于展示文案，研究生门户改版时可能微调；页面路径比它稳定。
  String? _findGraduateExamUrl(String html, {required String baseUrl}) {
    final byName = _findGraduateMenuAbsoluteUrl(
      html,
      targetName: _graduateExamEntryName,
      baseUrl: baseUrl,
    );
    if (byName != null && byName.isNotEmpty) {
      return byName;
    }

    final blockPattern = RegExp(
      r"var\s+(nodes\d+)\s*=\s*\[(.*?)\];",
      dotAll: true,
    );
    final itemPattern = RegExp(
      r"\{[^{}]*?name:\s*'([^']*)'[^{}]*?url:\s*'([^']*)'[^{}]*?\}",
      dotAll: true,
    );
    for (final block in blockPattern.allMatches(html)) {
      for (final item in itemPattern.allMatches(block.group(2) ?? '')) {
        final relativeUrl = item.group(2)?.trim() ?? '';
        if (relativeUrl.contains('CourseTestInfo.aspx')) {
          return Uri.parse(baseUrl).resolve(relativeUrl).toString();
        }
      }
    }
    return null;
  }

  String? _findGraduateMenuAbsoluteUrl(
    String html, {
    required String targetName,
    required String baseUrl,
  }) {
    final blockPattern = RegExp(
      r"var\s+(nodes\d+)\s*=\s*\[(.*?)\];",
      dotAll: true,
    );
    final itemPattern = RegExp(
      r"\{[^{}]*?name:\s*'([^']*)'[^{}]*?url:\s*'([^']*)'[^{}]*?\}",
      dotAll: true,
    );

    for (final block in blockPattern.allMatches(html)) {
      final blockBody = block.group(2) ?? '';
      for (final item in itemPattern.allMatches(blockBody)) {
        final name = item.group(1)?.trim() ?? '';
        if (name != targetName) {
          continue;
        }
        final relativeUrl = item.group(2)?.trim() ?? '';
        if (relativeUrl.isEmpty) {
          return null;
        }
        return Uri.parse(baseUrl).resolve(relativeUrl).toString();
      }
    }
    return null;
  }

  String? _graduateSelectedSemesterText(
    dom.Document document, {
    String selectId = 'ctl00_contentParent_drpXq',
  }) {
    return document
        .querySelector('#$selectId option[selected="selected"]')
        ?.text
        .trim();
  }

  String? _graduateSelectedSemesterValue(
    dom.Document document, {
    String selectId = 'ctl00_contentParent_drpXq',
  }) {
    return document
        .querySelector('#$selectId option[selected="selected"]')
        ?.attributes['value']
        ?.trim();
  }

  String? _graduateSemesterValueByLabel(
    dom.Document document,
    String semesterName, {
    String selectId = 'ctl00_contentParent_drpXq',
  }) {
    for (final option in document.querySelectorAll('#$selectId option')) {
      final label = option.text.trim();
      final value = option.attributes['value']?.trim() ?? '';
      if (semesterName == label || semesterName == value) {
        return value;
      }
    }
    return null;
  }

  Map<String, String> _buildGraduateSemesterPostFields(
    dom.Document document,
    String semesterValue, {
    String selectName = 'ctl00\$contentParent\$drpXq',
  }) {
    String valueOf(String selector) =>
        document.querySelector(selector)?.attributes['value']?.trim() ?? '';

    return {
      '__EVENTTARGET': selectName,
      '__EVENTARGUMENT': '',
      '__LASTFOCUS': '',
      '__VIEWSTATE': valueOf('#__VIEWSTATE'),
      '__VIEWSTATEGENERATOR': valueOf('#__VIEWSTATEGENERATOR'),
      '__EVENTVALIDATION': valueOf('#__EVENTVALIDATION'),
      '__VIEWSTATEENCRYPTED': valueOf('#__VIEWSTATEENCRYPTED'),
      selectName: semesterValue,
    };
  }

  List<CourseBlockData> _parseGraduateScheduleTable(dom.Document document) {
    final table = document.querySelector('#ctl00_contentParent_dgData');
    if (table == null) {
      final notice = extractPageNotice(document);
      throw Exception(notice == null ? '课表页已获取，但页面中没有课表表格。' : '教务系统提示：$notice');
    }

    final rows = table.querySelectorAll('tr');
    if (rows.length <= 1) {
      return const [];
    }

    final colorAssignments = <String, Color>{};
    final usedColorValues = <int>{};
    final occupiedRows = List<int>.filled(7, 0);
    final result = <CourseBlockData>[];

    for (final row in rows.skip(1)) {
      final cells = row.querySelectorAll('td');
      if (cells.isEmpty) {
        continue;
      }

      final sectionCellIndex = cells.indexWhere(
        (cell) => RegExp(r'^\d+$').hasMatch(cell.text.trim()),
      );
      if (sectionCellIndex < 0) {
        continue;
      }
      final startSection =
          (int.tryParse(cells[sectionCellIndex].text.trim()) ?? 1) - 1;
      final dayCells = cells.skip(sectionCellIndex + 1).toList();
      var dayIndex = 0;

      for (final cell in dayCells) {
        while (dayIndex < 7 && occupiedRows[dayIndex] > 0) {
          occupiedRows[dayIndex]--;
          dayIndex++;
        }
        if (dayIndex >= 7) {
          break;
        }

        final sectionCount =
            int.tryParse(cell.attributes['rowspan'] ?? '1') ?? 1;
        final text = _normalizeWhitespace(cell.text.replaceAll('\u00a0', ' '));
        if (text.isNotEmpty) {
          result.addAll(
            _parseGraduateCourseEntries(
              text,
              colorAssignments: colorAssignments,
              dayIndex: dayIndex,
              startSection: startSection,
              sectionCount: sectionCount,
              usedColorValues: usedColorValues,
            ),
          );
        }

        if (sectionCount > 1) {
          occupiedRows[dayIndex] = sectionCount - 1;
        }
        dayIndex++;
      }

      while (dayIndex < 7) {
        if (occupiedRows[dayIndex] > 0) {
          occupiedRows[dayIndex]--;
        }
        dayIndex++;
      }
    }

    return result;
  }

  List<CourseBlockData> _parseGraduateCourseEntries(
    String text, {
    required Map<String, Color> colorAssignments,
    required int dayIndex,
    required int startSection,
    required int sectionCount,
    required Set<int> usedColorValues,
  }) {
    final parts = text
        .split('；')
        .map(_normalizeWhitespace)
        .where((item) => item.isNotEmpty)
        .toList();
    final courses = <CourseBlockData>[];

    for (final part in parts) {
      final match = RegExp(
        r'^(.*?)｛(.*?)(?:\[教师:(.*?),地点:(.*?)\])?｝$',
      ).firstMatch(part);
      if (match == null) {
        courses.add(
          CourseBlockData(
            title: part,
            note: '',
            location: '未知',
            teacher: '未知',
            dayIndex: dayIndex,
            startSection: startSection,
            sectionCount: sectionCount,
            color: allocateCourseColor(
              part,
              assignedColors: colorAssignments,
              usedColorValues: usedColorValues,
            ),
            activeWeeks: _unknownWeeks(),
            // 这条是从明细列表补的，教务网格里没有它，周次无从得知。
            weeksUnconfirmed: true,
          ),
        );
        continue;
      }

      final title = _normalizeWhitespace(match.group(1) ?? '');
      final weeks = _normalizeWhitespace(match.group(2) ?? '');
      final teacher = _normalizeWhitespace(match.group(3) ?? '未知');
      final location = _normalizeWhitespace(match.group(4) ?? '未知');
      courses.add(
        CourseBlockData(
          title: title.isEmpty ? '未命名课程' : title,
          note: '',
          location: location.isEmpty ? '未知' : location,
          teacher: teacher.isEmpty ? '未知' : teacher,
          dayIndex: dayIndex,
          startSection: startSection,
          sectionCount: sectionCount,
          color: allocateCourseColor(
            title.isEmpty ? part : title,
            assignedColors: colorAssignments,
            usedColorValues: usedColorValues,
          ),
          activeWeeks: _parseWeeks(weeks),
        ),
      );
    }

    return courses;
  }

  /// 把课表页 HTML 里的网格条目原样导出为可打印字符串，仅用于联调与回归。
  ///
  /// 生产链路见 [fetchSchedule]；这里只是把 [_parseKbTable] 的结果摊平，
  /// 方便离线对比「网格」与「打印导出」两套解析在同一份页面上的差异。
  @visibleForTesting
  List<String> dumpGridSchedule(String html) => [
    for (final item in _parseKbTable(html))
      [
        item.displayName,
        item.day,
        item.bigSection,
        item.weeks,
        item.teacher,
        item.classroom,
      ].join(' | '),
  ];

  /// 把明细列表（`#dataList`）解析出的节次映射与课程号/学分摊平，仅用于联调。
  @visibleForTesting
  Map<String, List<String>> dumpDataListSchedule(String html) {
    final document = html_parser.parse(html);
    final dataList = document.querySelector('#dataList');
    if (dataList == null) return const {};
    final result = <String, List<String>>{};
    for (final entry in _parseDataListSectionMap(dataList).entries) {
      result[entry.key] = [
        for (final range in entry.value) '${range.$1}-${range.$2}',
      ];
    }
    for (final entry in _parseDataListCourseInfo(dataList).entries) {
      result['课程号/学分|${entry.key}'] = [
        entry.value.courseCode,
        entry.value.credit,
      ];
    }
    return result;
  }

  List<_KbScheduleItem> _parseKbTable(String html) {
    final document = html_parser.parse(html);
    final table = document.querySelector('#kbtable');
    if (table == null) {
      return const [];
    }

    final rows = table.querySelectorAll('tr');
    if (rows.isEmpty) {
      return const [];
    }

    final weekdays = rows.first
        .querySelectorAll('th')
        .skip(1)
        .map((cell) => cell.text.trim())
        .toList();
    final result = <_KbScheduleItem>[];

    for (final row in rows.skip(1)) {
      final header = row.querySelector('th');
      if (header == null) {
        continue;
      }
      final bigSection = header.text.replaceAll('\u00a0', '').trim();
      final cells = row.querySelectorAll('td');
      for (var col = 0; col < cells.length && col < weekdays.length; col++) {
        final day = weekdays[col];
        final div = cells[col].querySelector('.kbcontent');
        if (div == null) {
          continue;
        }
        final parts = div.innerHtml.split(
          RegExp(r'---------------------|-{10,}'),
        );
        for (final part in parts) {
          final fragment = html_parser.parseFragment(part);
          final lines = (fragment.text ?? '')
              .split('\n')
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .toList();
          if (lines.isEmpty) {
            continue;
          }
          final name = part
              .split("<br>")
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .toList()[0];
          final weeks =
              fragment.querySelector('font[title="周次(节次)"]')?.text.trim() ?? '';
          final classroom =
              fragment.querySelector('font[title="教室"]')?.text.trim() ?? '';
          final teacher =
              fragment.querySelector('font[title="老师"]')?.text.trim() ?? '';
          // 体育课等会带“分组名”（如足球2、篮球1），是区分上课项目的关键信息，
          // 需拼到课程名后展示；课程名本身仍保留原值用于与下方课程清单匹配。
          final groupName =
              fragment.querySelector('font[title="分组名"]')?.text.trim() ?? '';
          result.add(
            _KbScheduleItem(
              name: name,
              groupName: groupName,
              day: day,
              bigSection: bigSection,
              weeks: weeks,
              classroom: classroom,
              teacher: teacher,
            ),
          );
        }
      }
    }

    return result;
  }

  Map<String, List<(int, int)>> _parseDataListSectionMap(dom.Element dataList) {
    final result = <String, List<(int, int)>>{};
    final rows = dataList.querySelectorAll('tr').skip(1);
    for (final row in rows) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 9) {
        continue;
      }
      final name = cells[3].text.trim();
      if (name.isEmpty) {
        continue;
      }
      final timeLines = _extractLines(cells[5].innerHtml);
      for (final line in timeLines) {
        // 一行里可能挤着多个时段（教务偶尔用空格而不是 <br> 分隔），只取
        // 第一个会漏数据，被漏掉的时段就只能退回大节起点。
        final matches = RegExp(
          r'(星期[一二三四五六日])\s*[（(]([^)）]*)[)）]',
        ).allMatches(line);
        for (final match in matches) {
          final day = match.group(1)!;
          final smallSection = match.group(2)!;
          final bigSection = _getBigSection(smallSection);
          if (bigSection.isEmpty) {
            continue;
          }
          final key = _scheduleKey(name, day, bigSection);
          final ranges = _parseSectionRanges(smallSection);
          if (ranges.isEmpty) {
            continue;
          }
          final target = result.putIfAbsent(key, () => []);
          for (final range in ranges) {
            if (!target.contains(range)) {
              target.add(range);
            }
          }
        }
      }
    }
    return result;
  }

  /// 从「列表」表格取每门课的课程号与学分。
  ///
  /// 返回的映射同时按两种键建索引：
  /// - `slot:<课程名|星期|大节>`：该课程号/学分对应的上课时段，优先使用；
  /// - 规范化课程名：仅当同名记录只有一个课程号/学分时才能按名兜底。
  ///
  /// 同名不同课程号（必修 01095101 与通识选修 HX000019 都叫「武器装备
  /// 概论」）不建立课程名索引；时段不同则各走各的 slot 键，避免把课程号
  /// 挂到同名必修课的课块上。
  ///
  /// 列顺序：序号 / 课程号 / 课序号 / 课程名称 / 教师 / 时间 / 学分 / 地点 / …
  Map<String, _CourseListInfo> _parseDataListCourseInfo(dom.Element dataList) {
    final bySlot = <String, _CourseListInfo>{};
    final ambiguousSlots = <String>{};
    final byName = <String, _CourseListInfo>{};
    final ambiguousNames = <String>{};

    void put(
      Map<String, _CourseListInfo> target,
      Set<String> ambiguous,
      String key,
      _CourseListInfo info,
    ) {
      if (ambiguous.contains(key)) {
        return;
      }
      final existing = target[key];
      if (existing == null) {
        target[key] = info;
        return;
      }
      if (existing.courseCode != info.courseCode ||
          existing.credit != info.credit) {
        ambiguous.add(key);
      }
    }

    for (final row in dataList.querySelectorAll('tr').skip(1)) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 9) {
        continue;
      }
      final name = cells[3].text.trim();
      if (name.isEmpty) {
        continue;
      }
      final info = _CourseListInfo(
        courseCode: _normalizeWhitespace(cells[1].text),
        credit: _normalizeWhitespace(cells[6].text),
      );
      final normalizedName = _normalizeCourseName(name);
      if (normalizedName.isNotEmpty) {
        put(byName, ambiguousNames, normalizedName, info);
      }
      for (final line in _extractLines(cells[5].innerHtml)) {
        final matches = RegExp(
          r'(星期[一二三四五六日])\s*[（(]([^)）]*)[)）]',
        ).allMatches(line);
        for (final match in matches) {
          final day = match.group(1)!;
          final bigSection = _getBigSection(match.group(2)!);
          if (bigSection.isEmpty) {
            continue;
          }
          put(
            bySlot,
            ambiguousSlots,
            _courseInfoSlotKey(_scheduleKey(name, day, bigSection)),
            info,
          );
        }
      }
    }

    return <String, _CourseListInfo>{
      for (final entry in bySlot.entries)
        if (!ambiguousSlots.contains(entry.key)) entry.key: entry.value,
      for (final entry in byName.entries)
        if (!ambiguousNames.contains(entry.key)) entry.key: entry.value,
    };
  }

  /// 明细列表的课程号/学分索引里，按时段索引的键前缀。
  ///
  /// 与按课程名兜底的键分开，避免课程名恰好长成 `名|星期|大节` 时互相
  /// 覆盖；也避免同名课程的时段索引被误当成名称索引。
  static String _courseInfoSlotKey(String scheduleKey) => 'slot:$scheduleKey';

  List<String> _extractLines(String innerHtml) {
    // 教务的明细表用 `</br>` 这种非法闭合写法，只匹配 `<br>` 会漏掉它：
    // 整段时间会被当成一行，正则只取到第一个时段，表现为「某些课凭空消失」。
    final normalized = innerHtml.replaceAll(
      RegExp(r'</?br\s*/?>', caseSensitive: false),
      '\n',
    );
    return (html_parser.parseFragment(normalized).text ?? '')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  String _getBigSection(String smallSection) {
    final match = RegExp(r'(\d+)').firstMatch(smallSection);
    if (match == null) {
      return '';
    }
    final start = int.parse(match.group(1)!);
    if (start >= 1 && start <= 3) return '第一大节';
    if (start >= 4 && start <= 5) return '第二大节';
    if (start >= 6 && start <= 7) return '第三大节';
    if (start >= 8 && start <= 10) return '第四大节';
    if (start >= 11 && start <= 13) return '第五大节';
    if (start == 14) return '中午';
    return '';
  }

  List<(int, int)> _parseSectionRanges(String raw) {
    return RegExp(r'(\d+)(?:-(\d+))?').allMatches(raw).map((match) {
      final start = int.parse(match.group(1)!);
      final end = int.parse(match.group(2) ?? match.group(1)!);
      return (start, end);
    }).toList();
  }

  (int, int)? _sectionRangeForBigSection(String bigSection) {
    switch (bigSection) {
      case '第一大节':
        return (1, 3);
      case '第二大节':
        return (4, 5);
      case '第三大节':
        return (6, 7);
      case '第四大节':
        return (8, 10);
      case '第五大节':
        return (11, 13);
      case '中午':
        return (14, 14);
      default:
        return null;
    }
  }

  /// 星期名 → 0 基下标；认不出来时返回 null。
  ///
  /// 这里刻意不给兜底值：默认 0 会把课悄悄画到周一那一列，用户看到的是
  /// 「课跑错天」，比少显示一块更难排查。调用方发现 null 就丢弃该块并计入告警。
  int? _dayIndex(String day) {
    const mapping = {
      '星期一': 0,
      '星期二': 1,
      '星期三': 2,
      '星期四': 3,
      '星期五': 4,
      '星期六': 5,
      '星期日': 6,
    };
    return mapping[day];
  }

  List<int> _parseWeeks(String raw) {
    if (raw.trim().isEmpty || raw.contains('未知')) {
      return _unknownWeeks();
    }
    final text = raw
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('，', ',')
        .replaceAll('、', ',')
        .replaceAll('周次', '')
        .replaceAll('周', '');
    final isOdd = text.contains('单');
    final isEven = text.contains('双');
    final values = <int>{};
    final matches = RegExp(r'(\d+)(?:-(\d+))?').allMatches(text);
    for (final match in matches) {
      final start = int.parse(match.group(1)!);
      final end = int.parse(match.group(2) ?? match.group(1)!);
      final step = (isOdd || isEven) ? 2 : 1;
      var current = start;
      if (isOdd && current.isEven) current++;
      if (isEven && current.isOdd) current++;
      for (; current <= end; current += step) {
        if (current >= 1 && current <= 25) {
          values.add(current);
        }
      }
    }
    if (values.isEmpty) {
      return _unknownWeeks();
    }
    return values.toList()..sort();
  }

  List<int> _unknownWeeks() {
    // 周次确定不下来时按「每周都有」处理。
    //
    // 之前返回 `[1]`，等于把所有解析不出周次的课都藏到第 1 周——表现就是
    // 「教务里明明有这节课，App 里怎么都找不到」。宁可多显示几周，
    // 也不能因为猜错周次让整节课消失。
    return List<int>.generate(20, (index) => index + 1);
  }

  List<CourseBlockData> _dedupeCourses(List<CourseBlockData> courses) {
    final seen = <String>{};
    final result = <CourseBlockData>[];
    for (final course in courses) {
      final key = jsonEncode([
        course.title,
        course.location,
        course.teacher,
        course.dayIndex,
        course.startSection,
        course.sectionCount,
        course.activeWeeks,
      ]);
      if (seen.add(key)) {
        result.add(course);
      }
    }
    return result;
  }

  List<CourseBlockData> _mergeContiguousCourses(List<CourseBlockData> courses) {
    final sorted = [...courses]
      ..sort((left, right) {
        final sourceCompare = left.source.index.compareTo(right.source.index);
        if (sourceCompare != 0) {
          return sourceCompare;
        }
        final titleCompare = left.title.compareTo(right.title);
        if (titleCompare != 0) {
          return titleCompare;
        }
        final teacherCompare = left.teacher.compareTo(right.teacher);
        if (teacherCompare != 0) {
          return teacherCompare;
        }
        final locationCompare = left.location.compareTo(right.location);
        if (locationCompare != 0) {
          return locationCompare;
        }
        final noteCompare = left.note.compareTo(right.note);
        if (noteCompare != 0) {
          return noteCompare;
        }
        final dayCompare = left.dayIndex.compareTo(right.dayIndex);
        if (dayCompare != 0) {
          return dayCompare;
        }
        final weeksCompare = jsonEncode(
          left.activeWeeks,
        ).compareTo(jsonEncode(right.activeWeeks));
        if (weeksCompare != 0) {
          return weeksCompare;
        }
        return left.startSection.compareTo(right.startSection);
      });

    final merged = <CourseBlockData>[];
    for (final course in sorted) {
      if (merged.isEmpty) {
        merged.add(course);
        continue;
      }
      final previous = merged.last;
      if (_canMergeCourses(previous, course)) {
        final mergedEnd = math.max(previous.endSection, course.endSection);
        merged[merged.length - 1] = previous.copyWith(
          startSection: math.min(previous.startSection, course.startSection),
          sectionCount:
              mergedEnd - math.min(previous.startSection, course.startSection),
        );
        continue;
      }
      merged.add(course);
    }
    return merged;
  }

  bool _canMergeCourses(CourseBlockData left, CourseBlockData right) {
    if (left.source != right.source ||
        left.title != right.title ||
        left.note != right.note ||
        // 周次备注不同的课不合并，避免备注被覆盖。
        left.weekNotesSignature != right.weekNotesSignature ||
        left.location != right.location ||
        left.teacher != right.teacher ||
        left.dayIndex != right.dayIndex) {
      return false;
    }
    if (!_sameWeeks(left.activeWeeks, right.activeWeeks)) {
      return false;
    }
    return right.startSection <= left.endSection;
  }

  bool _sameWeeks(List<int> left, List<int> right) {
    if (left.length != right.length) {
      return false;
    }
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) {
        return false;
      }
    }
    return true;
  }

  /// [weeks] 里还没有被现有任一组合覆盖的那些周次。
  ///
  /// 用于「网格补段」：同一格里同一门课的多段周次互不相交（13 周 / 14-19 周），
  /// 导出漏画的那段整段补回来；与导出有重叠时只补差集，不重复出块。
  List<int> _uncoveredWeeks(
    List<
      ({
        List<int> weeks,
        bool weeksUnconfirmed,
        String classroom,
        String teacher,
      })
    >
    variants,
    List<int> weeks,
  ) {
    final covered = <int>{for (final variant in variants) ...variant.weeks};
    return [
      for (final week in weeks)
        if (!covered.contains(week)) week,
    ];
  }

  String _cellText(List<dom.Element> cells, int index) {
    if (index < 0 || index >= cells.length) {
      return '';
    }
    return _normalizeWhitespace(cells[index].text);
  }

  String _extractCourseCode(dom.Element cell) {
    final ownText = cell.nodes
        .whereType<dom.Text>()
        .map((node) => node.text)
        .join(' ')
        .trim();
    if (ownText.isNotEmpty) {
      return _normalizeWhitespace(ownText);
    }

    final fullText = _normalizeWhitespace(cell.text);
    final match = RegExp(r'[A-Za-z0-9]+').firstMatch(fullText);
    return match?.group(0) ?? fullText;
  }

  String _normalizeWhitespace(String value) =>
      _normalizeWhitespaceStatic(value);

  /// 解析教学周历页面里「第 1 周」的起始日期（第 1 周周一）。
  ///
  /// 页面由教务控制、格式没有承诺，这里宽松取证：
  /// 1. 优先找首列为「第1周 / 01周 / 1」的表格行，取行内最早日期；
  /// 2. 行内只有月日时，年份由学期标识推断（秋季学期取学年第 1 年，春季取第 2 年），
  ///    并用月份合理性过滤掉周次、节次之类的数字（秋季 6~12 月，春季 1~8 月）；
  /// 3. 页面不是表格时，退回正文中「第1周」字样之后的第一处日期；
  /// 4. 解析出的日期不是周一（教务数据偶有偏差）时，对齐到所在周的周一。
  @visibleForTesting
  static DateTime? parseJxzlFirstWeekStartDate(String html, String term) {
    final document = html_parser.parse(html);
    final weekRowPattern = RegExp(r'^第\s*0?1\s*周$');
    for (final row in document.querySelectorAll('tr')) {
      final cells = row.querySelectorAll('td, th');
      if (cells.isEmpty) continue;
      final label = _normalizeWhitespaceStatic(cells.first.text);
      final isFirstWeek =
          weekRowPattern.hasMatch(label) ||
          (label.length <= 2 && int.tryParse(label) == 1);
      if (!isFirstWeek) continue;
      // 强智的周历把完整日期放在格子的 title 属性里（title="2026年08月24"），
      // 正文只显示「日」、周末才显示「月日」：优先取 title，最精确；
      // title 缺失时再退回行文本（月日 + 学期推年份 + 周一对齐）。
      final fromTitles = _earliestFullDate(
        row
            .querySelectorAll('[title]')
            .map((cell) => cell.attributes['title'] ?? '')
            .toList(),
      );
      if (fromTitles != null) return _snapToSemesterMonday(fromTitles);
      final date = _earliestDateInText(
        _normalizeWhitespaceStatic(row.text),
        term,
      );
      if (date != null) return _snapToSemesterMonday(date);
    }

    final bodyText = _normalizeWhitespaceStatic(document.body?.text ?? '');
    final marker = RegExp(r'第\s*0?1\s*周').firstMatch(bodyText);
    if (marker != null) {
      final windowEnd = math.min(bodyText.length, marker.end + 48);
      final date = _earliestDateInText(
        bodyText.substring(marker.end, windowEnd),
        term,
      );
      if (date != null) return _snapToSemesterMonday(date);
    }
    return null;
  }

  /// 在一组文本里找最早的完整日期（含年份）；一个都没有返回 null。
  static DateTime? _earliestFullDate(List<String> texts) {
    final pattern = RegExp(
      r'(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})',
    );
    DateTime? earliest;
    for (final text in texts) {
      for (final match in pattern.allMatches(text)) {
        final date = _buildCalendarDate(
          int.tryParse(match.group(1)!),
          int.tryParse(match.group(2)!),
          int.tryParse(match.group(3)!),
        );
        if (date != null && (earliest == null || date.isBefore(earliest))) {
          earliest = date;
        }
      }
    }
    return earliest;
  }

  /// 一段文本里最早的日期。完整日期（含年份）优先；只有月日时按学期推算年份。
  static DateTime? _earliestDateInText(String text, String term) {
    final fullPattern = RegExp(
      r'(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})',
    );
    DateTime? earliest;
    for (final match in fullPattern.allMatches(text)) {
      final date = _buildCalendarDate(
        int.tryParse(match.group(1)!),
        int.tryParse(match.group(2)!),
        int.tryParse(match.group(3)!),
      );
      if (date != null && (earliest == null || date.isBefore(earliest))) {
        earliest = date;
      }
    }
    if (earliest != null) return earliest;

    // 只剩月日：先把完整日期抹掉，避免「2026-08-24」里的「08-24」被重复匹配。
    final monthDayText = text.replaceAll(fullPattern, ' ');
    final inferredYear = inferAcademicYearForTerm(term);
    if (inferredYear == null) return null;
    final termIndex = semesterIndexOf(term);
    final monthMin = termIndex <= 1 ? 6 : 1;
    final monthMax = termIndex <= 1 ? 12 : 8;
    for (final match in RegExp(
      r'(\d{1,2})\s*[-/月]\s*(\d{1,2})\s*日?',
    ).allMatches(monthDayText)) {
      final month = int.tryParse(match.group(1)!);
      final day = int.tryParse(match.group(2)!);
      if (month == null || day == null) continue;
      if (month < monthMin || month > monthMax) continue;
      final date = _buildCalendarDate(inferredYear, month, day);
      if (date != null && (earliest == null || date.isBefore(earliest))) {
        earliest = date;
      }
    }
    return earliest;
  }

  /// 第 1 周第一天定义为周一；最小日期偏掉时对齐回所在周的周一
  /// （周日凌晨视为上一周，向后对齐一天）。
  static DateTime _snapToSemesterMonday(DateTime date) {
    if (date.weekday == DateTime.monday) return date;
    if (date.weekday == DateTime.sunday) {
      return date.add(const Duration(days: 1));
    }
    return date.subtract(Duration(days: date.weekday - DateTime.monday));
  }

  static DateTime? _buildCalendarDate(int? year, int? month, int? day) {
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  static String _normalizeWhitespaceStatic(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _decodeResponseBody(List<int> bytes) {
    if (bytes.isEmpty) {
      return '';
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  String _scheduleKey(String name, String day, String bigSection) {
    final normalizedName = _normalizeCourseName(name);
    return '$normalizedName|$day|$bigSection';
  }

  /// 课名归一化：只抹平「排版差异」，供解析期做跨数据源的临时索引。
  ///
  /// 三个约束，改之前先想清楚：
  /// - **只换圆括号，不碰方括号**。`【英】` 是双语课的语义标记，教学大纲站点
  ///   里它还有 `[英]` / `（英）` / `(英)` 三种同义写法，但那是不同课程条目，
  ///   不是同一门课的排版差异。显示层的「全角括号转半角」同样只换圆括号
  ///   （见 `scheduleCardText`），两处口径保持一致。
  /// - **罗马数字要折叠**。教务对同一门课在不同数据源里可能一处写 `（Ⅰ）`、
  ///   另一处写 `(I)`；`_scheduleKey` 靠这个函数分组，不折叠就会把同一门课
  ///   拆成两组，三源合并不上、明细列表里的课程号也查不到。
  /// - **不落盘**。这里的结果只当内存里的 map key，`normalizeCourseName`
  ///   （models 那份）才是配色偏好与课程类别目录的存档格式，两者不要合并。
  String _normalizeCourseName(String name) {
    var normalized = _normalizeWhitespace(
      name.replaceAll('（', '(').replaceAll('）', ')').replaceAll('\u00a0', ' '),
    );
    for (final entry in _romanNumeralAliases.entries) {
      normalized = normalized.replaceAll(entry.key, entry.value);
    }

    const aliases = {'思想道德与法制': '思想道德与法治'};

    return aliases[normalized] ?? normalized;
  }

  /// Unicode 罗马数字 → 拉丁字母。教务两种写法都在用，语义相同。
  ///
  /// key 全是 U+2160–U+217F 区段的独立字符，**不是**拉丁字母 `I`/`X`，所以
  /// `MIX`、`VISUAL C++` 这类正常英文课名不会被误折叠。
  static const Map<String, String> _romanNumeralAliases = {
    'Ⅰ': 'I',
    'Ⅱ': 'II',
    'Ⅲ': 'III',
    'Ⅳ': 'IV',
    'Ⅴ': 'V',
    'Ⅵ': 'VI',
    'Ⅶ': 'VII',
    'Ⅷ': 'VIII',
    'Ⅸ': 'IX',
    'Ⅹ': 'X',
    'ⅰ': 'I',
    'ⅱ': 'II',
    'ⅲ': 'III',
    'ⅳ': 'IV',
    'ⅴ': 'V',
    'ⅵ': 'VI',
    'ⅶ': 'VII',
    'ⅷ': 'VIII',
    'ⅸ': 'IX',
    'ⅹ': 'X',
  };

  String? _extractCetLevel(String examName) {
    final upperName = examName.toUpperCase();
    if (upperName.contains('CET4')) {
      return 'CET4';
    }
    if (upperName.contains('CET6')) {
      return 'CET6';
    }
    return null;
  }
}

class _CourseListInfo {
  const _CourseListInfo({this.courseCode = '', this.credit = ''});

  final String courseCode;
  final String credit;
}

class _KbScheduleItem {
  const _KbScheduleItem({
    required this.name,
    this.groupName = '',
    required this.day,
    required this.bigSection,
    required this.weeks,
    required this.classroom,
    required this.teacher,
  });

  final String name;
  final String groupName;
  final String day;
  final String bigSection;
  final String weeks;
  final String classroom;
  final String teacher;

  /// 课表上实际展示的课程名：带分组（分班）时拼成“体育（Ⅳ）-足球2”。
  String get displayName =>
      NjustJwcService.composeCourseTitle(name: name, groupName: groupName);
}

enum _PortalType { undergraduate, graduate }

/// 一份现成登录态到底是谁的。
///
/// [unknown] 表示读不出 CAS 身份（未登录、接口异常），与「确定是别人」必须
/// 区分：前者只拒绝复用，后者要顺手把代理侧会话整个丢掉。
enum _SessionOwnership { currentAccount, otherAccount, unknown }

/// 登录页里没有表单、CAS 却表示这个会话已经登录过。
///
/// 不是错误，而是「可以免密继续」的信号；带上 CAS 里的身份，由上层决定是直接
/// 换票，还是先复位代理侧会话再重来。
class _IdsAlreadyAuthenticated implements Exception {
  const _IdsAlreadyAuthenticated(this.username);

  final String username;

  @override
  String toString() => '_IdsAlreadyAuthenticated($username)';
}

class _IdsAuthContext {
  const _IdsAuthContext({
    required this.username,
    required this.session,
    required this.execution,
    required this.passwordSalt,
    required this.captchaImageBytes,
  });

  final String username;
  final NjustSession session;
  final String execution;
  final String passwordSalt;
  final Uint8List? captchaImageBytes;
}

/// 登录遇到「单处登录提示」后，等待用户决定是否踢出其他会话。
class _PendingSingleSession {
  const _PendingSingleSession({
    required this.form,
    required this.accountType,
    required this.username,
  });

  /// 可提交的 continue 表单；null 表示页面结构变化，只能引导用户去关闭设置。
  final IdsSingleSessionForm? form;
  final _PortalType accountType;
  final String username;
}

/// 会话已失效：服务端把业务请求踢回了登录页（或本地会话已被清空）。
///
/// 静默重登所需的凭据（用户未手动退出登录时才可用）。
class SilentReloginCredentials {
  const SilentReloginCredentials({
    required this.username,
    required this.password,
    required this.isGraduateAccount,
  });

  final String username;
  final String password;
  final bool isGraduateAccount;
}
