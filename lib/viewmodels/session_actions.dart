import 'dart:async';

import 'package:flutter/foundation.dart';
import '../models/account_type.dart';
import '../models/score_entry.dart';
import '../repositories/account_repository.dart';
import '../repositories/course_teacher_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/score_simulation_repository.dart';
import '../repositories/exams_repository.dart';
import '../repositories/settings_repository.dart';
import '../services/diagnostic/diagnostic_level.dart';
import '../services/diagnostic_log.dart';
import '../services/exam_score_alerts.dart';
import '../services/network_request_manager.dart';
import '../services/account_center_controller.dart';
import '../services/account_center_feature.dart';
import '../services/account_scoped_storage.dart';

class SessionActions extends ChangeNotifier {
  SessionActions(
    this._account,
    this._schedule,
    this._scores,
    this._exams,
    this._settings, {
    CourseTeacherRepository? courseTeachers,
    ScoreSimulationRepository? scoreSimulations,
    ExamScoreAlertService? alerts,
    DiagnosticLog? diagnostics,
    AccountCenterController? accountCenter,
  }) : _courseTeachers = courseTeachers,
       _scoreSimulations = scoreSimulations,
       _alerts = alerts,
       _diagnostics = diagnostics,
       _accountCenter = accountCenter;
  final AccountRepository _account;
  final ScheduleRepository _schedule;
  final ScoresRepository _scores;
  final ExamsRepository _exams;
  final SettingsRepository _settings;

  /// 课程号 → 教师对照（成绩页显示教师用）；可空，便于测试只关心其余部分。
  final CourseTeacherRepository? _courseTeachers;

  /// 成绩学分页的模拟成绩存档；可空，便于测试只关心其余部分。
  final ScoreSimulationRepository? _scoreSimulations;
  final ExamScoreAlertService? _alerts;
  final DiagnosticLog? _diagnostics;

  /// 账号中心：登录成功后顺手建号。可空，便于测试只关心登录本身。
  final AccountCenterController? _accountCenter;
  bool _running = false;
  bool get running => _running;

  /// 正在执行「切换到本机另一个已保存账号」。
  ///
  /// 切换必须先退出当前会话、再用保存的凭据重新登录；这段中间态不能被
  /// 根页面当成“用户退出登录了”而跳回登录页。
  bool _switchingAccount = false;
  bool get switchingAccount => _switchingAccount;

  /// 每次退出登录 / 换号递增。旧请求即使在取消后返回，也不能把错误或数据
  /// 写回已经切换到的登录页 / 新账号。
  int _generation = 0;
  String? _error;
  String? get error => _error;
  bool _disposed = false;

  DateTime? _lastSyncAttemptAt;

  /// 上次发起同步的时间（含失败）；供诊断与策略判断参考。
  DateTime? get lastSyncAttemptAt => _lastSyncAttemptAt;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _setRunning(bool value) {
    _running = value;
    notifyListeners();
  }

  Future<void> restoreCaches() async {
    // 旧版协作存档不区分学号：在读取任何协作数据之前，先按“上次登录的学号”
    // 一次性归入它的分档，避免后面被第一个打开协作页的账号误领。
    if (!_account.isDemoSession) {
      await migrateLegacyCollaborationStorage(_account.lastLoginStudentId);
    }
    // 宿舍电费按学号分档：在读任何电费设置之前，先把归属对齐到上次登录的学号。
    final lastStudentId = _account.lastLoginStudentId;
    if (lastStudentId != null && lastStudentId.isNotEmpty) {
      await _settings.useDormEnergyAccount(lastStudentId);
    }
    // 几份缓存互不依赖，并行读取可以少等几个往返。
    await Future.wait([
      _schedule.restore(),
      _scores.restore(),
      _exams.restore(),
      if (_courseTeachers != null) _courseTeachers.restore(),
      if (_scoreSimulations != null) _scoreSimulations.restore(),
    ]);
    // 缓存刚恢复完、还没联网：只把本地已有的考试登记成基线（详见
    // ExamScoreAlertService.seedBaseline）。成绩不在这里建基线——旧缓存可能是
    // `xsfs=max` 合并过的数据，拿它当基准会让升级后第一次 `all` 拉取把补考 /
    // 重修记录当成新增弹出来；成绩基线在第一次成功拉取时自动建立。
    await _alerts?.seedBaseline(exams: _exams.exams);
  }

