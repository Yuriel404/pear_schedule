import 'dart:async';
import '../models/account_type.dart';
import '../models/saved_account.dart';
import '../models/student_id.dart';
import '../repositories/scores_repository.dart';
import '../repositories/schedule_repository.dart';
import '../models/score_entry.dart';
import 'dart:typed_data';
import 'view_model.dart';
import '../models/ehall2_personal_data.dart';
import '../models/ecard_card_balance.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';
import '../services/ids_login_failure_hint.dart';
import '../services/ids_single_session.dart';
import '../services/demo_session.dart';
import '../services/njust_jwc_service.dart';
import '../services/web_proxy_failure_hint.dart';
import 'session_actions.dart';

class LoginViewModel extends ViewModel {
  final ScoresRepository _scores;
  final ScheduleRepository _schedule;
  LoginViewModel(
    this._account,
    this._schedule,
    this._scores,
    this._settings,
    this._session,
  ) : super([_session, _account, _schedule, _scores, _settings]);
  final AccountRepository _account;
  final SettingsRepository _settings;
  final SessionActions _session;
  bool isGraduateStudent(String username) =>
      AccountType.fromStudentId(username) == AccountType.graduate;
  Future<void> checkLoginCaptchaRequirement(String username) =>
      _account.checkLoginCaptchaRequirement(
        username,
        isGraduateAccount: isGraduateStudent(username),
      );
  void Function({bool notify}) get clearPendingLoginCaptcha =>
      _account.clearPendingLoginCaptcha;
  bool get hasSavedCredentials => _account.hasSavedCredentials;

  /// 能否静默续期（含扫码登录：只有学号 + 会话，没有密码）。
  bool get canResumeSession => _account.canResumeSession;
  String get themeMode => _settings.themeMode;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  bool get isDemoSession => _account.isDemoSession;
  Future<bool> loginAndSync({
    required String username,
    required String password,
    String captcha = '',
    bool persistCredentials = true,
  }) {
    cancelInputChecks();
    // 登录过一次后可能需要重新判断验证码，清掉记忆以便下次再查。
    _checkedUsername = null;
    return _session.loginAndSync(
      username: username,
      password: password,
      captcha: captcha,
      persistCredentials: persistCredentials,
      // 用户点「登录」是主动操作：登录后的首次拉取立即发起，不加错峰延时。
      jitter: false,
    );
  }

  Uint8List? get loginCaptchaImageBytes => _account.loginCaptchaImageBytes;
  Future<void> Function() get logout => _session.logout;

  /// 查询 ehall2「新个人数据」条目（一卡通 / 校园网 / 图书馆 / 邮箱）。
  /// 只读查询；失败抛异常，由界面静默隐藏该模块。
  Future<List<Ehall2PersonalDataItem>> fetchEhall2PersonalData({
    bool forceRefresh = false,
  }) => _account.fetchEhall2PersonalData(forceRefresh: forceRefresh);

  /// 查询校园卡余额（一卡通平台，卡账户余额与电子账户余额之和）。
  /// 自动刷新周期为每日一次；[forceRefresh] 为用户主动刷新。
  Future<EcardCardBalance> fetchCampusCardBalance({
    bool forceRefresh = false,
  }) => _account.fetchCampusCardBalance(forceRefresh: forceRefresh);
  bool get needsLoginCaptcha => _account.needsLoginCaptcha;
  Future<void> refreshLoginCaptcha(String username) =>
      _account.refreshLoginCaptcha(
        username,
        isGraduateAccount: isGraduateStudent(username),
      );

  /// 个人页的「刷新」按钮：用户主动操作，立即发起、不加错峰延时。
  Future<void> Function() get resync =>
      () => _session.resync(userInitiated: true);
  bool get savedIsGraduateAccount => _account.savedIsGraduateAccount;
  String? get savedPassword => _account.savedPassword;
  String? get savedUsername => _account.savedUsername;

  /// 本机保存过的账号（当前账号置顶，其余按最近使用倒序）。
  List<SavedAccount> get savedAccounts => _account.savedAccounts;

  /// 当前登录态对应的学号；退出登录后为空，但 [savedAccounts] 里的记录仍在。
  String? get activeStudentId =>
      _account.isLoggedIn ? _account.lastLoginStudentId : null;

