import 'dart:async';
import '../models/account_type.dart';
import '../repositories/scores_repository.dart';
import '../repositories/schedule_repository.dart';
import '../models/score_entry.dart';
import 'dart:typed_data';
import 'view_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';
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
  bool get isDarkTheme => _settings.isDarkTheme;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  Future<bool> loginAndSync({
    required String username,
    required String password,
    String captcha = '',
    bool persistCredentials = true,
  }) {
    cancelInputChecks();
    return _session.loginAndSync(
      username: username,
      password: password,
      captcha: captcha,
      persistCredentials: persistCredentials,
    );
  }

  Uint8List? get loginCaptchaImageBytes => _account.loginCaptchaImageBytes;
  Future<void> Function() get logout => _session.logout;
  bool get needsLoginCaptcha => _account.needsLoginCaptcha;
  Future<void> refreshLoginCaptcha(String username) =>
      _account.refreshLoginCaptcha(
        username,
        isGraduateAccount: isGraduateStudent(username),
      );
  Future<void> Function() get resync => _session.resync;
  bool get savedIsGraduateAccount => _account.savedIsGraduateAccount;
  String? get savedPassword => _account.savedPassword;
  String? get savedUsername => _account.savedUsername;
  List<ScoreEntry> get scores => _scores.scores;
  Future<void> Function(String) get selectSemester => _session.selectSemester;
  String? get semesterName => _schedule.semesterName;
  List<String> get semesterNames => _schedule.semesterNames;
  String? get studentName => _schedule.studentName;
  Future<void> Function() get toggleTheme => _settings.toggleTheme;
  bool get isLoading => _account.isLoading || _session.running;
  String? get lastError => _session.error ?? _account.lastError;

  Timer? _captchaDebounce;
  void loginInputChanged(String username) {
    cancelInputChecks();
    if (isLoading) return;
    _account.clearPendingLoginCaptcha();
    if (username.trim().isEmpty) return;
    _captchaDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!isDisposed) {
        _account.checkLoginCaptchaRequirement(
          username,
          isGraduateAccount: isGraduateStudent(username),
        );
      }
    });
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