  Future<bool> _refresh({
    String? semester,
    bool refreshScores = true,
    // 默认不延时：调用方没说要错峰，就按「用户点出来的」处理，立即发请求。
    bool jitter = false,
  }) async {
    final generation = _generation;
    // 记录本次同步尝试时间（含失败）。
    _lastSyncAttemptAt = DateTime.now();
    // 缓存是旧解析规则算的：这次同步实质上是「重算」，排障时要能看出来。
    // 必须在 refresh 之前读——同步成功会把标记清掉。
    final resyncingStaleRule = _schedule.scheduleCacheNeedsResync;
    await _schedule.refresh(semesterName: semester, jitter: jitter);
    if (generation != _generation) return false;
    if (_schedule.lastError == null) {
      if (resyncingStaleRule) {
        _diagnostics?.add(
          step: '课表按新解析规则重算',
          detail: '本地缓存由旧版解析规则产出（节次按大节撑满），已重新拉取并覆盖',
        );
      }
      // 课表同步成功即刷新「上次同步时间」：自动更新间隔从这里开始计。
      if (!_account.isDemoSession) {
        await _settings.markScheduleSynced(DateTime.now());
      }
      if (generation != _generation) return false;
      // 顺手把这一学期的「课程号 → 教师」记进对照表：课表本身就带这两个字段，
      // 不额外请求；成绩页显示教师就靠它。
      await _rememberCourseTeachersOfCurrentSchedule();
      if (generation != _generation) return false;
    }
    if (_schedule.lastError != null) {
      _error = _schedule.lastError;
      _recordFailure('同步课表', _schedule.lastError);
      // 同步失败但本地还有课表时会继续展示缓存：这条"退回缓存"必须留痕，
      // 否则用户看到的界面与"同步成功"没有区别。
      if (_schedule.hasScheduleCache) {
        _diagnostics?.addEvent(
          module: LogModule.sync,
          eventType: 'cache_fallback',
          step: '同步失败，继续展示本地缓存',
          detail: _schedule.lastError ?? '',
        );
      }
      _account.invalidateSession(_error);
      return false;
    }
    // 考试与成绩都只依赖课表给出的学期，彼此无关：并行拉取可少一次串行往返。
    await Future.wait([
      _exams.refresh(
        semesterName: _schedule.semesterName ?? '',
        isGraduateAccount: _account.isGraduateAccount,
        jitter: jitter,
      ),
      if (refreshScores)
        _scores.refresh(
          isGraduateAccount: _account.isGraduateAccount,
          jitter: jitter,
        ),
    ]);
    if (generation != _generation) return false;
    _error = _exams.lastError ?? (refreshScores ? _scores.lastError : null);
    _recordFailure('同步考试安排', _exams.lastError);
    _account.invalidateSession(_exams.lastError);
    if (refreshScores) {
      _recordFailure('同步成绩', _scores.lastError);
      _account.invalidateSession(_scores.lastError);
    }
    return _error == null;
  }

  void _recordFailure(String step, String? message) {
    if (message == null || message.isEmpty) return;
    _diagnostics?.addEvent(
      module: LogModule.sync,
      eventType: looksLikeNetworkFailure(message)
          ? 'network_failed'
          : 'sync_failed',
      step: step,
      detail: message,
    );
  }

  String get _accountKindLabel => _account.isGraduateAccount ? '研究生' : '本科生';

  /// 这次登录是否缺少必要输入。
  ///
  /// 只有「用户直接输账密」这条路径要求密码非空；另外两条都允许空密码——
  /// [continueSingleSession] 复用保留的 continue 表单，[allowEmptyPassword]
  /// 走静默续期。后者是扫码登录的唯一出路：本地只有学号与会话，没有密码，
  /// 放行后由请求层先试复用会话，真失效了再由 lastFailureNeedsRelogin
  /// 把文案换成「登录状态已失效」。
  @visibleForTesting
  static bool missingLoginInput({
    required String username,
    required String password,
    bool continueSingleSession = false,
    bool allowEmptyPassword = false,
  }) =>
      username.trim().isEmpty ||
      (password.isEmpty && !continueSingleSession && !allowEmptyPassword);

