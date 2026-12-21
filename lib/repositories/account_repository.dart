import 'dart:convert';

import 'repository.dart';
import '../models/account_type.dart';
import '../models/ehall2_personal_data.dart';
import '../models/ecard_card_balance.dart';
import '../models/saved_account.dart';
import 'package:flutter/foundation.dart';
import '../services/account_vault.dart';
import '../services/account_vault_store.dart';
import '../services/credential_obfuscation.dart';
import '../services/demo_data.dart';
import '../services/demo_session.dart';
import '../services/ecard_energy_service.dart';
import '../services/ids_single_session.dart';
import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';
import '../services/session_persistence.dart';

abstract class AccountRepository extends Repository {
  Uint8List? get loginCaptchaImageBytes;
  bool get savedIsGraduateAccount;
  String? get savedPassword;
  String? get savedUsername;
  String? get lastError;
  bool get isLoggedIn;
  bool get isDemoSession => false;
  bool get isLoading;
  bool get hasSavedCredentials;

  /// 可用于「静默续期」的学号。
  ///
  /// 优先用保存的凭据；没有密码时退回 [lastLoginStudentId]——扫码登录拿不到
  /// 密码，但学号与会话 Cookie 都落盘了，凭 `CASTGC` 仍能静默换票。
  /// 返回 null 表示本地连学号都没有，只能请用户重新登录。
  String? get resumableUsername;

  /// 能否在不打扰用户的情况下续上登录态。
  ///
  /// 三种来源任一成立即可：保存的账号密码、当前已登录、本地还有一张可复用的
  /// 会话。**不能只看 [hasSavedCredentials]**：扫码登录永远没有密码，旧逻辑
  /// 因此把它们当成"未登录"，点一下刷新就被要求重新扫码。
  bool get canResumeSession;

  /// 为指定 `service` 签发一张一次性的 CAS service ticket。
  ///
  /// 供账号中心建号使用：学籍认证服务是独立的下游系统，必须拿它专用的票据，
  /// 不能复用登录教务时那张（票据一次性，且只对签发它的 service 有效）。
  ///
  /// 默认实现返回 null，表示当前实现不具备 CAS 会话；具备会话的实现覆写它。
  /// 返回 null 时调用方按「本次不建号」处理，不影响用户继续使用课表。
  Future<String?> issueServiceTicket(String service) async => null;

  /// 上次登录失败是否因为「本地会话失效且没有保存密码」。
  ///
  /// 静默续期失败时，空密码的账密登录必然失败，此时应提示「登录状态已失效」
  /// 而不是「账号或密码错误」；网络等其它失败保持原始文案。默认 false，
  /// 让只实现部分接口的测试假仓库无需跟随改动。
  bool get lastFailureNeedsRelogin => false;

  bool get needsLoginCaptcha;
  bool get isGraduateAccount;
  Future<void> restore();
  void invalidateSession(String? error);

  /// 静默重登成功后把账号恢复为“已登录”，避免界面仍停留在登录页。
  void markSessionRestored();

  /// 登录时遇到 IDS「单处登录提示」，等待用户选择继续登录或先去关闭设置。
  bool get needsSingleSessionDecision;

  /// 当前保留的提示页是否带有可提交的 continue 表单。
  ///
  /// 页面结构变化、找不到 continue 表单时为 false：此时只能引导用户去
  /// 偏好设置关闭「单处登录」，不展示「继续登录」按钮。
  bool get canContinueSingleSession;

  /// 当前「单处登录提示」页解析出的提示正文与会话列表。
  IdsSingleSessionForm? get singleSessionForm;
  Future<bool> login({
    required String username,
    required String password,
    required bool isGraduateAccount,
    String captcha = '',
    bool persistCredentials = true,
    bool continueSingleSession = false,
  });

  /// 用户确认「继续登录（踢出其他设备）」后，用保留的 continue 表单完成登录。
  Future<bool> continueSingleSessionLogin({
    required String username,
    required String password,
    required bool isGraduateAccount,
    bool persistCredentials = true,
  });

  /// 取消处理「单处登录提示」：丢弃已消费的 execution，允许重新登录。
  void cancelSingleSessionDecision();
  Future<void> logout();

  /// 查询 ehall2「新个人数据」条目（一卡通 / 校园网 / 图书馆 / 邮箱）。
  ///
  /// 只读查询；失败时抛异常，由界面决定是否展示该模块。
  Future<List<Ehall2PersonalDataItem>> fetchEhall2PersonalData({
    bool forceRefresh = false,
  });

  /// 查询校园卡余额（一卡通平台，卡账户余额与电子账户余额之和）。
  ///
  /// 只读查询；失败时抛异常，由界面决定是否展示。
  /// 自动刷新周期为每日一次，[forceRefresh] 为用户主动刷新。
  Future<EcardCardBalance> fetchCampusCardBalance({bool forceRefresh = false});

  /// 上一次成功登录的学号，**不随退出登录清除**。
  ///
  /// [savedUsername] / [savedPassword] 是可用于自动登录的凭据，退出登录时必须清掉；
  /// 而这里只保存学号本身（不含密码、令牌或会话），它承担两件事：
  /// 1. 判断本次登录是否换了账号——避免退出后同一学号重新登录被误判为“换号”，
  ///    进而连带清空课表、备注与校历等本地缓存；
  /// 2. 作为本地数据“按学号分档”的命名空间（备注存档、自定义课程），
  ///    保证不同学号之间互不串用。
  ///
  /// 账号类型（本科 / 研究生）由学号唯一决定（[AccountType.fromStudentId]），
  /// 因此只存学号即可唯一标识一个账号。
  String? get lastLoginStudentId;

