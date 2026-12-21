import 'dart:async';

import '../repositories/schedule_repository.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/semester_sync_repository.dart';
import '../repositories/settings_repository.dart';
import '../services/diagnostic_log.dart';
import 'session_actions.dart';

class AppViewModel extends ViewModel {
  final ScheduleRepository _schedule;
  AppViewModel(
    this._account,
    this._schedule,
    this._settings,
    this._semesterSync,
    this._session, {
    DiagnosticLog? diagnostics,
  }) : _diagnostics = diagnostics,
       super([_session, _account, _schedule, _settings]);
  final AccountRepository _account;
  final SettingsRepository _settings;
  final SemesterSyncRepository _semesterSync;
  final SessionActions _session;
  final DiagnosticLog? _diagnostics;
  bool get hasAcceptedUserAgreement => _settings.hasAcceptedUserAgreement;

  /// 是否需要展示《使用协议与隐私政策》弹窗。
  ///
  /// 判据是**政策版本**而不是「同意过没有」：这样政策改版后，已经同意过旧版的
  /// 老用户也会再看到一次，重新做出选择。
  bool get needsPolicyConsent => _settings.needsPolicyConsent;
  bool get hasScheduleCache => _schedule.hasScheduleCache;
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
      if (isLoggedIn) {
        // 登录成功只在「用户还没自己选过 tab」时落到课表。
        // 用户已经在看应用页、WebVPN 等页面时不要抢走：后台自动登录完成
        // 把他的界面顶回课表，是比“没自动跳转”更糟的体验。
        if (!_syncingAtStartup && !_choseStartupTab) currentIndex = 1;
      } else if (!_syncingAtStartup && !_session.switchingAccount) {
        // 会话失效则回到登录页，避免用户以为还处在登录状态。
        // 主动切换账号会先退出再登录，这段中间态留在当前页面显示切换进度。
        currentIndex = 2;
      }
      _lastLoggedIn = isLoggedIn;
    }
    super.onDataChanged();
  }

  Future<void>? _initialization;
  Future<void> initialize() => _initialization ??= _initialize();

  bool _autoSyncing = false;

  /// 首帧之后正在进行的自动同步，用于界面顶部的细进度条。
  bool get isAutoSyncing => _autoSyncing;

  /// 冷启动初始化。
  ///
  /// 只等本地状态（设置、缓存、账号），网络同步放到首帧之后，
  /// 这样启动过程不会因为网络慢而一直转圈。
  Future<void> _initialize() async {
    try {
      // 诊断日志、设置与云端同步开关互不依赖，并行读取。
      await Future.wait([
        _diagnostics?.restore() ?? Future<void>.value(),
        _settings.restore(),
        // 同步开关与"已经决定过的事"是本地存档，先读回来，
        // 免得切换学期时当成全新的学期又问一遍。
        _semesterSync.restore(),
      ]);
      if (_settings.hasAcceptedUserAgreement) await _restoreLocalState();
    } catch (error) {
      // 恢复失败也要把启动流程走完：hasCheckedStartup 仍在 finally 置位，
      // 否则界面会一直停在空白首帧。设置没读全时 hasAcceptedUserAgreement
      // 是 false，而 needsPolicyConsent 同时看布尔与版本号，会照常弹政策弹窗
      // ——用户有路可走，不会只剩「未同意无法使用」一句提示。
      _diagnostics?.add(step: '启动本地恢复失败', detail: '$error', isError: true);
    } finally {
      hasCheckedStartup = true;
      notifyListeners();
    }
    unawaited(_syncAfterStartup());
  }

  /// 恢复本地状态：缓存与账号信息，不涉及网络。
  Future<void> _restoreLocalState() async {
    // 先恢复账号：课表仓库要按“上次登录的学号”定位数据分档，顺序不能颠倒，
    // 否则会先读到尚未归属的全局键。
    await _account.restore();
    await _session.restoreCaches();
  }

  /// 首帧之后再连网同步。失败只影响提示，不影响界面可用性。
  Future<void> _syncAfterStartup() async {
    // 扫码登录没有密码，但学号 + 落盘会话仍能静默续期，不能只看 hasSavedCredentials。
    if (!_account.canResumeSession) return;
    // 按「课表同步策略」决定是否联网：教务课表退补选后基本稳定，默认本地已有
    // 本学期课表就不再自动更新，把更新交给用户的手动刷新或间隔设置。
    if (!_session.shouldAutoSyncSchedule(atStartup: true)) {
      _diagnostics?.add(step: '启动同步已跳过', detail: '本地已有课表缓存，按当前课表同步策略不自动更新');
      // 课表不自动更新，但上次登录账号的登录态仍要恢复；否则账号页会停在
      // 已保存账号列表，看起来像默认登录没有执行。
      await _session.restoreLastLogin();
      // 课表不动，但考试/成绩与课表解耦：它们时效敏感（考试随时公布、成绩陆续
      // 出分），每次启动都静默刷一次，相邻请求间隔 1s。
      unawaited(_session.refreshExamsAndScoresQuietly());
      return;
    }
    // 启动同步期间的登录态变化不强行切页：进课表交给 onDataChanged 的
    // 「有课表缓存且用户未主动选页」分支，用户已切页的选择保持不变。
    _syncingAtStartup = true;
    _autoSyncing = true;
    notifyListeners();
    try {
      await _session.resync(initial: true);
    } catch (_) {
      // resync 内部已记录失败原因，这里只保证启动流程不中断。
    } finally {
      _syncingAtStartup = false;
      _autoSyncing = false;
      notifyListeners();
    }
  }

  /// 记录一次政策同意：版本号、协议状态与数据收集选择一起落盘。
  ///
  /// 与旧版「只记协议」的差别只在于多带一个 [dataCollection] 选择；本地状态恢复
  /// 与启动同步的时序保持不变（同意之后才恢复个人设置、才发起启动同步）。
  Future<void> acceptPolicy({required bool dataCollection}) async {
    await _settings.acceptCurrentPolicy(dataCollection: dataCollection);
    // 先通知一次：同意已经落定在设置仓库里，界面此刻就该离开「未同意」页面，
    // 不要被下面可能失败的账号 / 缓存恢复拦住。
    notifyListeners();
    try {
      await _restoreLocalState();
    } catch (error) {
      // 账号信息读不出来（安全存储异常等）不该等于"协议没同意"：记录后继续，
      // 用户仍然可以进入应用（登录信息稍后可以重新输入）。
      _diagnostics?.add(step: '同意协议后恢复本地状态失败', detail: '$error', isError: true);
    }
    notifyListeners();
    unawaited(_syncAfterStartup());
  }
}