  /// 冷启动恢复上次登录账号的登录态，不刷新课表。
  ///
  /// 课表同步策略选择「已有缓存就不自动更新」时，[resync] 不会执行，登录态
  /// 也就一直没有恢复，账号页会停在已保存账号列表。这里单独走一次登录
  /// （优先复用本地会话，失效再用保存的密码），课表与成绩是否刷新仍由原
  /// 来的同步策略决定。
  Future<bool> restoreLastLogin() async {
    if (_account.isLoggedIn) return true;
    if (_running) return false;
    final username = _account.resumableUsername;
    if (!_account.canResumeSession || username == null) return false;
    _error = null;
    _setRunning(true);
    final generation = _generation;
    try {
      final ok = await _account.login(
        username: username,
        password: _account.savedPassword ?? '',
        isGraduateAccount:
            AccountType.fromStudentId(username) == AccountType.graduate,
        persistCredentials: false,
      );
      if (generation != _generation) {
        if (ok) await _account.logout();
        return false;
      }
      if (!ok) {
        _error = _account.lastFailureNeedsRelogin
            ? '登录状态已失效，请重新登录'
            : _account.lastError;
        return false;
      }
      await _schedule.useAccount(AccountRepository.studentIdOf(username));
      await _settings.useDormEnergyAccount(
        AccountRepository.studentIdOf(username),
      );
      await _account.rememberAccountName(_schedule.studentName ?? '');
      return true;
    } catch (error) {
      if (generation == _generation) {
        _error = error.toString().replaceFirst('Exception: ', '');
      }
      return false;
    } finally {
      if (generation == _generation) _setRunning(false);
    }
  }

  Future<bool> loginAndSync({
    required String username,
    required String password,
    String captcha = '',
    bool persistCredentials = true,
    bool refreshScores = true,
    // 登录本身就是用户点出来的：默认立即拉取，只有后台静默路径显式传 true。
    bool jitter = false,
    // 用户已确认「继续登录（踢出其他设备）」：用保留的 continue 表单完成，
    // 不重新走账密；密码只用于成功后保存凭据，允许为空。
    bool continueSingleSession = false,
    // 静默续期专用：扫码登录本地只有学号与会话、没有密码，空密码要能落到
    // 请求层的「复用本地会话」（见 NjustJwcService.login）。不放开这一条时，
    // 下面的空密码校验会先把它拦成「请输入学号和密码」，界面就凭空报错。
    bool allowEmptyPassword = false,
  }) async {
    final isGraduateAccount =
        AccountType.fromStudentId(username) == AccountType.graduate;
    if (_running) return false;
    if (missingLoginInput(
      username: username,
      password: password,
      continueSingleSession: continueSingleSession,
      allowEmptyPassword: allowEmptyPassword,
    )) {
      _error = '请输入学号和密码';
      notifyListeners();
      return false;
    }
    _error = null;
    _setRunning(true);
    final generation = _generation;
    try {
      // 只有“真的换了学号”时才清远程缓存。
      //
      // 退出登录会清掉账号密码，但会保留 lastLoginStudentId；因此同一学号重新登录
      // 不会被误判为换号，课表缓存（含自定义备注）与学期（校历）缓存都会保留。
      // 若本地有缓存却不知道归属（老数据没有学号标识），按换号处理：宁可重拉，
      // 也不要让上一个账号的课表串到新账号名下。
      final studentId = AccountRepository.studentIdOf(username);
      final previousStudentId = _account.lastLoginStudentId;
      final changed = previousStudentId == null
          ? _schedule.hasLiveData ||
                _scores.hasScoresCache ||
                _exams.hasExamsCache
          : previousStudentId != studentId;
      // 旧版协作存档只有一份：在登录通知引发页面重读之前先归到原账号，
      // 避免新账号的页面先读到空分档、迁移却发生在后面。
      final legacyOwner = previousStudentId ?? studentId;
      if (legacyOwner.isNotEmpty && legacyOwner != 'demo') {
        await migrateLegacyCollaborationStorage(legacyOwner);
      }
      final ok = continueSingleSession
          ? await _account.continueSingleSessionLogin(
              username: username,
              password: password,
              isGraduateAccount: isGraduateAccount,
              persistCredentials: persistCredentials,
            )
          : await _account.login(
              username: username,
              password: password,
              isGraduateAccount: isGraduateAccount,
              captcha: captcha,
              persistCredentials: persistCredentials,
            );
      if (generation != _generation) {
        // 登录期间用户点了退出：把刚建立的会话也清掉，不能把它留下来。
        await _account.logout();
        return false;
      }
      if (!ok) {
        _error = _account.lastError;
        _recordFailure('登录（$_accountKindLabel）', _error);
        return false;
      }
      // 登录成功后把本地存档对齐到该学号：备注与自定义课程各归各的，
      // 不同学号之间不会互相读到对方的数据。同号重登时是空操作。
      await _schedule.useAccount(studentId);
      await _settings.useDormEnergyAccount(studentId);
      _syncAccountCenterAfterLogin();
      if (_account.isDemoSession) {
        // 演示态只替换内存，不能拿 demo 覆盖真实账号的远程缓存。
        await _schedule.clearRemoteState();
        await _scores.clearRemoteState();
        await _exams.clearRemoteState();
      } else if (changed) {
        await _schedule.clearRemoteState();
        await _scores.clearRemoteState();
        await _exams.clearRemoteState();
      }
      if (_account.isDemoSession || changed) {
        // 模拟成绩按学号分档，换号后要重新读取新账号那一份。
        await _scoreSimulations?.restore();
      }
      if (generation != _generation) return false;
      final succeeded = await _refresh(
        refreshScores: refreshScores,
        jitter: jitter,
      );
      if (generation != _generation) return false;
      if (succeeded) {
        // 姓名存在账号列表里，列表才能显示「张三」而不是一串学号；
        // 同号重登时也会跟着更新（改名、旧版本没存到）。
        await _account.rememberAccountName(_schedule.studentName ?? '');
        _diagnostics?.add(
          step: '登录并同步（$_accountKindLabel）',
          detail: '成功，当前学期 ${_schedule.semesterName ?? '未知'}',
        );
      }
      return succeeded;
    } catch (error) {
      if (generation != _generation) return false;
      _error = error.toString().replaceFirst('Exception: ', '');
      _recordFailure('登录（$_accountKindLabel）', _error);
      return false;
    } finally {
      if (generation == _generation) _setRunning(false);
    }
  }

