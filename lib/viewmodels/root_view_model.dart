import '../repositories/schedule_repository.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';
import 'session_actions.dart';

class AppViewModel extends ViewModel {
  final ScheduleRepository _schedule;
  AppViewModel(this._account, this._schedule, this._settings, this._session)
    : super([_session, _account, _schedule, _settings]);
  final AccountRepository _account;
  final SettingsRepository _settings;
  final SessionActions _session;
  bool get hasAcceptedUserAgreement => _settings.hasAcceptedUserAgreement;
  bool get hasScheduleCache => _schedule.hasScheduleCache;
  bool get isDarkTheme => _settings.isDarkTheme;
  bool get isLoggedIn => _account.isLoggedIn;

  bool hasCheckedStartup = false;
  int currentIndex = 2;
  bool _lastLoggedIn = false;
  bool _choseStartupTab = false;
  bool _syncingAtStartup = false;
  void selectTab(int index) {
    _choseStartupTab = true;
    currentIndex = index;
    notifyListeners();
  }

  @override
  void onDataChanged() {
    if (!_choseStartupTab && hasScheduleCache) {
      currentIndex = 1;
      _choseStartupTab = true;
    }
    if (_lastLoggedIn != isLoggedIn) {
      // 后台自动登录或会话失效时，保留用户当前查看的页面。
      if (!_syncingAtStartup) currentIndex = isLoggedIn ? 1 : 2;
      _lastLoggedIn = isLoggedIn;
    }
    super.onDataChanged();
  }

  Future<void>? _initialization;
  Future<void> initialize() => _initialization ??= _initialize();
  Future<void> _initialize() async {
    try {
      await _settings.restore();
      if (_settings.hasAcceptedUserAgreement) await _restoreSession();
    } finally {
      hasCheckedStartup = true;
      notifyListeners();
    }
  }

  Future<void> _restoreSession() async {
    await _session.restoreCaches();
    await _account.restore();
    if (isDisposed) return;

    // 首屏只等待本地恢复；initialize 的 Future 仍涵盖后续同步。
    hasCheckedStartup = true;
    notifyListeners();
    if (!_account.hasSavedCredentials || isDisposed) return;

    _syncingAtStartup = true;
    try {
      await _session.resync();
    } finally {
      _syncingAtStartup = false;
    }
  }

  Future<void> acceptUserAgreement() async {
    await _settings.acceptUserAgreement();
    await _restoreSession();
    notifyListeners();
  }
}
