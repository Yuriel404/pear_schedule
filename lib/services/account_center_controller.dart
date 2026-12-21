import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/user_center_claims.dart';
import 'account_center_endpoints.dart';
import 'account_center_feature.dart';
import 'credential_obfuscation.dart';
import 'pkce_state_storage.dart';
import 'preferences_service.dart';
import 'share_service_base.dart';
import 'user_center_oauth.dart';
import 'verify_account_service.dart';

/// 票据来源：给定 `service`，返回该 service 专用的 CAS service ticket。
///
/// 返回 null 表示当前会话换不出票据（未登录、会话失效、或学校未放行该
/// service）。实现方不得缓存票据：每张票据一次性。
typedef ServiceTicketProvider = Future<String?> Function(String service);

/// 进入生态应用前的准备状态。
///
/// 只有三件事影响能否免密进入：有没有官方令牌、有没有独立密码、有没有绑定
/// 微信或 QQ。档案未就绪时不做判断，交给调用方直接放行。
enum EcosystemReadiness {
  /// 已持有用户中心令牌，直接放行。
  ready,

  /// 没有令牌，但已有独立密码或社交绑定：走一次授权即可。
  needsUserCenterLogin,

  /// 既没有独立密码也没有社交绑定：必须先设密码，否则授权后仍然免密不了。
  needsSetPassword,

  /// 档案还没就绪，无法判断。
  unknown,
}

/// 账号中心与学籍档案的状态中枢。
///
/// 负责三件事，彼此独立：
/// 1. 用学校一次性票据调用学籍认证服务完成静默建号 / 归口，并持有本服务会话；
/// 2. 用 PKCE 走用户中心授权，换回官方令牌并解析学籍属性；
/// 3. 在站内设置账号中心独立密码。
///
/// 三者都不经过学校代理服务：`verify.njust.store` 与 `auth2.njust.store` 一律
/// 由浏览器 / 客户端直连。
class AccountCenterController extends ChangeNotifier {
  AccountCenterController({
    required PreferencesService preferences,
    VerifyAccountService? verify,
    UserCenterOAuth? oauth,
    ServiceTicketProvider? issueServiceTicket,
  }) : _preferences = preferences,
       _verify = verify ?? VerifyAccountService(),
       _oauth = oauth,
       _issueServiceTicket = issueServiceTicket {
    ShareServiceEndpoints.accessTokenProvider = kAccountCenterEnabled
        ? _shareAccessToken
        : null;
  }

  static const String verifyTokenKey = 'account_center.verify_token';
  static const String verifyExpiresAtKey = 'account_center.verify_expires_at';
  static const String accessTokenKey = 'account_center.access_token';
  static const String refreshTokenKey = 'account_center.refresh_token';
  static const String profileCacheKey = 'account_center.profile_cache';
  static const String pendingStateKey = 'account_center.pkce_state';
  static const String pendingVerifierKey = 'account_center.pkce_verifier';

  /// 用户中心应用（Casdoor 控制台「梨课程」应用）的 Client ID。
  ///
  /// 取的是 Casdoor 应用编辑页 OIDC/OAuth 标签里的「Client ID」，不是应用名；
  /// 该应用已登记回调 `https://course.njust.store/` 与 `likecheng://oauth/account`，
  /// 授权类型为 Authorization Code 与 Refresh Token。客户端是 PKCE 公共客户端，
  /// 不持有也不发送 Client Secret。
  static const String defaultClientId = 'c42fd7e2a1dca9af833a';

  /// 建号这张票据向学校系统申请的 `service`。
  ///
  /// 不能填学籍认证服务自己的地址：学校系统只为校内已登记的业务地址签发与核销
  /// 票据，`verify.njust.store` 不在其列，填了连票都换不出来。这里沿用客户端
  /// `fetchCasUsername` 一直在用的网上办事大厅地址，该值已确认能正常换票与核销。
  ///
  /// 同一个字符串既用于申请票据，也随 `campus-login` 提交给服务端核销，服务端
  /// 的 `cas.allowed_hosts` 包含 `ehall2.njust.edu.cn`。
  static const String campusService = 'https://ehall2.njust.edu.cn/login';

  final PreferencesService _preferences;
  final VerifyAccountService _verify;
  final ServiceTicketProvider? _issueServiceTicket;
  UserCenterOAuth? _oauth;