  /// 登录成功后静默建立账号中心档案。
  ///
  /// 后台进行、不等待结果：建号是增强能力，失败不能让用户卡在登录页。票据由
  /// 本机现有 CAS 会话现场换出，只交给 `verify.njust.store`；会话 Cookie
  /// （`CASTGC`）不出本机，也不交给任何下游系统。
  void _syncAccountCenterAfterLogin() {
    if (!kAccountCenterEnabled) return;
    final accountCenter = _accountCenter;
    if (accountCenter == null) return;
    if (_account.isDemoSession) return;
    unawaited(
      accountCenter.signInWithCampusSession(
        issueTicket: _account.issueServiceTicket,
      ),
    );
  }

  /// 二维码登录：账号密码完全不参与，登录后由 CAS 读回学号。
  ///
  /// 登录本身在 [AccountRepository.completeQrLoginLogin] 里完成（含取学号），
  /// 这里只负责与密码登录相同的收尾：对齐本地存档、按需清远程缓存、拉课表。
  Future<bool> loginWithQrCode({bool refreshScores = true}) async {
    if (_running) return false;
    _error = null;
    _setRunning(true);
    final generation = _generation;
    // 登录成功会改写 lastLoginStudentId，换号判断必须在登录前取值。
    final previousStudentId = _account.lastLoginStudentId;
    if (previousStudentId != null &&
        previousStudentId.isNotEmpty &&
        previousStudentId != 'demo') {
      await migrateLegacyCollaborationStorage(previousStudentId);
    }
    try {
      final ok = await _account.completeQrLoginLogin();
      if (generation != _generation) {
        await _account.logout();
        return false;
      }
      if (!ok) {
        _error = _account.lastError;
        _recordFailure('登录（二维码）', _error);
        return false;
      }
      final username = _account.savedUsername ?? '';
      final studentId = AccountRepository.studentIdOf(username);
      if (previousStudentId == null || previousStudentId.isEmpty) {
        await migrateLegacyCollaborationStorage(studentId);
      }
      final changed = previousStudentId == null
          ? _schedule.hasLiveData ||
                _scores.hasScoresCache ||
                _exams.hasExamsCache
          : previousStudentId != studentId;
      await _schedule.useAccount(studentId);
      await _settings.useDormEnergyAccount(studentId);
      _syncAccountCenterAfterLogin();
      if (changed) {
        await _schedule.clearRemoteState();
        await _scores.clearRemoteState();
        await _exams.clearRemoteState();
        await _scoreSimulations?.restore();
      }
      if (generation != _generation) return false;
      final succeeded = await _refresh(
        refreshScores: refreshScores,
        jitter: false,
      );
      if (generation != _generation) return false;
      if (succeeded) {
        // 扫码登录的账号同样把姓名存进列表，只是不保存密码（没有密码），
        // 列表里能看出是谁、但不能一键切回。
        await _account.rememberAccountName(_schedule.studentName ?? '');
        _diagnostics?.add(
          step: '登录并同步（二维码）',
          detail: '成功，当前学期 ${_schedule.semesterName ?? '未知'}',
        );
      }
      return succeeded;
    } catch (error) {
      if (generation != _generation) return false;
      _error = error.toString().replaceFirst('Exception: ', '');
      _recordFailure('登录（二维码）', _error);
      return false;
    } finally {
      if (generation == _generation) _setRunning(false);
    }
  }