  /// 把用户输入的账号规范成用于分档与归属判定的学号。
  ///
  /// 只做去空格：学号本身就是分档与界面回显所需的原始值，
  /// 既不做脱敏也不做哈希，避免破坏身份的可比性。
  static String studentIdOf(String username) => username.trim();

  /// 本机保存过的全部账号，当前账号在前。
  ///
  /// 与 [hasSavedCredentials] 的区别：[hasSavedCredentials] 只表示「当前这个
  /// 账号能不能自动登录」，退出登录就会变 false；这里跨退出登录存活，是
  /// 「切换账号」的数据源。默认空实现，只实现部分接口的测试假仓库无需跟随。
  List<SavedAccount> get savedAccounts => const <SavedAccount>[];

  /// 从本机移除一条账号记录（只删本地凭据，不去学校注销）。
  ///
  /// 不负责退出登录：调用方要先判断被移除的是不是当前账号，再决定是否
  /// 顺带 [logout]。默认空实现。
  Future<void> removeSavedAccount(String studentId) async {}

  /// 登录并同步成功后回填姓名，让账号列表能显示「张三」而不是一串学号。
  ///
  /// 拿不到姓名时传空串即可，列表会退回显示学号。默认空实现。
  Future<void> rememberAccountName(String name) async {}

  Future<void> refreshLoginCaptcha(
    String username, {
    required bool isGraduateAccount,
  });
  Future<void> checkLoginCaptchaRequirement(
    String username, {
    required bool isGraduateAccount,
  });
  void clearPendingLoginCaptcha({bool notify = true});

  /// 登录遇到「单处登录提示」时，是否直接踢出其它会话继续登录。
  ///
  /// 用户勾选后视为「已经表态」：不再弹窗问一次，直接提交 continue。
  bool get forceSingleSessionLogin;

  Future<void> setForceSingleSessionLogin(bool value);

  /// 二维码登录：申请一个待授权的 uuid（链接由调用方拼）。
  Future<String?> startQrLogin();

  /// 轮询二维码状态：0 未扫 / 1 已确认 / 2 已扫描待确认 / 3 已失效。
  Future<int?> pollQrLoginStatus();

  /// 用户确认后完成二维码登录；成功后从 CAS 读回学号并落本地。
  Future<bool> completeQrLoginLogin();

  /// 取消二维码登录，丢弃临时会话。
  void cancelQrLogin();

  /// 本机公网 IP（学校接口，无需登录）；失败返回 null。
  Future<String?> fetchClientIp();

  /// IP 归属地，例如「河北省沧州市 联通」；失败返回 null。
  Future<String?> fetchIpLocation(String ip);

  /// 二维码图片（PNG）；失败返回 null。
  Future<Uint8List?> fetchQrCodeImage(String uuid);
}

class LocalAccountRepository extends AccountRepository {
  @override
  Uint8List? get loginCaptchaImageBytes => _loginCaptchaImageBytes;

  @override
  bool get savedIsGraduateAccount => _savedIsGraduateAccount;

  @override
  String? get savedPassword => _savedPassword;

  @override
  String? get savedUsername => _savedUsername;

  @override
  String? get lastLoginStudentId => _lastLoginStudentId;

  @override
  String? get lastError => _lastError;

  @override
  bool get isLoggedIn => _isLoggedIn;

  @override
  bool get isLoading => _isLoading;

  @override
  bool get needsSingleSessionDecision => _needsSingleSessionDecision;

  @override
  bool get canContinueSingleSession => _canContinueSingleSession;

  @override
  IdsSingleSessionForm? get singleSessionForm => _singleSessionForm;

  @override
  Future<String?> issueServiceTicket(String service) async {
    if (isDemoSession) return null;
    return _service.issueServiceTicket(service);
  }

  LocalAccountRepository(
    this._service,
    this._storage, {
    DemoSession? demoSession,
    DateTime Function()? now,
    EcardEnergyService? ecardService,
  }) : _demoSession = demoSession,
       _now = now ?? DateTime.now,
       _ecardService = ecardService,
       _vault = AccountVaultStore(_storage);
  final NjustJwcService _service;
  final PreferencesService _storage;
  final DemoSession? _demoSession;
  final DateTime Function() _now;
  EcardEnergyService? _ecardService;
  final AccountVaultStore _vault;
  AccountVaultState _vaultState = AccountVaultState.empty;

  EcardEnergyService get _ecard => _ecardService ??= EcardEnergyService(
    sessionPersistence: PreferencesSessionPersistence(_storage),
  );

  @override
  List<SavedAccount> get savedAccounts => _vaultState.sorted;
  int _captchaRequest = 0;
  bool _isLoading = false;
  bool _isLoggedIn = false;
  bool _needsSingleSessionDecision = false;
  bool _canContinueSingleSession = false;
  IdsSingleSessionForm? _singleSessionForm;
  String? _lastError;
  bool _lastFailureNeedsRelogin = false;
  String? _savedUsername;
  String? _savedPassword;
  bool _demoSnapshotTaken = false;
  String? _studentIdBeforeDemo;
  String? _savedUsernameBeforeDemo;
  String? _savedPasswordBeforeDemo;
  bool _savedGraduateBeforeDemo = false;