  VerifyProfile? _profile;
  UserCenterClaims? _claims;
  String? _verifyToken;
  DateTime? _verifyExpiresAt;
  String? _accessToken;
  String? _refreshToken;
  String? _lastError;
  bool _busy = false;
  bool _restored = false;

  /// 授权回来的账号没绑定学籍，等界面取走并引导补认证。
  bool _pendingStudentVerification = false;

  VerifyProfile? get profile => _profile;
  UserCenterClaims? get claims => _claims;
  String? get lastError => _lastError;
  bool get isBusy => _busy;
  bool get isRestored => _restored;

  /// 是否已持有学籍认证服务会话。
  bool get hasVerifySession => (_verifyToken ?? '').isNotEmpty;

  /// verify 会话是否已过期或即将过期（提前 30 秒视为过期）。
  ///
  /// 服务端没返回可解析的 `expiresAt` 时按「未知」处理，继续依赖 401 兜底续期。
  bool get _verifySessionExpiring {
    final expiresAt = _verifyExpiresAt;
    if (expiresAt == null) return false;
    return !expiresAt.isAfter(
      DateTime.now().toUtc().add(const Duration(seconds: 30)),
    );
  }

  /// 解析 `campus-login` 返回的 `expiresAt`：兼容 ISO 8601 与秒/毫秒时间戳。
  static DateTime? _parseVerifyExpiresAt(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return null;
    final epoch = int.tryParse(text);
    if (epoch != null) {
      // 明显小于秒级时间戳（如相对秒数），按未知格式处理。
      if (epoch < 1000000000) return null;
      return DateTime.fromMillisecondsSinceEpoch(
        epoch < 100000000000 ? epoch * 1000 : epoch,
        isUtc: true,
      );
    }
    return DateTime.tryParse(text)?.toUtc();
  }

  /// 是否已持有用户中心官方令牌。
  bool get hasUserCenterToken => (_accessToken ?? '').isNotEmpty;

  /// 当前账号中心 access_token；未登录时为 null。
  String? get accessToken => _accessToken;

  /// 给分享服务提供 access_token；令牌接近过期或缺失时尝试静默刷新。
  Future<String?> _shareAccessToken() async {
    if (!kAccountCenterEnabled) return null;
    await restore();
    var token = _accessToken ?? '';
    final expiresAt = _claims?.expiresAt;
    final expiring =
        expiresAt != null &&
        expiresAt.isBefore(
          DateTime.now().toUtc().add(const Duration(seconds: 30)),
        );
    if ((token.isEmpty || expiring) && (_refreshToken ?? '').isNotEmpty) {
      try {
        await refreshUserCenterToken();
        token = _accessToken ?? '';
      } catch (_) {
        // 刷新失败保留旧令牌/空令牌，由服务端返回登录失效提示。
      }
    }
    return token.isEmpty ? null : token;
  }

  /// 用户中心账号已登录，但令牌声明里还没有学籍绑定。
  bool get needsStudentVerification =>
      _claims != null && !_claims!.isVerifiedStudent;

  /// 是否需要先引导设置密码或绑定微信 / QQ，才能免密进入第三方应用。
  ///
  /// 已持有官方令牌时无需破冰；档案未就绪时也不提示，避免在登录尚未完成时
  /// 弹出一个没有依据的对话框。
  bool get needsIceBreaking {
    if (hasUserCenterToken) return false;
    final profile = _profile;
    if (profile == null) return false;
    return !profile.canUseUserCenterLogin;
  }

  /// 进入生态应用前的准备状态。判断口径与 [needsIceBreaking] 一致，只是把
  /// 「需要授权」与「需要设密」分开，便于界面决定弹哪一个。
  EcosystemReadiness get ecosystemReadiness {
    if (hasUserCenterToken) return EcosystemReadiness.ready;
    final profile = _profile;
    if (profile == null) return EcosystemReadiness.unknown;
    return profile.canUseUserCenterLogin
        ? EcosystemReadiness.needsUserCenterLogin
        : EcosystemReadiness.needsSetPassword;
  }

  /// 记录授权回调带回的错误（例如用户在用户中心点了取消）。
  void recordAuthorizationError(String? error) {
    if (error == null || error.isEmpty) return;
    _setError(error == 'access_denied' ? '已取消授权' : '账号中心授权失败（$error）');
  }

  /// 取走一次「需要补学籍认证」的提示标记。
  ///
  /// 授权回调发生在应用启动阶段，那时还没有可用的界面，所以这里只置标记，
  /// 由界面在下一帧取走并弹一次；取走后即清空，不会重复弹。
  bool takeStudentVerificationGuide() {
    if (!_pendingStudentVerification) return false;
    _pendingStudentVerification = false;
    return true;
  }