  /// 同步（冷启动、回前台静默刷新、用户点刷新都会走这里）。
  ///
  /// 只等课表与考试——它们决定用户打开 App 后第一眼看到的内容；
  /// 成绩与课表无关，放到最后静默补拉，不占用“同步中”状态。
  ///
  /// [userInitiated] 为真表示由用户主动操作触发（点刷新、下拉刷新）：此时
  /// **不发随机前导延时**——用户已经在盯着进度条，人为拖延没有任何风控收益。
  Future<void> resync({
    bool initial = false,
    bool userInitiated = false,
  }) async {
    if (_running) return;
    final generation = _generation;
    // 能不能续期，看的是「本地有没有可用于静默登录的身份」，不是「有没有密码」：
    // 扫码登录拿不到密码，但学号和会话 Cookie 都落盘了，凭 CASTGC 一样能续上。
    final username = _account.resumableUsername;
    if (!_account.canResumeSession || username == null) {
      _error = '本地未保存账号信息，请重新登录';
      notifyListeners();
      return;
    }
    // 随机前导延时只给**静默**触发用（回到前台 TTL 刷新、后台补拉），用于错峰
    // 降低触发教务处风控的概率；首屏（冷启动）要尽快出内容，用户主动操作更
    // 不该等——两者都跳过。
    final jitter = !initial && !userInitiated;
    if (_account.isGraduateAccount && _account.isLoggedIn) {
      _error = null;
      _setRunning(true);
      var succeeded = false;
      try {
        succeeded = await _refresh(
          semester: _schedule.semesterName,
          refreshScores: false,
          jitter: jitter,
        );
      } finally {
        if (generation == _generation) _setRunning(false);
      }
      if (generation != _generation) return;
      if (succeeded) {
        // 已登录状态下的研究生刷新不会重新走 loginAndSync，姓名在这里补记，
        // 旧版记录里缺失的姓名也会随一次成功同步回填。
        await _account.rememberAccountName(_schedule.studentName ?? '');
      }
    } else {
      // 没有保存的密码时传空串：请求层第一步是复用本地会话，命中就不需要密码
      // （见 NjustJwcService.login 的会话复用）；只有复用失败才会落到账密登录，
      // 那时用空密码必然失败，所以失败文案要换成「状态已失效」而不是「未保存账号」。
      await loginAndSync(
        username: username,
        password: _account.savedPassword ?? '',
        persistCredentials: false,
        refreshScores: false,
        jitter: jitter,
        // 扫码登录没有密码：空密码必须放行到请求层的会话复用，
        // 否则会在这里被拦成「请输入学号和密码」（真失效时另有
        // lastFailureNeedsRelogin 把它改写成「登录状态已失效」）。
        allowEmptyPassword: true,
      );
      if (generation != _generation) return;
      if (_error != null && _account.lastFailureNeedsRelogin) {
        // 仓库层已明确这次失败是「空密码兜底必然失败」；网络等其它错误保持原样，
        // 不再用字符串包含去猜错误类型（「登录服务器超时」也曾被误改写成这里）。
        _error = '登录状态已失效，请重新登录';
        notifyListeners();
      }
    }
    if (generation != _generation) return;
    // 后台补拉成绩/四六级始终加延时错峰：与首屏无关，晚一点用户无感。
    unawaited(_refreshScoresQuietly());
  }

