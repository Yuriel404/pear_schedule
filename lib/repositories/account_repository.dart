import 'repository.dart';
import '../models/account_type.dart';
import 'package:flutter/foundation.dart';
import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';

abstract class AccountRepository extends Repository {
  Uint8List? get loginCaptchaImageBytes;
  bool get savedIsGraduateAccount;
  String? get savedPassword;
  String? get savedUsername;
  String? get lastError;
  bool get isLoggedIn;
  bool get isLoading;
  bool get hasSavedCredentials;
  bool get needsLoginCaptcha;
  bool get isGraduateAccount;
  Future<void> restore();
  void invalidateSession(String? error);
  Future<bool> login({
    required String username,
    required String password,
    required bool isGraduateAccount,
    String captcha = '',
    bool persistCredentials = true,
  });
  Future<void> logout();
  Future<void> refreshLoginCaptcha(
    String username, {
    required bool isGraduateAccount,
  });
  Future<void> checkLoginCaptchaRequirement(
    String username, {
    required bool isGraduateAccount,
  });
  void clearPendingLoginCaptcha({bool notify = true});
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
  String? get lastError => _lastError;

  @override
  bool get isLoggedIn => _isLoggedIn;

  @override
  bool get isLoading => _isLoading;

  LocalAccountRepository(this._service, this._storage);
  final NjustJwcService _service;
  final PreferencesService _storage;
  int _captchaRequest = 0;
  bool _isLoading = false;
  bool _isLoggedIn = false;
  String? _lastError;
  String? _savedUsername;
  String? _savedPassword;
  bool _savedIsGraduateAccount = false;
  Uint8List? _loginCaptchaImageBytes;
  @override
  bool get hasSavedCredentials =>
      (_savedUsername?.isNotEmpty ?? false) &&
      (_savedPassword?.isNotEmpty ?? false);
  @override
  bool get needsLoginCaptcha => _loginCaptchaImageBytes != null;
  @override
  bool get isGraduateAccount => _savedIsGraduateAccount;
  @override
  Future<void> restore() async {
    final prefs = await _storage.open();
    _savedUsername = prefs.getString(_usernameKey)?.trim();
    _savedPassword = prefs.getString(_passwordKey);
    _savedIsGraduateAccount =
        (_savedUsername?.isNotEmpty ?? false) &&
        AccountType.fromStudentId(_savedUsername!) == AccountType.graduate;
    notifyListeners();
  }

  @override
  void invalidateSession(String? error) {
    if (error == null) return;
    if (error.contains('会话已失效') || error.contains('当前未登录')) {
      _isLoggedIn = false;
      _lastError = error;
      notifyListeners();
    }
  }

  static const _usernameKey = 'saved_username';
  static const _passwordKey = 'saved_password';
  static const _accountPortalKey = 'saved_account_portal';
  @override
  Future<bool> login({
    required String username,
    required String password,
    required bool isGraduateAccount,
    String captcha = '',
    bool persistCredentials = true,
  }) async {
    final normalizedUsername = username.trim();
    if (_isLoading) return false;
    ++_captchaRequest;
    _isLoading = true;
    _lastError = null;
    notifyListeners();

    try {
      final ok = await _service.login(
        username: normalizedUsername,
        password: password,
        captcha: captcha,
        isGraduateAccount: isGraduateAccount,
      );
      if (!ok) {
        _isLoggedIn = false;
        _lastError = '登录失败，请检查账号和密码';
        return false;
      }

      _isLoggedIn = true;
      _savedUsername = normalizedUsername;
      _savedPassword = password;
      _savedIsGraduateAccount = isGraduateAccount;
      _loginCaptchaImageBytes = null;
      if (persistCredentials) {
        await _saveCredentials(
          username: normalizedUsername,
          password: password,
          isGraduateAccount: isGraduateAccount,
        );
      }
      return true;
    } catch (error) {
      _isLoggedIn = false;
      _loginCaptchaImageBytes = _service.pendingCaptchaImageBytes;
      _lastError = error.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  Future<void> logout() async {
    ++_captchaRequest;
    _isLoggedIn = false;
    _isLoading = false;
    _lastError = null;
    _savedUsername = null;
    _savedPassword = null;
    _savedIsGraduateAccount = false;
    _loginCaptchaImageBytes = null;
    _service.clearSession();

    final prefs = await _storage.open();
    await prefs.remove(_usernameKey);
    await prefs.remove(_passwordKey);
    await prefs.remove(_accountPortalKey);
    notifyListeners();
  }

  @override
  Future<void> refreshLoginCaptcha(
    String username, {
    required bool isGraduateAccount,
  }) async {
    final normalizedUsername = username.trim();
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
    if (username.trim().isEmpty || _isLoading) return;
    try {
      final bytes = await _service.checkIdsCaptchaRequirement(
        username.trim(),
        isGraduateAccount: isGraduateAccount,
      );
      if (isDisposed || request != _captchaRequest) return;
      _loginCaptchaImageBytes = bytes;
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
    if (notify) {
      notifyListeners();
    }
  }

  Future<void> _saveCredentials({
    required String username,
    required String password,
    required bool isGraduateAccount,
  }) async {
    final prefs = await _storage.open();
    await prefs.setString(_usernameKey, username);
    await prefs.setString(_passwordKey, password);
    await prefs.setString(
      _accountPortalKey,
      isGraduateAccount ? 'graduate' : 'undergraduate',
    );
  }
}