  Future<bool> Function(String studentId) get switchAccount =>
      _session.switchAccount;
  Future<void> Function(String studentId) get removeSavedAccount =>
      _account.removeSavedAccount;

  /// 正在从本机保存的账号切换到另一个账号。
  bool get switchingAccount => _session.switchingAccount;

  /// 正在登录的目标学号；未登录且登录链正在跑时才有值。
  ///
  /// 账号列表页用它把「已经点了登录」与「停在列表上」区分开：列表仍在，
  /// 但顶部的进度状态要指出在登录哪个账号。已登录后账号页改为资料面板，
  /// 不再需要这个值。
  String? get signingInStudentId =>
      isLoading && !isLoggedIn ? _account.resumableUsername : null;

  List<ScoreEntry> get scores => _scores.scores;
  Future<void> Function(String) get selectSemester => _session.selectSemester;
  String? get semesterName => _schedule.semesterName;
  List<String> get semesterNames => _schedule.semesterNames;
  String? get studentName => _schedule.studentName;
  Future<void> Function() get toggleTheme => _settings.toggleTheme;
  bool get isLoading =>
      _account.isLoading || _session.running || _session.switchingAccount;
  String? get lastError => _session.error ?? _account.lastError;

  /// 登录遇到 IDS「单处登录提示」，需要用户选择继续登录或先去关闭设置。
  bool get needsSingleSessionDecision => _account.needsSingleSessionDecision;

  /// 当前保留的提示页是否带有可提交的 continue 表单。
  bool get canContinueSingleSession => _account.canContinueSingleSession;

  /// 当前提示页解析出的正文与活跃会话列表。
  IdsSingleSessionForm? get singleSessionForm => _account.singleSessionForm;

  /// 用户确认「继续登录（踢出其他设备）」：用保留的 continue 表单完成，
  /// 不再重新走账密/验证码，成功后照常同步课表。
  Future<bool> continueSingleSessionLogin({
    required String username,
    required String password,
    String captcha = '',
    bool persistCredentials = true,
  }) {
    cancelInputChecks();
    _checkedUsername = null;
    return _session.loginAndSync(
      username: username,
      password: password,
      captcha: captcha,
      persistCredentials: password.isEmpty ? false : persistCredentials,
      continueSingleSession: true,
      jitter: false,
    );
  }

  /// 取消处理「单处登录提示」：丢弃已消费的 execution，允许重新登录。
  void cancelSingleSessionDecision() {
    _account.cancelSingleSessionDecision();
  }

  /// 勾选后，遇到「单处登录提示」直接踢出其它会话继续登录，不再弹窗询问。
  bool get forceSingleSessionLogin => _account.forceSingleSessionLogin;

  /// 申请二维码登录的 uuid（链接由界面拼）。
  Future<String?> startQrLogin() => _account.startQrLogin();

  /// 二维码授权链接：用户在手机上打开、点「确认登录」。
  String qrLoginLink(String uuid) => NjustJwcService.qrLoginLink(uuid);

  /// 本机公网 IP 与归属地：只用于免密登录的安全提醒，失败不影响登录。
  Future<String?> fetchClientIp() => _account.fetchClientIp();

  Future<String?> fetchIpLocation(String ip) => _account.fetchIpLocation(ip);

  final Map<String, Future<String?>> _ipLocationFutures = {};

  /// 单处登录会话的 IP 属地：同一个 IP 只查一次，失败/超时返回 null。
  ///
  /// 只把表格里解析出的 IP 传给归属地接口；界面从不显示完整地址，查不到
  /// 属地时由卡片退回显示脱敏 IP。查询在后台进行，不阻塞弹窗的任何按钮。
  Future<String?> ipLocationOf(String ip) => _ipLocationFutures.putIfAbsent(
    ip,
    () => isIpAddressLike(ip)
        ? fetchIpLocation(
            ip,
          ).timeout(const Duration(seconds: 4), onTimeout: () => null)
        : Future<String?>.value(null),
  );

  /// 二维码图片（PNG），用于生成可分享的登录卡片。
  Future<Uint8List?> fetchQrCodeImage(String uuid) =>
      _account.fetchQrCodeImage(uuid);

