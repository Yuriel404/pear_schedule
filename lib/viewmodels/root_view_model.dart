import '../repositories/schedule_repository.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';
import '../services/diagnostic_log.dart';
import 'session_actions.dart';

class AppViewModel extends ViewModel {
  final ScheduleRepository _schedule;
  AppViewModel(
    this._account,
    this._schedule,
    this._settings,
    this._session, {
    DiagnosticLog? diagnostics,
  }) : _diagnostics = diagnostics,
       super([_session, _account, _schedule, _settings]);
  final AccountRepository _account;
  final SettingsRepository _settings;
  final SessionActions _session;
  final DiagnosticLog? _diagnostics;
  bool get hasAcceptedUserAgreement => _settings.hasAcceptedUserAgreement;
  bool get hasScheduleCache => _schedule.hasScheduleCache;
  bool get isDarkTheme => _settings.isDarkTheme;
  bool get isLoggedIn => _account.isLoggedIn;

  bool hasCheckedStartup = false;
  int currentIndex = 2;
  bool _lastLoggedIn = false;
  bool _choseStartupTab = false;
  void selectTab(int index) {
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
      currentIndex = isLoggedIn ? 1 : 2;
      _lastLoggedIn = isLoggedIn;
    }
    super.onDataChanged();
  }

  Future<void>? _initialization;
  Future<void> initialize() => _initialization ??= _initialize();
  Future<void> _initialize() async {
    try {
      await _diagnostics?.restore();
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
    if (_account.hasSavedCredentials) await _session.resync();
  }

  Future<void> acceptUserAgreement() async {
    await _settings.acceptUserAgreement();
    await _restoreSession();
    notifyListeners();
  }
}