  void _setBusy(bool value) {
    if (_busy == value) return;
    _busy = value;
    notifyListeners();
  }

  void _setError(String? message) {
    _lastError = message;
    notifyListeners();
  }

  /// 从本地恢复会话与档案缓存。可重复调用，只会真正执行一次。
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final prefs = await _preferences.open();
    _verifyToken = deobfuscateCredential(prefs.getString(verifyTokenKey));
    _verifyExpiresAt = _parseVerifyExpiresAt(
      prefs.getString(verifyExpiresAtKey),
    );
    _accessToken = deobfuscateCredential(prefs.getString(accessTokenKey));
    _refreshToken = deobfuscateCredential(prefs.getString(refreshTokenKey));

    final cachedProfile = prefs.getString(profileCacheKey);
    if (cachedProfile != null && cachedProfile.isNotEmpty) {
      try {
        final decoded = jsonDecode(cachedProfile);
        if (decoded is Map) {
          _profile = VerifyProfile.fromData(decoded.cast<String, dynamic>());
        }
      } on FormatException {
        _profile = null;
      }
    }

    final token = _accessToken;
    if (token != null && token.isNotEmpty) {
      _claims = decodeUserCenterClaims(token);
    }
    notifyListeners();
  }

  /// 用当前学校登录态手动绑定一次学籍。
  ///
  /// 登录成功后的自动建号可能因网络或上游临时故障失败，之后学校会话仍在，
  /// 但不会再触发自动流程。设置页的账号中心卡片通过这里重新换票并调用
  /// `campus-login`，让用户不必退出重登。已绑定学校认证的档案只刷新，不重签。
  Future<bool> bindCampusIdentity() async {
    if (_busy) return false;
    final issueTicket = _issueServiceTicket;
    if (issueTicket == null) {
      _setError('请先完成校园身份登录，再绑定学籍');
      return false;
    }
    _setError(null);
    return signInWithCampusSession(issueTicket: issueTicket);
  }

  /// 清掉本地 verify 会话令牌与过期时间（不动档案缓存）。
  Future<void> _clearVerifySession() async {
    _verifyToken = null;
    _verifyExpiresAt = null;
    final prefs = await _preferences.open();
    await prefs.remove(verifyTokenKey);
    await prefs.remove(verifyExpiresAtKey);
  }

  /// verify 会话过期或被服务端判失效时，用学校会话重新换票并重建 verify 会话。
  ///
  /// 没有学校换票能力、或票据换不出来时，保留原有提示让用户走正常登录。
  Future<bool> _renewVerifySession() async {
    final issueTicket = _issueServiceTicket;
    if (issueTicket == null) {
      _setError('请先完成校园身份登录');
      return false;
    }
    await _clearVerifySession();
    String? ticket;
    try {
      ticket = await issueTicket(campusService);
    } catch (_) {
      ticket = null;
    }
    if (ticket == null || ticket.isEmpty) {
      _setError('暂时无法建立账号中心档案');
      return false;
    }
    return signInWithTicket(ticket: ticket, service: campusService);
  }

  /// 用当前 CAS 会话为学籍认证服务单独签一张票据，然后建号。
  ///
  /// [issueTicket] 由调用方注入：它接收 `service`，返回该 service 专用的
  /// 一次性票据。票据由本机现有会话现场换出，不复用登录教务的那一张，也不把
  /// 会话 Cookie（`CASTGC`）交给任何下游系统。
  ///
  /// 已绑定学校认证且持有有效会话时只刷新档案，不重复建号。待补认证档案
  /// （`pending`）和邮箱已验但学校认证未绑定的档案仍会走一次 `campus-login`。
  Future<bool> signInWithCampusSession({
    required ServiceTicketProvider issueTicket,
  }) async {
    await restore();
    final current = _profile;
    final alreadyBound =
        hasVerifySession &&
        !_verifySessionExpiring &&
        current != null &&
        !current.pending &&
        current.studentId.isNotEmpty &&
        current.schoolBound;
    if (alreadyBound) {
      await refreshProfile();
      // 服务端判定旧会话失效时 refreshProfile 会清掉本地令牌；此时继续用本次
      // 学校票据重新换一张，不能因为缓存档案还在就当作刷新成功。
      if (hasVerifySession && !_verifySessionExpiring) return true;
    }

    _setBusy(true);
    String? ticket;
    try {
      ticket = await issueTicket(campusService);
    } catch (_) {
      ticket = null;
    } finally {
      _setBusy(false);
    }
    if (ticket == null || ticket.isEmpty) {
      // 会话里换不出票据：可能是学校未对该 service 放行，也可能是会话已失效。
      // 两种情况都不该打扰用户，只记下原因供账号卡片显示。
      _setError('暂时无法建立账号中心档案');
      return false;
    }
    return signInWithTicket(ticket: ticket, service: campusService);
  }

  /// 用学校一次性票据完成静默建号，并拉取档案。
  ///
  /// 失败不抛异常，只记录 [lastError]：这是登录后的增强步骤，失败不应阻断用户
  /// 进入课表主界面。
  Future<bool> signInWithTicket({
    required String ticket,
    required String service,
    String? deviceId,
    String? platform,
  }) async {
    if (ticket.isEmpty || service.isEmpty) return false;
    _setBusy(true);
    try {
      // 待补认证会话存在时，用本地令牌让服务端把该账号绑定到票据学号；
      // 否则把用户中心官方令牌交给服务端识别当前账号（用于绑定或合并）。
      final pendingToken =
          _profile?.pending == true && hasVerifySession ? _verifyToken : null;
      final userCenterToken = pendingToken == null ? _accessToken : null;
      final result = await _verify.campusLogin(
        ticket: ticket,
        service: service,
        deviceId: deviceId,
        platform: platform,
        bearerToken: pendingToken,
        userCenterToken: userCenterToken,
      );
      _verifyToken = result.token;
      _verifyExpiresAt = _parseVerifyExpiresAt(result.expiresAt);
      final prefs = await _preferences.open();
      await prefs.setString(verifyTokenKey, obfuscateCredential(result.token));
      if (result.expiresAt.trim().isEmpty) {
        await prefs.remove(verifyExpiresAtKey);
      } else {
        await prefs.setString(verifyExpiresAtKey, result.expiresAt.trim());
      }
      // 学校登录前可能先用用户中心账号走过一次 OAuth。如果那个账号还没绑定
      // 学籍，它和本次票据建出的账号不是同一个；继续保留旧令牌会让界面一直
      // 停留在“待补认证”，甚至把旧账号身份带进生态应用。同一学号且已核验的
      // 用户中心令牌可以保留，其余一律清掉，等本次登录后重新授权。
      final currentClaims = _claims;
      final sameVerifiedAccount =
          currentClaims?.isVerifiedStudent == true &&
          currentClaims!.studentId == result.studentId;
      if (!sameVerifiedAccount) {
        _accessToken = null;
        _refreshToken = null;
        _claims = null;
        _pendingStudentVerification = false;
        await prefs.remove(accessTokenKey);
        await prefs.remove(refreshTokenKey);
      }
      await refreshProfile();
      _setError(null);
      return true;
    } on VerifyApiException catch (error) {
      _setError(error.message);
      return false;
    } catch (error) {
      _setError('学籍认证服务暂时不可用');
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// 重新拉取档案并写入缓存。失败时保留上一次的缓存值。
  Future<VerifyProfile?> refreshProfile() async {
    final token = _verifyToken;
    if (token == null || token.isEmpty) return _profile;
    try {
      final profile = await _verify.fetchProfile(token);
      _profile = profile;
      final prefs = await _preferences.open();
      await prefs.setString(
        profileCacheKey,
        jsonEncode(_profileToJson(profile)),
      );
      notifyListeners();
      return profile;
    } on VerifyApiException catch (error) {
      if (error.isUnauthenticated) {
        // 会话失效：清掉本地令牌与过期时间，等下一次登录或调用方重新换票。
        await _clearVerifySession();
      }
      _setError(error.message);
      return _profile;
    } catch (_) {
      return _profile;
    }
  }

  Map<String, dynamic> _profileToJson(VerifyProfile profile) =>
      <String, dynamic>{
        'pending': profile.pending,
        'student': <String, dynamic>{
          'studentId': profile.studentId,
          'email': profile.email,
          'role': profile.role,
        },
        'account': <String, dynamic>{
          'nickname': profile.nickname,
          'avatarUrl': profile.avatarUrl,
          'hasCustomPassword': profile.hasCustomPassword,
        },
        'bindings': <String, dynamic>{
          'schoolBound': profile.schoolBound,
          'emailBound': profile.emailBound,
          'wechatBound': profile.wechatBound,
          'qqBound': profile.qqBound,
        },
      };

  UserCenterOAuth _requireOAuth({String clientId = defaultClientId}) {
    return _oauth ??= UserCenterOAuth(clientId: clientId);
  }

  /// 发起用户中心授权：生成 PKCE 与 state，暂存后返回授权地址。
  ///
  /// 调用方必须以顶层跳转方式打开返回值，不得使用 iframe 或后台 fetch。
  Future<Uri> beginUserCenterLogin({
    Uri? redirectUri,
    String clientId = defaultClientId,
  }) async {
    final target = redirectUri ?? AccountCenterEndpoints.redirectUri;
    final oauth = _requireOAuth(clientId: clientId);
    final pkce = oauth.createPkcePair();
    final state = oauth.createState();
    await writePkceState(pendingStateKey, state);
    await writePkceState(pendingVerifierKey, pkce.verifier);
    return oauth.buildAuthorizeUrl(
      redirectUri: target,
      state: state,
      pkce: pkce,
    );
  }

  /// 处理授权回调：校验 state、换票、解析学籍属性并持久化。
  Future<UserCenterClaims?> completeUserCenterLogin({
    required String code,
    required String state,
    Uri? redirectUri,
    String clientId = defaultClientId,
  }) async {
    final expectedState = await readPkceState(pendingStateKey);
    final verifier = await readPkceState(pendingVerifierKey);
    if (expectedState == null || verifier == null) {
      _setError('授权信息已失效，请重新登录');
      return null;
    }
    if (state.isEmpty || state != expectedState) {
      _setError('授权状态校验未通过，请重新登录');
      return null;
    }

    _setBusy(true);
    try {
      final oauth = _requireOAuth(clientId: clientId);
      final token = await oauth.exchangeCode(
        code: code,
        redirectUri: redirectUri ?? AccountCenterEndpoints.redirectUri,
        codeVerifier: verifier,
      );
      _accessToken = token.accessToken;
      _refreshToken = token.refreshToken;
      final prefs = await _preferences.open();
      await prefs.setString(
        accessTokenKey,
        obfuscateCredential(token.accessToken),
      );
      final refresh = token.refreshToken;
      if (refresh != null && refresh.isNotEmpty) {
        await prefs.setString(refreshTokenKey, obfuscateCredential(refresh));
      }
      await removePkceState(pendingStateKey);
      await removePkceState(pendingVerifierKey);

      _claims = decodeUserCenterClaims(token.claimSource);
      _setError(null);
      // 能登录用户中心但不带学籍：这类账号进得了生态应用，却拿不到学生身份。
      // 只置标记，界面就绪后引导一次。
      _pendingStudentVerification =
          _claims != null && !_claims!.isVerifiedStudent;
      return _claims;
    } on UserCenterAuthException catch (error) {
      _setError(error.message);
      return null;
    } catch (_) {
      _setError('账号中心暂时不可用，请稍后重试');
      return null;
    } finally {
      _setBusy(false);
      notifyListeners();
    }
  }

  /// 用已保存的 `refresh_token` 重新读取用户中心声明，检查学籍绑定是否完成。
  ///
  /// 补认证在 `verify.njust.store` 完成，用户中心侧的用户属性随之更新，但本机
  /// 旧令牌里的 `tag` 与 `properties.student_id` 不会自己变化。这里刷新一次令牌，
  /// 让绑定结果立即反映到当前会话。刷新失败保持静默，由界面决定是否提示。
  Future<bool> refreshPendingStudentVerification() async {
    if (_claims?.isVerifiedStudent == true) return true;
    if ((_refreshToken ?? '').isEmpty) return false;
    final claims = await refreshUserCenterToken();
    return claims?.isVerifiedStudent ?? false;
  }

  /// 用已保存的 `refresh_token` 静默续期用户中心令牌。
  ///
  /// 冷启动后访问第三方应用时调用。失败不抛异常：续期失败等价于「这一次拿不
  /// 到官方令牌」，由调用方退回完整授权流程。
  Future<UserCenterClaims?> refreshUserCenterToken({
    String clientId = defaultClientId,
  }) async {
    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) return null;
    try {
      final token = await _requireOAuth(clientId: clientId).refresh(refresh);
      _accessToken = token.accessToken;
      final prefs = await _preferences.open();
      await prefs.setString(
        accessTokenKey,
        obfuscateCredential(token.accessToken),
      );
      final nextRefresh = token.refreshToken;
      if (nextRefresh != null && nextRefresh.isNotEmpty) {
        _refreshToken = nextRefresh;
        await prefs.setString(
          refreshTokenKey,
          obfuscateCredential(nextRefresh),
        );
      }
      _claims = decodeUserCenterClaims(token.claimSource);
      return _claims;
    } on UserCenterAuthException {
      // 续期凭据已失效：清掉本地令牌，等用户下一次主动授权。
      _accessToken = null;
      _refreshToken = null;
      final prefs = await _preferences.open();
      await prefs.remove(accessTokenKey);
      await prefs.remove(refreshTokenKey);
      return null;
    } catch (_) {
      return null;
    } finally {
      notifyListeners();
    }
  }

  /// 在站内设置账号中心独立密码。
  ///
  /// 成功后本地立即把 `hasCustomPassword` 置为 true，不再等下一次档案拉取。
  Future<bool> setPassword({
    required String password,
    required String confirmPassword,
  }) async {
    final validation = validatePasswordInput(
      password: password,
      confirmPassword: confirmPassword,
      studentId: _profile?.studentId ?? '',
    );
    if (validation != null) {
      _setError(validation);
      return false;
    }

    _setBusy(true);
    try {
      if (!hasVerifySession || _verifySessionExpiring) {
        final renewed = await _renewVerifySession();
        if (!renewed) return false;
      }
      try {
        await _verify.setPassword(
          token: _verifyToken!,
          password: password,
          confirmPassword: confirmPassword,
        );
      } on VerifyApiException catch (error) {
        if (!error.isUnauthenticated) rethrow;
        // verify 会话可能在服务端已失效（过期或被清理），用学校票据重换一张
        // 后重试一次；仍失败则按普通错误展示。
        final renewed = await _renewVerifySession();
        if (!renewed) return false;
        await _verify.setPassword(
          token: _verifyToken!,
          password: password,
          confirmPassword: confirmPassword,
        );
      }
      final current = _profile;
      if (current != null) {
        _profile = VerifyProfile(
          studentId: current.studentId,
          email: current.email,
          role: current.role,
          nickname: current.nickname,
          avatarUrl: current.avatarUrl,
          hasCustomPassword: true,
          schoolBound: current.schoolBound,
          emailBound: current.emailBound,
          wechatBound: current.wechatBound,
          qqBound: current.qqBound,
          pending: current.pending,
        );
        final prefs = await _preferences.open();
        await prefs.setString(
          profileCacheKey,
          jsonEncode(_profileToJson(_profile!)),
        );
      }
      _setError(null);
      return true;
    } on VerifyApiException catch (error) {
      _setError(error.message);
      return false;
    } catch (_) {
      _setError('设置密码失败，请稍后重试');
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// 退出时清空本地令牌与档案缓存。
  Future<void> clear() async {
    _verifyToken = null;
    _verifyExpiresAt = null;
    _accessToken = null;
    _refreshToken = null;
    _profile = null;
    _claims = null;
    _lastError = null;
    _pendingStudentVerification = false;
    final prefs = await _preferences.open();
    await prefs.remove(verifyTokenKey);
    await prefs.remove(verifyExpiresAtKey);
    await prefs.remove(accessTokenKey);
    await prefs.remove(refreshTokenKey);
    await prefs.remove(profileCacheKey);
    await removePkceState(pendingStateKey);
    await removePkceState(pendingVerifierKey);
    notifyListeners();
  }
}

/// 校验设密表单。返回 null 表示通过，否则返回给用户看的原因。
///
/// 规则与服务端保持一致：8 到 72 位、不含空白、同时包含字母与数字、不能与学号
/// 相同。本地先校验只是省一次往返，服务端仍会再判一次。
String? validatePasswordInput({
  required String password,
  required String confirmPassword,
  required String studentId,
}) {
  if (password.isEmpty) return '请输入新密码';
  if (password.length < 8) return '密码至少 8 位';
  if (password.length > 72) return '密码最多 72 位';
  if (password.contains(RegExp(r'\s'))) return '密码不能包含空白字符';
  final hasLetter = RegExp(r'[A-Za-z]').hasMatch(password);
  final hasDigit = RegExp(r'[0-9]').hasMatch(password);
  if (!hasLetter || !hasDigit) return '密码需同时包含字母与数字';
  if (studentId.isNotEmpty && password == studentId) {
    return '密码不能与学号相同';
  }
  if (password != confirmPassword) return '两次输入的密码不一致';
  return null;
}