  @override
  bool get isDemoSession => _demoSession?.active ?? false;

  @override
  bool get lastFailureNeedsRelogin => _lastFailureNeedsRelogin;

  /// 登录遇到「单处登录提示」时直接踢人继续，不再询问。
  bool _forceSingleSessionLogin = false;

  @override
  bool get forceSingleSessionLogin => _forceSingleSessionLogin;

  @override
  Future<void> setForceSingleSessionLogin(bool value) async {
    if (_forceSingleSessionLogin == value) return;
    _forceSingleSessionLogin = value;
    final prefs = await _storage.open();
    await prefs.setBool(_forceSingleSessionKey, value);
    notifyListeners();
  }

  /// 见 [lastLoginStudentId]：退出登录不清，作为本地数据分档的归属标识。
  String? _lastLoginStudentId;
  bool _savedIsGraduateAccount = false;
  Uint8List? _loginCaptchaImageBytes;
  @override
  bool get hasSavedCredentials =>
      (_savedUsername?.isNotEmpty ?? false) &&
      (_savedPassword?.isNotEmpty ?? false);

  @override
  String? get resumableUsername {
    final saved = _savedUsername?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    final last = _lastLoginStudentId?.trim();
    if (last != null && last.isNotEmpty) return last;
    return null;
  }

  @override
  bool get canResumeSession =>
      hasSavedCredentials || _isLoggedIn || _hasPersistedSession;

  /// 本地是否留着一张可复用的会话（[restore] 与登录成功时更新）。
  ///
  /// 只影响「要不要尝试静默续期」，不代表服务端一定还认——真正的判定是那次
  /// 复用请求本身，失败即清除。
  bool _hasPersistedSession = false;

  @override
  bool get needsLoginCaptcha => _loginCaptchaImageBytes != null;
  @override
  bool get isGraduateAccount => _savedIsGraduateAccount;
  @override
  Future<void> restore() async {
    _demoSession?.deactivate();
    _demoSnapshotTaken = false;
    final prefs = await _storage.open();
    // 密码混淆落盘（见 credential_obfuscation.dart）；用户名（学号）保持明文：
    // 它不是机密——同一份存储里 last_login_student_id、student_name、会话
    // Cookie 归属本就是明文学号，单独混淆 saved_username 没有保护意义。
    // 读取兼容上一版曾把用户名混淆过的数据（带 njs1. 前缀则解出）。
    final rawUsername = prefs.getString(_usernameKey);
    final rawPassword = prefs.getString(_passwordKey);
    _savedUsername = deobfuscateCredential(rawUsername)?.trim();
    _savedPassword = deobfuscateCredential(rawPassword);
    final savedUsername = _savedUsername;
    final savedPassword = _savedPassword;
    // 迁移 1：上一版混淆过的用户名重写为明文（规范化去空格一并完成）。
    if (rawUsername != null &&
        rawUsername.isNotEmpty &&
        savedUsername != null &&
        savedUsername.isNotEmpty &&
        rawUsername != savedUsername) {
      await prefs.setString(_usernameKey, savedUsername);
    }
    // 迁移 2：历史明文密码重写为混淆格式。
    if (rawPassword != null &&
        rawPassword.isNotEmpty &&
        !isCredentialObfuscated(rawPassword) &&
        savedPassword != null &&
        savedPassword.isNotEmpty) {
      await prefs.setString(_passwordKey, obfuscateCredential(savedPassword));
    }
    _savedIsGraduateAccount =
        (_savedUsername?.isNotEmpty ?? false) &&
        AccountType.fromStudentId(_savedUsername!) == AccountType.graduate;
    _forceSingleSessionLogin = prefs.getBool(_forceSingleSessionKey) ?? false;
    final storedStudentId = _nonEmpty(prefs.getString(_studentIdKey));
    final legacyIdentity = prefs.getString(_legacyIdentityKey);
    _lastLoginStudentId =
        storedStudentId ??
        _studentIdFromLegacyIdentity(legacyIdentity) ??
        _nonEmpty(_savedUsername);
    // 升级路径：把补出来的学号落盘，并清掉上一个版本的键，之后的归属判定
    // 就有据可依，不会在第一次登录时被误判为换号而清空本地缓存。
    if (_lastLoginStudentId != storedStudentId) {
      await _persistLastLoginStudentId();
    }
    if (legacyIdentity != null) {
      await prefs.remove(_legacyIdentityKey);
    }
    // 本地还留着一张可复用的会话（扫码登录唯一能用来续命的东西）：只读存档，
    // 不发请求。真正的有效性由那次复用请求判定，失败即清除。
    final identity = resumableUsername;
    _hasPersistedSession =
        identity != null && await _service.hasReusableSavedSession(identity);
    await _loadVault();
    notifyListeners();
  }