  /// 回到前台时按 TTL 决定是否静默刷新。
  ///
  /// 直接复用 [resync]：内部会先用本地账号密码完成登录，因此会话过期时由请求层
  /// 静默重登兜底、对用户无感；只有凭据失效或需要验证码这类无法自动完成的情况，
  /// 才与手动刷新一致地提示重新登录。用“上次尝试时间”做闸门，避免失败后被反复重试。
  Future<void> refreshIfStale() async {
    if (_running) return;
    // 本地没有任何可续期的身份（含用户已手动退出）时不打扰，等用户自己操作。
    if (!_account.canResumeSession) return;
    // 回到前台同样遵守「课表同步策略」：默认有课表就不自动更新。
    if (!shouldAutoSyncSchedule(atStartup: false)) return;
    _diagnostics?.add(step: '回到前台自动刷新', detail: '按课表同步策略判定需要更新，开始静默刷新');
    await resync();
  }

  /// 按当前「课表同步策略」判断现在是否应该自动联网同步课表。
  ///
  /// 规则（与设置页「课表同步」一一对应）：
  /// - 本地没有课表缓存 → 立即同步（首次必须拿到数据，不受任何间隔限制）；
  /// - 缓存由旧解析规则算出 → 立即同步（规则变了，旧结果不再正确，见
  ///   [ScheduleRepository.scheduleCacheNeedsResync]）；
  /// - [atStartup] 为真、且开启了「启动时同步课表」→ 同步；
  /// - 「自动更新间隔」非「不自动更新」、且距上次成功同步已达该间隔 → 同步；
  /// - 其余情况 → 跳过（默认行为：本地已有课表就不打扰教务处）。
  ///
  /// 手动刷新（下拉、按钮）不经过这里，始终强制同步。
  bool shouldAutoSyncSchedule({required bool atStartup}) {
    if (!_account.canResumeSession) return false;
    // 没有课表缓存时，无论什么策略都要先拉到数据。
    if (!_schedule.hasScheduleCache) return true;
    // 缓存是旧解析规则算的：用户升级后不重算，就会一直看到老节次
    // （v1.2.1 的「课被撑成整个大节」正是这样留在设备上的）。
    if (_schedule.scheduleCacheNeedsResync) return true;
    if (atStartup && _settings.syncScheduleOnLaunch) return true;
    final interval = _settings.scheduleSyncInterval.interval;
    if (interval == null) return false;
    final last = _settings.lastScheduleSyncAt;
    if (last == null) return true;
    return DateTime.now().difference(last) >= interval;
  }

  /// 启动批量刷新里相邻两个请求的间隔：考试 → 成绩 → 四六级。
  ///
  /// 1s 足以错开时间戳、避开「同一秒连发」的限流特征，又不会让用户干等——
  /// 这里刻意不用后台路径的 3~5s 随机前导延时：用户刚打开 App，考试与成绩
  /// 是他最想看的内容之一。
  static const _startupRequestSpacing = Duration(seconds: 1);

  /// 启动时静默刷新考试与成绩（与「课表同步策略」解耦）。
  ///
  /// 课表在退补选后基本稳定，默认不自动拉是合理的；但考试安排会在学期中随时
  /// 公布或调整、成绩也会陆续出分，"漏看"的代价大得多。因此每次冷启动都直接
  /// 拉一次：立即发第一个请求，相邻请求间隔 [_startupRequestSpacing]。
  ///
  /// 静默语义：不计入 running、不改变界面状态，失败只落诊断日志。
  Future<void> refreshExamsAndScoresQuietly() async {
    if (_running) return;
    // 用户已手动退出（凭据被清）时不打扰；会话过期由请求层静默重登。
    if (!_account.canResumeSession) return;
    _diagnostics?.add(
      step: '启动静默刷新考试与成绩',
      detail: '与课表同步策略无关，每次启动都拉；相邻请求间隔 1s',
    );
    await _refreshExamsQuietly();
    await Future<void>.delayed(_startupRequestSpacing);
    await _refreshScoresQuietly(jitter: false, spacing: _startupRequestSpacing);
    // 成绩拿到之后才知道"有哪些学期"，这时再补课程教师对照：
    // 放在启动后台做，用户点开成绩页时直接读缓存，不必干等。
    unawaited(backfillCourseTeachers());
  }