  /// 轮询二维码状态：0 未扫 / 1 已确认 / 2 已扫描待确认 / 3 已失效。
  Future<int?> pollQrLoginStatus() => _account.pollQrLoginStatus();

  /// 用户确认后完成二维码登录并同步课表。
  Future<bool> loginWithQrCode() => _session.loginWithQrCode();

  /// 取消二维码登录，丢弃临时会话。
  void cancelQrLogin() => _account.cancelQrLogin();

  Future<void> setForceSingleSessionLogin(bool value) =>
      _account.setForceSingleSessionLogin(value);

  /// 登录错误是否疑似「账号密码错误 / 账户未激活」，用于在错误文字下方
  /// 追加 IDS 账户状态与「单浏览器登录」偏好的排查提醒（纯本地判断）。
  bool get showIdsLoginFailureHint => IdsLoginFailureHint.matches(lastError);

  /// 当前错误属于哪一类「网页代理失败」（不属于则为
  /// [WebProxyFailureKind.none]）。
  ///
  /// 用于在错误文字下方追加反馈引导：这类故障的原因在服务端（代理出口被学校
  /// 屏蔽、代理不可达、学校页面改版），用户在应用内怎么操作都不会好，
  /// 所以要明确告知并给一个反馈入口。
  WebProxyFailureKind get webProxyFailureKind =>
      WebProxyFailureHint.classify(lastError);

  Timer? _captchaDebounce;
  String? _checkedUsername;
  StudentIdStatus _studentIdStatus = StudentIdStatus.empty;

  /// 学号是否“可能不完整”（有输入但未达到学校规定的位数）。
  ///
  /// 用于界面提示：此阶段不会向学校发起任何请求。
  bool get isStudentIdIncomplete =>
      _studentIdStatus == StudentIdStatus.incomplete;

  void loginInputChanged(String username) {
    cancelInputChecks();
    final trimmed = username.trim();
    // 先更新提示状态，登录进行中也让界面保持一致。
    final previousStatus = _studentIdStatus;
    if (trimmed == DemoSession.username) {
      _studentIdStatus = StudentIdStatus.complete;
      _checkedUsername = trimmed;
      _account.clearPendingLoginCaptcha();
      notifyListeners();
      return;
    }
    _applyStudentIdStatus(trimmed);
    if (isLoading) return;

    if (_studentIdStatus == StudentIdStatus.empty) {
      _checkedUsername = null;
      _account.clearPendingLoginCaptcha();
      return;
    }
    if (_studentIdStatus != StudentIdStatus.complete) return;
    // 刚敲满规定位数：立刻查询，不等停手。
    if (previousStatus != StudentIdStatus.complete) {
      checkLoginCaptchaIfComplete(trimmed);
      return;
    }
    // 已经完整后又编辑（如改错一位）：短暂防抖后查询，避免逐字符连发。
    _captchaDebounce = Timer(const Duration(milliseconds: 600), () {
      checkLoginCaptchaIfComplete(trimmed);
    });
  }

  /// 立即查询「是否需要验证码」（带去重）。
  ///
  /// 学号敲满规定位数、或输入框失去焦点时调用；未达位数时不发请求。
  void checkLoginCaptchaIfComplete(String username) {
    cancelInputChecks();
    if (isLoading) return;
    final trimmed = username.trim();
    if (StudentId.status(trimmed) != StudentIdStatus.complete) return;
    // 同一个学号只查一次：既省请求，也避免验证码框反复重建。
    if (_checkedUsername == trimmed) return;
    _checkedUsername = trimmed;
    // 查询结果自己决定验证码是否显示，这里不预先清除，避免闪烁。
    _account.checkLoginCaptchaRequirement(
      trimmed,
      isGraduateAccount: isGraduateStudent(trimmed),
    );
  }

  /// 只在状态跨档时刷新界面，避免每次按键都重建整张卡片。
  void _applyStudentIdStatus(String username) {
    final status = StudentId.status(username);
    if (status == _studentIdStatus) return;
    _studentIdStatus = status;
    notifyListeners();
  }

  void cancelInputChecks() {
    _captchaDebounce?.cancel();
    _captchaDebounce = null;
  }

  @override
  void dispose() {
    cancelInputChecks();
    super.dispose();
  }
}