  /// 读多账号列表，并在首次升级时把旧版的单账号凭据补进去。
  ///
  /// 旧版本只存一份 `saved_username` / `saved_password`；升级后用户打开应用
  /// 应当在账号列表里直接看到自己，而不是一个空列表再加一遍账号。
  Future<void> _loadVault() async {
    final loaded = await _vault.read();
    final username = _savedUsername?.trim() ?? '';
    final shouldSeed =
        loaded.isEmpty &&
        username.isNotEmpty &&
        username != DemoSession.username &&
        (_savedPassword?.isNotEmpty ?? false);
    if (!shouldSeed) {
      _vaultState = loaded;
      return;
    }
    _vaultState = loaded.upsert(
      SavedAccount(
        studentId: username,
        passwordToken: obfuscateCredential(_savedPassword ?? ''),
        isGraduateAccount: _savedIsGraduateAccount,
        savedAt: _now(),
        lastUsedAt: _now(),
      ),
    );
    await _vault.write(_vaultState);
  }

  @override
  Future<void> removeSavedAccount(String studentId) async {
    final next = _vaultState.without(AccountRepository.studentIdOf(studentId));
    if (next.accounts.length == _vaultState.accounts.length) return;
    _vaultState = next;
    await _vault.write(_vaultState);
    notifyListeners();
  }

  @override
  Future<void> rememberAccountName(String name) async {
    final studentId = _lastLoginStudentId?.trim() ?? '';
    if (studentId.isEmpty) return;
    // 教务的 studentName 原文是「姓名（学号）」：账号列表要单独展示学号，
    // 这里只落纯姓名；拿不到姓名（空串 / 未知）时不写入，避免列表出现
    // 「未知」或把学号当姓名存下来。
    final cleanName = savedAccountNameOf(name, studentId);
    if (cleanName.isEmpty) return;
    final next = _vaultState.withName(studentId, cleanName);
    if (identical(next, _vaultState)) return;
    _vaultState = next;
    await _vault.write(_vaultState);
    notifyListeners();
  }

  @override
  void invalidateSession(String? error) {
    if (isDemoSession) return;
    if (error == null) return;
    if (error.contains('会话已失效') || error.contains('当前未登录')) {
      _isLoggedIn = false;
      _lastError = error;
      notifyListeners();
    }
  }

  @override
  void markSessionRestored() {
    if (isDemoSession) return;
    if (_isLoggedIn && _lastError == null) return;
    _isLoggedIn = true;
    _lastError = null;
    notifyListeners();
  }

  static const _usernameKey = 'saved_username';
  static const _passwordKey = 'saved_password';
  static const _accountPortalKey = 'saved_account_portal';

  /// 「遇到单处登录提示时直接踢出其它会话」的开关。
  static const _forceSingleSessionKey = 'force_single_session_login';

  /// 非敏感：仅记录“上一次登录的学号”，退出登录时刻意保留。
  ///
  /// 同时充当本地数据“按学号分档”的命名空间（备注存档、自定义课程）。
  static const _studentIdKey = 'last_login_student_id';

  /// 一卡通 / 校园网 / 图书馆 / 邮箱个人数据的自动刷新周期。
  static const ehall2PersonalDataCacheTtl = Duration(hours: 24);

  static String ehall2PersonalDataCacheKey(String studentId) =>
      'ehall2_personal_data_cache_${studentId.trim()}';

  /// 校园卡余额（一卡通平台）的自动刷新周期：每日一次。
  static const campusCardBalanceCacheTtl = Duration(hours: 24);

  static String campusCardBalanceCacheKey(String studentId) =>
      'campus_card_balance_cache_${studentId.trim()}';