  /// 把当前课表的「课程号 → 教师」记进对照表。
  Future<void> _rememberCourseTeachersOfCurrentSchedule() async {
    if (_account.isDemoSession) return;
    final courseTeachers = _courseTeachers;
    final semester = _schedule.semesterName;
    if (courseTeachers == null || semester == null || semester.isEmpty) return;
    try {
      await courseTeachers.rememberSemester(
        semester: semester,
        teachers: _schedule.courseTeachers,
      );
    } catch (_) {
      // 记不上不影响课表同步本身；下次同步会再试。
    }
  }

  /// 等当前同步流程结束；超时返回 false。
  ///
  /// 补齐会改教务的「当前学期」，与用户操作、启动同步并行只会互相打架。
  /// 它是后台任务，用户看不见，宁可等几秒也不要跑一轮就被打断。
  Future<bool> _waitUntilIdle({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (_running) {
      if (!DateTime.now().isBefore(deadline)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return true;
  }

  /// 补齐成绩里出现、但本地还没有课程教师的学期。
  ///
  /// 数据来源是各学期的课表（课表页本身带课程号与教师），因此要逐个学期拉课表，
  /// 每拉一个都会改教务的"当前学期"——所以按 [interval] 拉开间隔，并在最后
  /// 把教务切回用户当前学期。整个过程在后台，失败静默：查成绩读的是本地缓存，
  /// 没有教师就只显示课程名，不让用户等。
  ///
  /// [retryEmpty] 为真时，之前抓过但没解析出任何教师的学期也会重抓一次
  /// （成绩页进场补齐传 true；启动后台保持 false，避免每次启动都翻旧账）。
  Future<int> backfillCourseTeachers({
    Duration interval = const Duration(seconds: 5),
    bool retryEmpty = false,
  }) async {
    if (_account.isDemoSession) return 0;
    final courseTeachers = _courseTeachers;
    if (courseTeachers == null || !_account.canResumeSession) return 0;
    // 启动同步还在跑时先等一会儿：补齐第一轮就会被 shouldStop 挡下，
    // 不等就是白跑一趟（进场补齐尤其明显——用户常在同步中途点进成绩页）。
    if (!await _waitUntilIdle()) return 0;
    final semesters = <String>{
      for (final entry in _scores.scores)
        if (entry.semester.trim().isNotEmpty) entry.semester.trim(),
    }.toList();
    if (semesters.isEmpty) return 0;
    // 从最近学期往前补：用户看的是最近的成绩，先补它们能更快在页面上看到
    // 教师；更早的学期排在后面，被用户操作打断也不影响观感。
    semesters.sort(compareSemesterNames);
    try {
      final filled = await courseTeachers.backfill(
        semesters: semesters,
        currentSemester: _schedule.semesterName ?? '',
        interval: interval,
        retryEmpty: retryEmpty,
        // 用户中途自己同步（下拉刷新、切学期…）时让路：两边都在改教务的
        // "当前学期"，跑下去只会互相打架。
        shouldStop: () => _running,
      );
      if (filled > 0) {
        _diagnostics?.add(step: '补齐课程教师对照', detail: '新增 $filled 个学期的课程教师');
      }
      return filled;
    } catch (_) {
      return 0;
    }
  }

  /// 后台静默补拉考试安排：不计入 running，也不改变启动同步的结果。
  Future<void> _refreshExamsQuietly() async {
    if (!_account.canResumeSession) return;
    final generation = _generation;
    try {
      await _exams.refresh(
        semesterName: _schedule.semesterName ?? '',
        isGraduateAccount: _account.isGraduateAccount,
        jitter: false,
      );
      if (generation != _generation) return;
      _recordFailure('同步考试安排', _exams.lastError);
      _account.invalidateSession(_exams.lastError);
    } catch (_) {
      // 后台补拉失败不影响已经拿到的课表数据。
    }
  }

  /// 后台静默补拉成绩：不计入 running，也不改变启动同步的结果。
  ///
  /// [jitter] 默认为 true（沿用后台路径的 3~5s 错峰）；启动批量刷新传 false，
  /// 只靠调用方安排的 [_startupRequestSpacing] 间隔错开。
  Future<void> _refreshScoresQuietly({
    bool jitter = true,
    Duration? spacing,
  }) async {
    if (!_account.canResumeSession) return;
    final generation = _generation;
    try {
      await _scores.refresh(
        isGraduateAccount: _account.isGraduateAccount,
        jitter: jitter,
        spacing: spacing,
      );
      if (generation != _generation) return;
      _recordFailure('同步成绩', _scores.lastError);
      _account.invalidateSession(_scores.lastError);
    } catch (_) {
      // 后台补拉失败不影响已经拿到的课表与考试数据。
    }
  }

  Future<void> selectSemester(String value) async {
    // 用户主动切换学期：立即发起，不加错峰延时。
    if (_running) return;
    if (!_account.isLoggedIn) {
      _error = '登录状态已失效，请重新登录';
      _recordFailure('切换学期 → $value', _error);
      notifyListeners();
      return;
    }
    if (value == _schedule.semesterName && _schedule.hasLiveData) return;
    _error = null;
    _setRunning(true);
    final generation = _generation;
    try {
      // Clear the previous term's exam cache before changing terms.
      await _exams.clearRemoteState();
      if (generation != _generation) return;
      await _refresh(semester: value, refreshScores: false, jitter: false);
    } finally {
      if (generation == _generation) _setRunning(false);
    }
    if (generation != _generation) return;
    if (_error == null) {
      _diagnostics?.add(
        step: '切换学期 → $value',
        detail: '成功，当前学期 ${_schedule.semesterName ?? '未知'}',
      );
    }
  }

  Future<void> logout() async {
    // 用户明确点退出时不再被「同步中」拦住：先取消所有排队/在途请求，让旧
    // 同步的结果作废，再清凭据与会话；之后即使旧 HTTP 才返回，也不会写回
    // 登录页或下一个账号。
    _generation++;
    final generation = _generation;
    RequestManager.instance.cancelAll(reason: '已退出登录');
    _error = null;
    _setRunning(false);
    if (_account.isDemoSession) {
      await _schedule.clearRemoteState();
      await _scores.clearRemoteState();
      await _exams.clearRemoteState();
    }
    await _account.logout();
    // 账号中心与教务是两套凭据，但都属于当前登录的学号。退出后若保留旧的
    // verify 会话与用户中心令牌，下一个学号登录时会跳过建号并沿用旧档案。
    await _accountCenter?.clear();
    if (generation != _generation) return;
    _error = null;
    notifyListeners();
  }

  /// 切换到本机保存过的另一个账号。
  ///
  /// 走「退出当前 → 用保存的凭据重新登录」这条路，不试图搬运会话 Cookie：
  /// 会话只有一个落盘位置，且清除路径（[NjustJwcService.clearSession]）在
  /// 清空学号之后才触发，拿不到归属，无法逐账号保存。相比之下重新登录多花
  /// 几秒，但每一步都是原本就在跑的那条登录链，出错面小。
  ///
  /// 有三种情况直接返回 false，由界面给出对应提示：
  /// - 目标账号不在本机（被移除或学号写错）；
  /// - 目标账号没有保存密码（扫码登录的账号）——没有密码就无法重新登录；
  /// - 已经在用这个账号且仍处于登录态。
  ///
  /// 切到已登录的同一账号时返回 true 且不做任何事，避免误点导致一次多余
  /// 的重新登录把会话踢掉。
  Future<bool> switchAccount(String studentId) async {
    final target = AccountRepository.studentIdOf(studentId);
    if (_running || target.isEmpty) return false;
    final account = _account.savedAccounts
        .where((item) => item.studentId == target)
        .firstOrNull;
    if (account == null) {
      _error = '这个账号不在本机保存的列表里';
      notifyListeners();
      return false;
    }
    if (!account.hasPassword) {
      _error = '该账号没有保存密码，请重新登录';
      notifyListeners();
      return false;
    }
    if (_account.isLoggedIn && _account.lastLoginStudentId == target) {
      return true;
    }
    if (_switchingAccount) return false;
    _error = null;
    _switchingAccount = true;
    notifyListeners();
    try {
      // 先退出：清掉当前会话与当前凭据，避免新登录复用上一个账号的 Cookie。
      await logout();
      return await loginAndSync(
        username: account.studentId,
        password: account.password,
        refreshScores: true,
      );
    } finally {
      _switchingAccount = false;
      notifyListeners();
    }
  }
}