  /// 上一个版本使用过的键（内容为 `学号|账号类型`），仅用于一次性迁移。
  static const _legacyIdentityKey = 'last_login_identity';
  @override
  Future<bool> login({
    required String username,
    required String password,
    required bool isGraduateAccount,
    String captcha = '',
    bool persistCredentials = true,
    bool continueSingleSession = false,
  }) async {
    final normalizedUsername = username.trim();
    if (_isLoading) {
      // 别静默失败：否则界面会把上一次的错误文案当成这一次的结果来显示。
      _lastError = '正在登录，请稍候';
      return false;
    }
    ++_captchaRequest;
    _isLoading = true;
    _lastError = null;
    _needsSingleSessionDecision = false;
    _canContinueSingleSession = false;
    _singleSessionForm = null;
    notifyListeners();

    try {
      if (normalizedUsername == DemoSession.username &&
          password == DemoSession.password &&
          !continueSingleSession) {
        return _applyDemoLogin();
      }
      return await _loginFlow(
        username: normalizedUsername,
        password: password,
        captcha: captcha,
        isGraduateAccount: isGraduateAccount,
        persistCredentials: persistCredentials,
        continueSingleSession: continueSingleSession,
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 一次登录尝试。
  ///
  /// 「继续登录（踢出其它会话）」失败时会主动退回账密重登一次，而不是把
  /// 「单处登录状态已失效」这种内部状态抛给用户——用户已经明确表态要继续，
  /// 该由应用把这次登录走完。
  Future<bool> _loginFlow({
    required String username,
    required String password,
    required String captcha,
    required bool isGraduateAccount,
    required bool persistCredentials,
    required bool continueSingleSession,
  }) async {
    _leaveDemoForRealLogin();
    _lastFailureNeedsRelogin = false;
    try {
      final ok = await _service.login(
        username: username,
        password: password,
        captcha: captcha,
        isGraduateAccount: isGraduateAccount,
        continueSingleSession: continueSingleSession,
      );
      if (!ok) {
        if (continueSingleSession && password.isNotEmpty) {
          return await _loginFlow(
            username: username,
            password: password,
            captcha: captcha,
            isGraduateAccount: isGraduateAccount,
            persistCredentials: persistCredentials,
            continueSingleSession: false,
          );
        }
        _isLoggedIn = false;
        _lastError = '登录失败，请检查账号和密码';
        // 静默续期传空密码走账密兜底，必然失败；这个原因要传给上层换成
        // 「登录状态已失效」，网络异常等其它失败仍保留原始文案。
        _lastFailureNeedsRelogin = password.isEmpty && !continueSingleSession;
        return false;
      }
      return await _applyLoginSuccess(
        username: username,
        password: password,
        isGraduateAccount: isGraduateAccount,
        persistCredentials: persistCredentials,
      );
    } on IdsSingleSessionRequiredException catch (error) {
      final form = error.form;
      // 用户勾了「强制登录账号」：已经表态要踢掉其它会话，不再弹窗问一次。
      if (_forceSingleSessionLogin && form != null) {
        try {
          final continued = await _service.login(
            username: username,
            password: password,
            captcha: captcha,
            isGraduateAccount: isGraduateAccount,
            continueSingleSession: true,
          );
          if (continued) {
            return await _applyLoginSuccess(
              username: username,
              password: password,
              isGraduateAccount: isGraduateAccount,
              persistCredentials: persistCredentials,
            );
          }
        } catch (_) {
          // 自动继续没成功：落到下面的决策卡片，让用户手动处理。
        }
      }
      // 不自动踢人：把「单处登录提示」状态交给登录页，由用户选择
      // 「去关闭设置」或「继续登录（踢出其他设备）」。
      _isLoggedIn = false;
      _needsSingleSessionDecision = true;
      _canContinueSingleSession = form != null;
      _singleSessionForm = form;
      _loginCaptchaImageBytes = null;
      _lastError = null;
      return false;
    } catch (error) {
      // 已确认「继续登录」但临时上下文失效：用账密完整重登一次。
      if (continueSingleSession && password.isNotEmpty) {
        return await _loginFlow(
          username: username,
          password: password,
          captcha: captcha,
          isGraduateAccount: isGraduateAccount,
          persistCredentials: persistCredentials,
          continueSingleSession: false,
        );
      }
      _isLoggedIn = false;
      _needsSingleSessionDecision = false;
      _canContinueSingleSession = false;
      _singleSessionForm = null;
      _loginCaptchaImageBytes = _service.pendingCaptchaImageBytes;
      _lastError = error.toString().replaceFirst('Exception: ', '');
      return false;
    }
  }

  Future<bool> _applyLoginSuccess({
    required String username,
    required String password,
    required bool isGraduateAccount,
    required bool persistCredentials,
  }) async {
    _demoSession?.deactivate();
    _clearDemoSnapshot();
    _isLoggedIn = true;
    _needsSingleSessionDecision = false;
    _canContinueSingleSession = false;
    _singleSessionForm = null;
    _savedUsername = username;
    _savedPassword = password;
    _savedIsGraduateAccount = isGraduateAccount;
    _loginCaptchaImageBytes = null;
    // 刚登录成功，服务端一定认这张会话：扫码用户下次冷启动就靠它续期。
    _hasPersistedSession = true;
    // 无论是否保存密码，都记下这次的学号（不含密码）：它既是下次登录判断是否
    // 换号的依据，也是本地数据按学号分档的命名空间。
    _lastLoginStudentId = AccountRepository.studentIdOf(username);
    await _persistLastLoginStudentId();
    if (persistCredentials) {
      await _saveCredentials(
        username: username,
        password: password,
        isGraduateAccount: isGraduateAccount,
      );
    }
    await _recordVaultLogin(
      studentId: _lastLoginStudentId,
      password: persistCredentials ? password : '',
      isGraduateAccount: isGraduateAccount,
    );
    return true;
  }

  /// 登录成功后更新多账号列表：有记录就更新并标为当前，没有就补一条。
  ///
  /// 扫码登录同样登记（密码留空），这样列表里能看到「是谁」，也能看出它不能
  /// 一键切回——比让它凭空消失更符合预期。演示账号不登记。
  Future<void> _recordVaultLogin({
    required String? studentId,
    required String password,
    required bool isGraduateAccount,
  }) async {
    final id = studentId?.trim() ?? '';
    if (id.isEmpty || id == DemoSession.username) return;
    final existing = _vaultState.find(id);
    if (existing == null) {
      _vaultState = _vaultState.upsert(
        SavedAccount(
          studentId: id,
          passwordToken: obfuscateCredential(password),
          isGraduateAccount: isGraduateAccount,
          savedAt: _now(),
          lastUsedAt: _now(),
        ),
      );
      await _vault.write(_vaultState);
      return;
    }
    // 已有记录：刷新密码（用户可能改过）与最近使用时间，并标为当前。
    if (password.isNotEmpty) {
      _vaultState = _vaultState.upsert(
        existing.copyWith(
          passwordToken: obfuscateCredential(password),
          lastUsedAt: _now(),
        ),
      );
      await _vault.write(_vaultState);
      return;
    }
    if (_vaultState.activeStudentId != id) {
      _vaultState = _vaultState.withActive(id);
      await _vault.write(_vaultState);
    }
  }

  @override
  Future<bool> continueSingleSessionLogin({
    required String username,
    required String password,
    required bool isGraduateAccount,
    bool persistCredentials = true,
  }) {
    return login(
      username: username,
      password: password,
      isGraduateAccount: isGraduateAccount,
      persistCredentials: persistCredentials,
      continueSingleSession: true,
    );
  }

  @override
  Future<Uint8List?> fetchQrCodeImage(String uuid) =>
      _service.fetchQrCodeImage(uuid);

  @override
  Future<String?> fetchClientIp() => _service.fetchClientIp();

  @override
  Future<String?> fetchIpLocation(String ip) => _service.fetchIpLocation(ip);

  @override
  Future<String?> startQrLogin() => _service.requestQrLoginToken();

  @override
  Future<int?> pollQrLoginStatus() => _service.pollQrLoginStatus();

  @override
  void cancelQrLogin() => _service.clearQrLogin();

  @override
  Future<bool> completeQrLoginLogin() async {
    if (_isLoading) return false;
    _isLoading = true;
    _lastError = null;
    _needsSingleSessionDecision = false;
    _canContinueSingleSession = false;
    _singleSessionForm = null;
    notifyListeners();
    try {
      final ok = await _service.completeQrLoginLogin();
      if (!ok) {
        _lastError = '二维码登录未完成，请重试';
        return false;
      }
      // 学号在 service 的扫码流程里已经取回并写回会话；直接复用，避免再发一次
      // 一次性 ticket 的 CAS 校验把已登录用户误判成「未能获取学号」。
      final username =
          _service.activeUsername ?? await _service.fetchCasUsername();
      if (username == null || username.isEmpty) {
        _lastError = '登录已建立但未能获取学号，请改用账号密码登录';
        return false;
      }
      return await _applyLoginSuccess(
        username: username,
        // 扫码登录不产生密码，绝不写空密码到凭据里。
        password: '',
        isGraduateAccount:
            AccountType.fromStudentId(username) == AccountType.graduate,
        persistCredentials: false,
      );
    } catch (error) {
      _lastError = error.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void cancelSingleSessionDecision() {
    _service.cancelSingleSessionDecision();
    _needsSingleSessionDecision = false;
    _canContinueSingleSession = false;
    _singleSessionForm = null;
    notifyListeners();
  }

  /// 退出登录：只清除与本账号身份强相关的敏感数据。
  ///
  /// 清掉：内存中的登录态、账号密码与账号类型、持久化会话 Cookie。
  /// 保留：课程备注、自定义课程、课表/学期（校历）/成绩/考试缓存、设置与图片
  /// 缓存——它们都不含凭据，重新登录同一学号后应原样可用；其中 [_studentIdKey]
  /// 也刻意保留：它既是区分“同一学号重登”与“真的换了账号”的依据，
  /// 也是按学号分档读取备注与自定义课程的命名空间。
  @override
  Future<void> logout() async {
    if (isDemoSession) {
      ++_captchaRequest;
      _isLoggedIn = false;
      _isLoading = false;
      _lastError = null;
      _needsSingleSessionDecision = false;
      _canContinueSingleSession = false;
      _singleSessionForm = null;
      _loginCaptchaImageBytes = null;
      _service.clearSession();
      _ecardService?.resetToken();
      _demoSession?.deactivate();
      _restoreDemoSnapshot();
      notifyListeners();
      return;
    }
    ++_captchaRequest;
    _isLoggedIn = false;
    _isLoading = false;
    _lastError = null;
    _needsSingleSessionDecision = false;
    _canContinueSingleSession = false;
    _singleSessionForm = null;
    // 凭据（学号 / 密码 / 账号类型）必须清除，避免退出后还能自动登录。
    _savedUsername = null;
    _savedPassword = null;
    _savedIsGraduateAccount = false;
    _loginCaptchaImageBytes = null;
    // 清掉会话 Cookie，防止退出后旧会话仍被复用。
    _hasPersistedSession = false;
    _service.clearSession();
    _ecardService?.resetToken();

    final prefs = await _storage.open();
    await prefs.remove(_usernameKey);
    await prefs.remove(_passwordKey);
    await prefs.remove(_accountPortalKey);
    final studentId = _lastLoginStudentId;
    if (studentId != null && studentId.isNotEmpty) {
      await prefs.remove(ehall2PersonalDataCacheKey(studentId));
      await prefs.remove(campusCardBalanceCacheKey(studentId));
    }
    // 注意：不要移除 _studentIdKey、也不要在内存中清空 _lastLoginStudentId，
    // 否则既会丢失数据分档，又会让下次登录同一学号被当成换号而清空本地缓存。
    //
    // 账号列表里的记录**保留**，只清掉「当前」标记：这与网易云音乐、Chrome
    // 这类产品的口径一致——退出登录不等于把账号从本机删掉，要删得单独点
    // 「从本机移除」。
    if (_vaultState.activeStudentId != null) {
      _vaultState = _vaultState.withActive(null);
      await _vault.write(_vaultState);
    }
    notifyListeners();
  }

  @override
  Future<List<Ehall2PersonalDataItem>> fetchEhall2PersonalData({
    bool forceRefresh = false,
  }) async {
    if (isDemoSession) return DemoData.personalData;
    final studentId = _lastLoginStudentId?.trim() ?? '';
    final prefs = await _storage.open();
    final cache = studentId.isEmpty
        ? null
        : _readEhall2PersonalDataCache(prefs, studentId);
    if (!forceRefresh &&
        cache != null &&
        _now().difference(cache.cachedAt) < ehall2PersonalDataCacheTtl) {
      return cache.items;
    }
    try {
      final items = await _service.fetchEhall2PersonalData();
      if (studentId.isNotEmpty && items.isNotEmpty) {
        await prefs.setString(
          ehall2PersonalDataCacheKey(studentId),
          jsonEncode({
            'cachedAt': _now().toIso8601String(),
            'items': [for (final item in items) item.toJson()],
          }),
        );
      }
      return items;
    } catch (_) {
      // 网络或学校接口暂时失败时，宁可继续展示上一份数据，也不把四个格子
      // 突然改成「暂无数据」。
      if (cache != null) return cache.items;
      rethrow;
    }
  }

  @override
  Future<EcardCardBalance> fetchCampusCardBalance({
    bool forceRefresh = false,
  }) async {
    if (isDemoSession) {
      return const EcardCardBalance(
        cardAccountCents: 6000,
        electronicAccountCents: 2640,
      );
    }
    final studentId = _lastLoginStudentId?.trim() ?? '';
    final prefs = await _storage.open();
    final cache = studentId.isEmpty
        ? null
        : _readCampusCardBalanceCache(prefs, studentId);
    if (!forceRefresh &&
        cache != null &&
        _now().difference(cache.cachedAt) < campusCardBalanceCacheTtl) {
      return cache.balance;
    }
    try {
      final balance = await _loadCampusCardBalance();
      if (studentId.isNotEmpty) {
        await prefs.setString(
          campusCardBalanceCacheKey(studentId),
          jsonEncode({
            'cachedAt': _now().toIso8601String(),
            'cardAccountCents': balance.cardAccountCents,
            'electronicAccountCents': balance.electronicAccountCents,
          }),
        );
      }
      return balance;
    } catch (_) {
      // 网络或学校接口暂时失败时，继续展示上一份余额，不立刻变成「暂无数据」。
      if (cache != null) return cache.balance;
      rethrow;
    }
  }

  Future<EcardCardBalance> _loadCampusCardBalance() async {
    final ecard = _ecard;
    final hadToken = ecard.hasToken;
    try {
      return await ecard.loadCampusCardBalance();
    } on DormEnergyException {
      // 票据可能被本应用的电费页换新而顶掉；服务已清掉旧票据，最多重换一次。
      if (hadToken && !ecard.hasToken) {
        return ecard.loadCampusCardBalance();
      }
      rethrow;
    }
  }

  _CampusCardBalanceCache? _readCampusCardBalanceCache(
    PreferencesService prefs,
    String studentId,
  ) {
    final raw = prefs.getString(campusCardBalanceCacheKey(studentId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final payload = jsonDecode(raw);
      if (payload is! Map) return null;
      final cachedAt = DateTime.tryParse(payload['cachedAt']?.toString() ?? '');
      final cardAccountCents = payload['cardAccountCents'];
      final electronicAccountCents = payload['electronicAccountCents'];
      if (cachedAt == null ||
          cardAccountCents is! num ||
          electronicAccountCents is! num) {
        return null;
      }
      return _CampusCardBalanceCache(
        cachedAt: cachedAt,
        balance: EcardCardBalance(
          cardAccountCents: cardAccountCents.toInt(),
          electronicAccountCents: electronicAccountCents.toInt(),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  _Ehall2PersonalDataCache? _readEhall2PersonalDataCache(
    PreferencesService prefs,
    String studentId,
  ) {
    final raw = prefs.getString(ehall2PersonalDataCacheKey(studentId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final payload = jsonDecode(raw);
      if (payload is! Map) return null;
      final cachedAt = DateTime.tryParse(payload['cachedAt']?.toString() ?? '');
      final rawItems = payload['items'];
      if (cachedAt == null || rawItems is! List) return null;
      final items = [
        for (final item in rawItems)
          if (item is Map) Ehall2PersonalDataItem.fromDetailJson(item),
      ].where((item) => item.wid.isNotEmpty).toList(growable: false);
      if (items.isEmpty) return null;
      return _Ehall2PersonalDataCache(cachedAt: cachedAt, items: items);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> refreshLoginCaptcha(
    String username, {
    required bool isGraduateAccount,
  }) async {
    final normalizedUsername = username.trim();
    if (normalizedUsername == DemoSession.username) return;
    if (normalizedUsername.isEmpty || _isLoading) return;

    _isLoading = true;
    _lastError = null;
    notifyListeners();

    try {
      await _service.refreshIdsCaptcha(
        normalizedUsername,
        isGraduateAccount: isGraduateAccount,
      );
      _loginCaptchaImageBytes = _service.pendingCaptchaImageBytes;
    } catch (error) {
      _loginCaptchaImageBytes = _service.pendingCaptchaImageBytes;
      _lastError = error.toString().replaceFirst('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  Future<void> checkLoginCaptchaRequirement(
    String username, {
    required bool isGraduateAccount,
  }) async {
    final request = ++_captchaRequest;
    final normalizedUsername = username.trim();
    if (normalizedUsername.isEmpty || _isLoading) return;
    if (normalizedUsername == DemoSession.username) {
      _loginCaptchaImageBytes = null;
      notifyListeners();
      return;
    }
    try {
      final bytes = await _service.checkIdsCaptchaRequirement(
        normalizedUsername,
        isGraduateAccount: isGraduateAccount,
      );
      if (isDisposed || request != _captchaRequest) return;
      _loginCaptchaImageBytes = bytes;
      notifyListeners();
    } on IdsSingleSessionRequiredException catch (error) {
      // 输入学号后的验证码探测也可能拿到「单处登录提示」页（CAS 卡在待
      // 确认流程时，GET 登录页只会返回该页）。与登录路径一致地进入待决定
      // 状态，让登录页直接弹出选择弹窗，而不是只显示一行错误文字。
      if (isDisposed || request != _captchaRequest) return;
      _loginCaptchaImageBytes = null;
      _needsSingleSessionDecision = true;
      _canContinueSingleSession = error.form != null;
      _singleSessionForm = error.form;
      _lastError = null;
      notifyListeners();
    } catch (error) {
      if (isDisposed || request != _captchaRequest) return;
      _loginCaptchaImageBytes = null;
      _lastError = error.toString().replaceFirst('Exception: ', '');
      notifyListeners();
    }
  }

  @override
  void clearPendingLoginCaptcha({bool notify = true}) {
    ++_captchaRequest;
    _loginCaptchaImageBytes = null;
    _service.clearPendingIdsAuth();
    // 认证上下文一清，那张 continue 表单也就作废了：这里同步收起决策卡片，
    // 否则卡片还在、点「继续登录」只会得到「状态已失效」。
    _needsSingleSessionDecision = false;
    _canContinueSingleSession = false;
    _singleSessionForm = null;
    if (notify) {
      notifyListeners();
    }
  }

  bool _applyDemoLogin() {
    final demo = _demoSession;
    if (demo == null) {
      _isLoggedIn = false;
      _lastError = '本地演示模式不可用';
      return false;
    }
    if (!_demoSnapshotTaken) {
      _studentIdBeforeDemo = _lastLoginStudentId;
      _savedUsernameBeforeDemo = _savedUsername;
      _savedPasswordBeforeDemo = _savedPassword;
      _savedGraduateBeforeDemo = _savedIsGraduateAccount;
      _demoSnapshotTaken = true;
    }
    demo.activate();
    _isLoggedIn = true;
    _lastError = null;
    _needsSingleSessionDecision = false;
    _canContinueSingleSession = false;
    _singleSessionForm = null;
    _loginCaptchaImageBytes = null;
    _savedUsername = DemoSession.username;
    _savedPassword = DemoSession.password;
    _savedIsGraduateAccount = false;
    _lastLoginStudentId = DemoSession.studentId;
    return true;
  }

  void _leaveDemoForRealLogin() {
    if (!isDemoSession) return;
    _demoSession?.deactivate();
    _restoreDemoSnapshot();
  }

  void _restoreDemoSnapshot() {
    if (!_demoSnapshotTaken) return;
    _lastLoginStudentId = _studentIdBeforeDemo;
    _savedUsername = _savedUsernameBeforeDemo;
    _savedPassword = _savedPasswordBeforeDemo;
    _savedIsGraduateAccount = _savedGraduateBeforeDemo;
    _clearDemoSnapshot();
  }

  void _clearDemoSnapshot() {
    _demoSnapshotTaken = false;
    _studentIdBeforeDemo = null;
    _savedUsernameBeforeDemo = null;
    _savedPasswordBeforeDemo = null;
    _savedGraduateBeforeDemo = false;
  }

  /// 持久化“上一次登录的学号”。
  ///
  /// 仅由登录成功与启动迁移调用；[logout] 刻意不调用它，以便退出后仍能定位到
  /// 该学号的数据分档，并由同一学号重新登录时复用缓存。
  Future<void> _persistLastLoginStudentId() async {
    final studentId = _lastLoginStudentId;
    final prefs = await _storage.open();
    if (studentId == null || studentId.isEmpty) {
      await prefs.remove(_studentIdKey);
    } else {
      await prefs.setString(_studentIdKey, studentId);
    }
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// 旧键内容为 `学号|账号类型`，这里只取学号部分。
  static String? _studentIdFromLegacyIdentity(String? raw) {
    final value = _nonEmpty(raw);
    if (value == null) return null;
    final separator = value.indexOf('|');
    return _nonEmpty(separator < 0 ? value : value.substring(0, separator));
  }

  Future<void> _saveCredentials({
    required String username,
    required String password,
    required bool isGraduateAccount,
  }) async {
    final prefs = await _storage.open();
    // 用户名（学号）明文保存：非机密（同文件多处明文可见），保持明文便于
    // 排查与旧版本兼容；仅密码混淆，避免明文出现在 shared_preferences 里。
    await prefs.setString(_usernameKey, username);
    await prefs.setString(_passwordKey, obfuscateCredential(password));
    await prefs.setString(
      _accountPortalKey,
      isGraduateAccount ? 'graduate' : 'undergraduate',
    );
  }
}

class _Ehall2PersonalDataCache {
  const _Ehall2PersonalDataCache({required this.cachedAt, required this.items});

  final DateTime cachedAt;
  final List<Ehall2PersonalDataItem> items;
}

class _CampusCardBalanceCache {
  const _CampusCardBalanceCache({
    required this.cachedAt,
    required this.balance,
  });

  final DateTime cachedAt;
  final EcardCardBalance balance;
}
