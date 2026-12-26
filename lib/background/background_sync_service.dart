import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/course_block_data.dart';
import '../models/dorm_energy_memo.dart';
import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import '../repositories/account_repository.dart';
import '../repositories/course_teacher_repository.dart';
import '../repositories/exams_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/settings_repository.dart';
import '../services/course_teacher_lookup.dart';
import '../services/diagnostic/diagnostic_level.dart';
import '../services/diagnostic_log.dart';
import '../services/exam_score_alerts.dart';
import '../services/njust_jwc_service.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';
import 'background_request_manager.dart';
import 'background_sync_run_log.dart';
import 'background_sync_state.dart';
import 'dorm_energy_background_refresher.dart';

/// 一次后台同步的结果。
class BackgroundSyncOutcome {
  const BackgroundSyncOutcome({
    required this.failure,
    required this.ranAt,
    this.message = '',
    this.examChecked = false,
    this.scoreChecked = false,
    this.fetchedExams = 0,
    this.fetchedScores = 0,
    this.newExams = 0,
    this.newScores = 0,
    this.dormStatus,
    this.dormMessage = '',
  });

  final BackgroundSyncFailure failure;
  final DateTime ranAt;
  final String message;

  /// 本次是否真的完成了一次考试 / 成绩查询。
  final bool examChecked;
  final bool scoreChecked;

  /// 本次**抓到**的考试 / 成绩条数（不是新增条数）。
  ///
  /// 开发版用它做"后台到底抓没抓到东西"的记录——有没有新内容是另一回事。
  final int fetchedExams;
  final int fetchedScores;

  final int newExams;
  final int newScores;

  /// 本次宿舍电费刷新结果；null 表示没有记住宿舍、未尝试。
  final DormEnergyBackgroundStatus? dormStatus;
  final String dormMessage;

  bool get succeeded => failure == BackgroundSyncFailure.none;

  /// 是否交给 WorkManager 退避重试（见 [shouldRetryBackgroundSync]）。
  bool get shouldRetry => shouldRetryBackgroundSync(failure);
}

/// 后台同步：在用户没打开 App 时检查新的考试与成绩，有新增就发通知。
///
/// ## 它只做编排，不重新实现任何既有能力
/// 登录与会话恢复用 [NjustJwcService]（含静默重登与重放）、新增判定用
/// [ExamScoreAlertService]、通知用 [AppNotificationService]、存档用既有的
/// [PreferencesService]。因此后台同步与前台页面看到的是**同一份**考试与成绩，
/// 去重口径也完全一致——不会出现"后台又提醒一遍旧成绩"。
///
/// ## 失败不是错误，是一种结果
/// 网络抖动、会话过期、验证码、页面改版都会正常返回 [BackgroundSyncOutcome]，
/// 由调用方（WorkManager 回调）决定要不要重试。这里从不抛异常给上层，
/// 也从不因为一次失败就停用后台同步。
///
/// ## 日志边界
/// 只记"发生了什么"（成功、会话失效、网络不可用），**不记**学号、密码、
/// Cookie、完整考试 / 成绩列表。
class BackgroundSyncService {
  BackgroundSyncService({
    required PreferencesService storage,
    required NjustJwcService api,
    required AccountRepository account,
    required ExamScoreAlertService alerts,
    required AppNotificationService notifications,
    BackgroundSyncStateStore? state,
    BackgroundSyncRunLog? runLog,
    DiagnosticLog? diagnostics,
    DateTime Function()? now,
    // 「是不是开发包」可注入：默认读版本名，测试里直接给定值，
    // 免得单元测试去调平台插件。
    Future<bool> Function()? devBuildProbe,
    Duration timeout = const Duration(minutes: 3),
    Duration requestSpacing = const Duration(seconds: 1),
    BackgroundRequestManager? requests,
    DormEnergyBackgroundRefresher? dormEnergy,
  }) : _storage = storage,
       _api = api,
       _account = account,
       _alerts = alerts,
       _notifications = notifications,
       _state = state ?? BackgroundSyncStateStore(storage),
       _runLog = runLog ?? BackgroundSyncRunLog(storage),
       _diagnostics = diagnostics,
       _now = now ?? DateTime.now,
       _devBuildProbe = devBuildProbe ?? _isDevBuildDefault,
       _timeout = timeout,
       _requests =
           requests ?? BackgroundRequestManager(spacing: requestSpacing),
       _dormEnergy = dormEnergy;

  final PreferencesService _storage;
  final NjustJwcService _api;
  final AccountRepository _account;
  final ExamScoreAlertService _alerts;
  final AppNotificationService _notifications;
  final BackgroundSyncStateStore _state;
  final BackgroundSyncRunLog _runLog;
  final DiagnosticLog? _diagnostics;

  final DateTime Function() _now;

  /// 判定当前是不是开发包（见 [_traceRunIfDevBuild]）。
  final Future<bool> Function() _devBuildProbe;

  /// 整体超时：WorkManager 给单个任务的时间上限是 10 分钟，这里留足余量。
  ///
  /// 教务偶发挂起时不能一直占着任务槽，超时就安全结束，交给系统下次调度。
  final Duration _timeout;

  /// 后台请求统一从这里排队：考试 → 成绩 → 电费，一次只跑一个。
  final BackgroundRequestManager _requests;

  /// 记住宿舍后的后台电费刷新；null 表示当前装配没有接电费。
  final DormEnergyBackgroundRefresher? _dormEnergy;

  static const _tag = '[BackgroundSync]';

  /// 执行一次后台同步。
  ///
  /// 返回的 [BackgroundSyncOutcome.shouldRetry] 告诉调用方要不要让
  /// WorkManager 退避重试：只有网络类失败与超时返回 true。
  Future<BackgroundSyncOutcome> run() async {
    final started = _now();
    BackgroundSyncOutcome outcome;
    try {
      outcome = await _execute(started: started).timeout(
        _timeout,
        onTimeout: () => BackgroundSyncOutcome(
          failure: BackgroundSyncFailure.timeout,
          ranAt: started,
          message: '任务超时，已安全结束',
        ),
      );
    } catch (error) {
      // 兜底：任何没被下面分类接住的异常都按"未知失败"处理，
      // 绝不把异常抛给 WorkManager（那会让系统以为任务崩溃）。
      outcome = BackgroundSyncOutcome(
        failure: BackgroundSyncFailure.unknown,
        ranAt: started,
        message: _safeMessage(error),
      );
    }
    await _persist(outcome);
    _log(outcome);
    // 每次运行都留一条可查的记录：后台跑完没人看见，"怎么没提醒我"只能靠它回答。
    await _recordRun(outcome, startedAt: started);
    await _traceRunIfDevBuild(outcome, startedAt: started);
    return outcome;
  }

  /// 开发包才有的「后台同步记录」通知。
  ///
  /// 目的很单纯：**确认后台真的跑了、跑到哪一步、抓到了什么**。正式包里后台
  /// 是安静的（只在该提醒时才出声），但开发包需要这条痕迹来验收调度，否则只能
  /// 靠 adb 抓日志。
  ///
  /// 无论有没有新增考试 / 成绩都会发——"抓到了 3 门考试、0 条新增"同样是有效
  /// 记录。失败也发一条，方便当场看到停在哪个环节。
  Future<void> _traceRunIfDevBuild(
    BackgroundSyncOutcome outcome, {
    required DateTime startedAt,
  }) async {
    if (!await _devBuildProbe()) return;
    try {
      await _notifications.notifyBackgroundSyncTrace(
        succeeded: outcome.succeeded,
        detail: _traceDetail(outcome, startedAt: startedAt),
      );
    } catch (_) {
      // 记录通知发不出去无所谓：它本来就是旁路。
    }
  }

  String _traceDetail(
    BackgroundSyncOutcome outcome, {
    required DateTime startedAt,
  }) {
    final time = '${_pad2(startedAt.hour)}:${_pad2(startedAt.minute)}';
    final elapsed =
        '${(_now().difference(startedAt).inMilliseconds / 1000).toStringAsFixed(1)}s';
    final fetched = <String>[
      if (outcome.examChecked) '考试 ${outcome.fetchedExams}',
      if (outcome.scoreChecked) '成绩 ${outcome.fetchedScores}',
    ];
    if (outcome.succeeded) {
      final total = outcome.newExams + outcome.newScores;
      return [
        time,
        if (fetched.isEmpty) '未查询' else '抓到 ${fetched.join(' / ')}',
        total == 0 ? '无新增' : '新增 $total',
        if (outcome.dormStatus == DormEnergyBackgroundStatus.updated)
          '电费已更新'
        else if (outcome.dormStatus == DormEnergyBackgroundStatus.failed)
          '电费刷新失败',
        elapsed,
      ].join('  ');
    }
    return [
      time,
      outcome.failure.name,
      if (outcome.message.isNotEmpty) outcome.message,
      elapsed,
    ].join('  ');
  }

  String _pad2(int value) => value.toString().padLeft(2, '0');

  /// 是不是开发包。
  ///
  /// 判据：本地 debug 运行（`kDebugMode`），或版本名里带 `-dev`（dev 包的版本名
  /// 形如 `1.1.8-dev.20260928.ab12cd`，由 dev 构建流水线生成）。正式包两者都不满足。
  static bool? _devBuildCached;

  /// 默认判定：给构造器的 [devBuildProbe] 用（顶层/静态，才能出现在初始化列表里）。
  static Future<bool> _isDevBuildDefault() async {
    final cached = _devBuildCached;
    if (cached != null) return cached;
    var dev = kDebugMode;
    if (!dev) {
      try {
        final info = await PackageInfo.fromPlatform();
        dev = info.version.contains('-dev');
      } catch (_) {
        // 读不到版本就当正式包：宁可少发一条记录，也不要在正式包里弹通知。
        dev = false;
      }
    }
    _devBuildCached = dev;
    return dev;
  }

  /// 把本次运行写进运行日志（失败也不影响同步结果）。
  Future<void> _recordRun(
    BackgroundSyncOutcome outcome, {
    required DateTime startedAt,
  }) async {
    try {
      await _runLog.append(
        BackgroundSyncRunRecord(
          at: startedAt,
          failure: outcome.failure,
          message: outcome.message,
          examChecked: outcome.examChecked,
          scoreChecked: outcome.scoreChecked,
          newExams: outcome.newExams,
          newScores: outcome.newScores,
          durationMs: _now().difference(startedAt).inMilliseconds,
        ),
      );
    } catch (_) {
      // 日志写不进去不影响同步本身。
    }
  }

  Future<BackgroundSyncOutcome> _execute({required DateTime started}) async {
    // 1) 协议都没同意时 App 本身不可用，不该替用户发出任何教务请求。
    final agreed = await _readBool(
      LocalSettingsRepository.userAgreementAcceptedKey,
    );
    if (agreed != true) {
      return BackgroundSyncOutcome(
        failure: BackgroundSyncFailure.signedOut,
        ranAt: started,
        message: '尚未同意使用协议',
      );
    }

    // 2)「后台检查考试 / 成绩」是两个**各自 opt-in 的开关**（默认关）：用户没在
    //    界面上打开就不算同意，一项都不查。两项都关就没有任何事可做——放在登录
    //    之前，连一次教务请求都不发。
    final examEnabled =
        await _readBool(
          LocalSettingsRepository.backgroundExamCheckEnabledKey,
        ) ??
        false;
    final scoreEnabled =
        await _readBool(
          LocalSettingsRepository.backgroundScoreCheckEnabledKey,
        ) ??
        false;
    final dormMemos = await _dormEnergy?.readMemos() ?? const [];
    if (!examEnabled && !scoreEnabled && dormMemos.isEmpty) {
      return BackgroundSyncOutcome(
        failure: BackgroundSyncFailure.disabled,
        ranAt: started,
        // 此处 message 留空：记录页的标题已经写清"后台检查未开启，请先启用
        // 至少一项检查"，再来一句短的只是重复。
        message: '',
      );
    }

    // 3) 恢复本地账号信息（只读存档，不联网）。
    final needsChecks = examEnabled || scoreEnabled;
    final hasNanjingDorm = dormMemos.any(
      (memo) => memo.campus == DormEnergyCampus.nanjing,
    );
    final needsAccount = needsChecks || hasNanjingDorm;
    await _account.restore();
    if (needsAccount && !_account.canResumeSession) {
      // 用户已退出登录：静默结束，等他重新登录后再由界面重新注册任务。
      // 江阴电费只认宿舍号，不依赖账号会话，可以继续。
      return BackgroundSyncOutcome(
        failure: BackgroundSyncFailure.signedOut,
        ranAt: started,
        message: '本地未保存账号信息',
      );
    }

    // 4) 当前学期：读本地缓存即可，不必为了它再打一次教务处。
    //    只有考试 / 成绩需要学期；纯江阴电费刷新不依赖学期。
    final semester = await _readSemester();
    if (needsChecks && semester.isEmpty) {
      return BackgroundSyncOutcome(
        failure: BackgroundSyncFailure.missingSemester,
        ranAt: started,
        message: '本地还没有学期信息',
      );
    }

    // 5) 恢复登录态：优先复用本地会话，失效时用保存的账号密码静默重登。
    //    需要验证码 / 密码失效时 login 返回 false —— 静默结束，不弹窗、不重试。
    //    江阴电费只需要宿舍号，不需要教务登录；南京电费复用同一份 CAS。
    final needsLogin = needsChecks || hasNanjingDorm;
    if (needsLogin) {
      _api.silentReloginCredentialsProvider = () {
        if (!_account.hasSavedCredentials) return null;
        return SilentReloginCredentials(
          username: _account.savedUsername!,
          password: _account.savedPassword!,
          isGraduateAccount: _account.isGraduateAccount,
        );
      };
      final loggedIn = await _loginQuietly();
      if (!loggedIn) {
        return BackgroundSyncOutcome(
          failure: BackgroundSyncFailure.sessionUnavailable,
          ranAt: started,
          message: '无法静默恢复登录',
        );
      }
    }

    // 6) 查考试。jitter=true：后台请求用户看不见，沿用既有的 3~5s 错峰。
    //    所有后台请求都进 _requests（统一队列 + 间隔），避免和成绩 / 电费
    //    同时挤在一卡通和教务的会话上。
    if (examEnabled) {
      final examOutcome = await _requests.run(
        () => _syncExams(semester: semester, started: started),
      );
      if (examOutcome != null) return examOutcome;
    }

    // 7) 查成绩。
    if (scoreEnabled) {
      final scoreOutcome = await _requests.run(
        () => _syncScores(started: started),
      );
      if (scoreOutcome != null) return scoreOutcome;
    }

    // 8) 刷新已记住的宿舍电费。由 refresher 自己按每天两个时段节流，
    //    因此每 15 分钟的后台唤醒不会真的发两次以上的请求。
    DormEnergyBackgroundOutcome? dormOutcome;
    if (_dormEnergy != null) {
      dormOutcome = await _requests.run(() => _dormEnergy.refreshIfDue());
    }
    final failures = dormOutcome?.message ?? '';
    final allFailed =
        dormOutcome?.status == DormEnergyBackgroundStatus.failed;
    final hasPartialFailure =
        !allFailed && failures.isNotEmpty && dormOutcome?.updated == true;
    final dormFailedOnly = !needsChecks && (allFailed || hasPartialFailure);
    final dormMessage = failures.isEmpty
        ? ''
        : (allFailed ? '电费刷新失败：$failures' : '部分电费刷新失败：$failures');
    return BackgroundSyncOutcome(
      failure: dormFailedOnly
          ? BackgroundSyncFailure.server
          : BackgroundSyncFailure.none,
      ranAt: started,
      message: dormMessage,
      examChecked: examEnabled,
      scoreChecked: scoreEnabled,
      fetchedExams: examEnabled ? _fetchedExams : 0,
      fetchedScores: scoreEnabled ? _fetchedScores : 0,
      newExams: _newExams,
      newScores: _newScores,
      dormStatus: dormOutcome?.status,
      dormMessage: dormOutcome?.message ?? '',
    );
  }

  int _newExams = 0;
  int _newScores = 0;

  /// 本次抓到的条数（开发版记录用，见 [_traceRunIfDevBuild]）。
  int _fetchedExams = 0;
  int _fetchedScores = 0;

  Future<bool> _loginQuietly() async {
    final username = _account.resumableUsername;
    if (username == null) return false;
    try {
      // 扫码登录只有学号、没有密码：空密码交给请求层，它会先尝试复用本地会话。
      return await _api.login(
        username: username,
        password: _account.savedPassword ?? '',
        isGraduateAccount: _account.isGraduateAccount,
      );
    } catch (error) {
      // 登录过程本身出错（网络、页面改版）同样静默：记分类，交给下一轮。
      _diagnostics?.addAction(
        '后台同步  登录失败',
        detail: '$_tag ${_classify(error).name}',
        isError: true,
      );
      return false;
    }
  }

  /// 同步考试安排；返回 null 表示可以继续下一步（查成绩）。
  Future<BackgroundSyncOutcome?> _syncExams({
    required String semester,
    required DateTime started,
  }) async {
    final previous = await _readExams();
    List<ExamEntry> latest;
    try {
      latest = await _api.fetchExams(semesterName: semester, jitter: true);
    } catch (error) {
      return _failed(error, started: started, step: '考试');
    }

    // 空列表保护：教务偶发返回空页时，绝不能把本地已有的考试抹掉。
    // 只有"本地本来就是空的"或"确实查到了数据"才覆盖存档。
    if (latest.isEmpty && previous.isNotEmpty) {
      _diagnostics?.addAction(
        '后台同步  考试返回空列表',
        detail: '$_tag 本地有 ${previous.length} 条，未覆盖',
        isError: false,
      );
      return BackgroundSyncOutcome(
        failure: BackgroundSyncFailure.server,
        ranAt: started,
        message: '考试查询返回空列表，已保留本地数据',
      );
    }

    _fetchedExams = latest.length;
    // 教务可能在考试结束后不再返回该场；保留已考完的旧记录，列表里弱化
    // 展示，而不是让它们随下一次刷新消失。前台刷新走同一份合并逻辑。
    await _writeExams(
      LocalExamsRepository.mergeRetainedPastExams(
        previous: previous,
        latest: latest,
        semesterName: semester,
        now: _now(),
      ),
    );

    // 只挑"还没发过通知"的：同一条考试/成绩不会因为每 15 分钟跑一次就重复弹通知。
    // 这里**刻意不登记"已弹窗"**——用户还没打开 App，进 App 时仍会贴脸提醒一次。
    final pending = await _alerts.pendingExamNotifications(latest);
    if (pending.isEmpty) {
      return null;
    }
    // 区分「新增一场考试」与「已排好的考试改了时间 / 地点」：
    // 两者都值得提醒，但文案不同——把调整说成"新考试"会让人以为多了一门。
    final diff = _diffExams(pending, previous);
    final notified = await _notifyExams(diff);
    if (notified) {
      // 通知真的发出去了才登记"已通知"：权限被拒时下次还会再试一次。
      await _alerts.markExamsNotified(pending);
    }
    _newExams = pending.length;
    return null;
  }

  /// 用户有没有允许发**考试**的系统通知。
  ///
  /// 关掉之后后台**照常同步**（数据照样写回本地、进 App 照样弹窗），
  /// 只是不往通知栏推——不想被打扰的人不必为此放弃后台检查。
  Future<bool> _examNotificationsAllowed() async =>
      await _readBool(
        LocalSettingsRepository.examAlertNotificationEnabledKey,
      ) ??
      true;

  /// 用户有没有允许发**成绩**的系统通知（与考试各自独立）。
  Future<bool> _scoreNotificationsAllowed() async =>
      await _readBool(
        LocalSettingsRepository.scoreAlertNotificationEnabledKey,
      ) ??
      true;

  Future<bool> _notifyExams(_ExamDiff diff) async {
    if (diff.added.isEmpty && diff.updated.isEmpty) return false;
    if (!await _examNotificationsAllowed()) return false;
    final updatedOnly = diff.added.isEmpty;
    final entries = updatedOnly ? diff.updated : diff.added;
    final teacherOf = await _teacherLookup();
    final ok = await _notifications.notifyExams(
      entries,
      updated: updatedOnly,
      teacherOf: teacherOf,
    );
    // 新增与调整同时存在时，调整这一批单独再发一条（不同 id，不互相覆盖）。
    if (!updatedOnly && diff.updated.isNotEmpty) {
      await _notifications.notifyExams(
        diff.updated,
        updated: true,
        teacherOf: teacherOf,
      );
    }
    return ok;
  }

  /// 同步成绩；返回 null 表示本次同步成功完成。
  Future<BackgroundSyncOutcome?> _syncScores({
    required DateTime started,
  }) async {
    final previous = await _readScores();
    List<ScoreEntry> latest;
    try {
      latest = await _api.fetchScores(jitter: true);
    } catch (error) {
      return _failed(error, started: started, step: '成绩');
    }

    if (latest.isEmpty && previous.isNotEmpty) {
      _diagnostics?.addAction(
        '后台同步  成绩返回空列表',
        detail: '$_tag 本地有 ${previous.length} 条，未覆盖',
        isError: false,
      );
      return BackgroundSyncOutcome(
        failure: BackgroundSyncFailure.server,
        ranAt: started,
        message: '成绩查询返回空列表，已保留本地数据',
      );
    }

    latest = carryRetainedScores(latest, previous);
    _fetchedScores = latest.length;
    await _writeScores(latest);

    // 不看学期、不看分数排名：整张表相对上次多了什么、少了什么，就是变动。
    // 快照归属本次查询所用账号的学号：异步写入时即使账号已切换，也不会把
    // 上一个学号的成绩写进新学号的分档。
    final studentId = _account.lastLoginStudentId ?? '';
    final changes = await _alerts.pendingScoreChanges(
      latest,
      slot: ScoreAlertSlot.notification,
      studentId: studentId,
    );
    if (changes.isEmpty) {
      return null;
    }

    var ok = false;
    if (await _scoreNotificationsAllowed()) {
      ok = await _notifications.notifyScoreChanges(changes);
    }
    if (ok) {
      await _alerts.markScoreChangesHandled(
        latest,
        slot: ScoreAlertSlot.notification,
        studentId: studentId,
      );
    }
    _newScores = changes.fold<int>(
      0,
      (sum, change) => sum + change.added.length,
    );
    return null;
  }

  /// 把一次查询异常翻译成结果（不抛给上层）。
  BackgroundSyncOutcome _failed(
    Object error, {
    required DateTime started,
    required String step,
  }) {
    final failure = _classify(error);
    return BackgroundSyncOutcome(
      failure: failure,
      ranAt: started,
      message: '$step查询失败：$failure',
    );
  }

  /// 网络类 → 可重试；会话失效 / 业务错误 → 不重试。
  ///
  /// 验证码、密码错误、页面改版都属于"再试一次也不会变"的失败，
  /// 反复重放还可能触发学校风控，因此一律不重试。
  BackgroundSyncFailure _classify(Object error) {
    if (error is SessionExpiredException) {
      return BackgroundSyncFailure.sessionUnavailable;
    }
    if (error is FormatException) {
      return BackgroundSyncFailure.parse;
    }
    if (looksLikeNetworkFailure(error.toString())) {
      return BackgroundSyncFailure.network;
    }
    return BackgroundSyncFailure.server;
  }

  /// 错误信息里的一句结论：去掉异常类名前缀，也不拼接任何凭据。
  String _safeMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  Future<void> _persist(BackgroundSyncOutcome outcome) async {
    final current = await _state.read();
    await _state.write(
      current.copyWith(
        lastRunAt: outcome.ranAt,
        lastExamSyncAt: outcome.examChecked ? outcome.ranAt : null,
        lastScoreSyncAt: outcome.scoreChecked ? outcome.ranAt : null,
        failure: outcome.failure,
        message: outcome.message,
        newExams: outcome.newExams,
        newScores: outcome.newScores,
        studentId: _account.lastLoginStudentId ?? current.studentId,
      ),
    );
  }

  /// 只写必要的一条：发生了什么，不含任何名单 / 凭据。
  void _log(BackgroundSyncOutcome outcome) {
    final detail = switch (outcome.failure) {
      BackgroundSyncFailure.none =>
        'success（考试 ${outcome.newExams}  成绩 ${outcome.newScores}）',
      BackgroundSyncFailure.sessionUnavailable => 'session expired',
      BackgroundSyncFailure.network => 'network unavailable',
      BackgroundSyncFailure.timeout => 'timeout',
      BackgroundSyncFailure.disabled => 'disabled',
      BackgroundSyncFailure.signedOut => 'signed out',
      _ => outcome.failure.name,
    };
    final dormDetail = switch (outcome.dormStatus) {
      DormEnergyBackgroundStatus.updated => '  电费已更新',
      DormEnergyBackgroundStatus.failed => '  电费失败',
      _ => '',
    };
    _diagnostics?.addAction(
      '后台同步',
      detail: '$_tag $detail$dormDetail',
      isError:
          !outcome.succeeded &&
          outcome.failure != BackgroundSyncFailure.disabled,
    );
  }

  Future<bool?> _readBool(String key) async {
    final prefs = await _storage.open();
    return prefs.getBool(key);
  }

  Future<String> _readSemester() async {
    final prefs = await _storage.open();
    return prefs
            .getString(LocalScheduleRepository.semesterStorageKey)
            ?.trim() ??
        '';
  }

  /// 后台通知用的任课教师查询：读课表同步落盘的「学期 → 课程号 → 教师」，
  /// 研究生考试没有课程号，再读当前学期课表缓存按课程名回退。
  ///
  /// 后台进程拿不到前台 ViewModel 的内存数据，只能直接读同一份存档；存档
  /// 损坏或没有记录时返回 null，通知照常发，只是不带教师。
  Future<String? Function(ExamEntry)> _teacherLookup() async {
    Map<String, Map<String, String>> bySemester = const {};
    var currentSemester = '';
    var courses = const <CourseBlockData>[];
    try {
      final prefs = await _storage.open();
      currentSemester =
          prefs.getString(LocalScheduleRepository.semesterStorageKey)?.trim() ??
          '';
      final raw = prefs.getString(CourseTeacherRepository.storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          bySemester = {
            for (final semester in decoded.entries)
              if (semester.value is Map)
                semester.key.toString(): {
                  for (final item in (semester.value as Map).entries)
                    item.key.toString(): item.value.toString(),
                },
          };
        }
      }
      final rawCourses = prefs.getString(
        LocalScheduleRepository.onlineCoursesStorageKey,
      );
      if (rawCourses != null && rawCourses.trim().isNotEmpty) {
        final decodedCourses = jsonDecode(rawCourses);
        if (decodedCourses is List) {
          courses = [
            for (final item in decodedCourses)
              if (item is Map)
                CourseBlockData.fromJson(Map<String, dynamic>.from(item)),
          ];
        }
      }
    } catch (_) {
      // 对照表或课表缓存坏了不影响考试通知本身。
    }
    return (ExamEntry exam) => lookupExamTeacher(
      teacherOfCode: (semester, code) {
        final key = semester.trim();
        final courseCode = code.trim();
        if (key.isEmpty || courseCode.isEmpty) return null;
        final teacher = bySemester[key]?[courseCode]?.trim() ?? '';
        return teacher.isEmpty || teacher == '未知' ? null : teacher;
      },
      currentSemester: currentSemester,
      currentCourses: courses,
      exam: exam,
    );
  }

  Future<List<ExamEntry>> _readExams() async {
    final prefs = await _storage.open();
    final raw = prefs.getString(LocalExamsRepository.storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final item in list)
          ExamEntry.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
    } catch (_) {
      // 存档坏了就当作没有历史：最坏的结果是多提醒一次。
      return const [];
    }
  }

  Future<void> _writeExams(List<ExamEntry> exams) async {
    final prefs = await _storage.open();
    await prefs.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([for (final entry in exams) entry.toJson()]),
    );
  }

  Future<List<ScoreEntry>> _readScores() async {
    final prefs = await _storage.open();
    final raw = prefs.getString(LocalScoresRepository.storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final item in list)
          ScoreEntry.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeScores(List<ScoreEntry> scores) async {
    final prefs = await _storage.open();
    await prefs.setString(
      LocalScoresRepository.storageKey,
      jsonEncode([for (final entry in scores) entry.toJson()]),
    );
  }
}

/// 待提醒的考试按「新增 / 调整」分开。
typedef _ExamDiff = ({List<ExamEntry> added, List<ExamEntry> updated});

/// 一场考试的"身份"：课程号优先，课程号为空才退回课程名。
///
/// 教务没有给考试 ID。课程号是唯一稳定的标识——`kcdg.njust.store` 的全量课程
/// 清单里 12,990 个课程号没有一个对应两个课名，反过来 2,056 个课名对应多个
/// 课程号，所以「同名不同课」很常见、「同号不同名」不存在。
///
/// 课程名**不进身份串**：同一门课在教务各处的写法会在 `（Ⅰ）` / `(I)`、
/// `【英】` / `[英]` 之间摇摆，把课名拼进去等于让排版差异参与判定——课名改个
/// 写法，这场考试就会被当成"新增"，重新弹一次提醒。课程号为空（少部分课程
/// 没有）时才退回课名，此时宁可判得粗一点也不能漏提醒。
///
/// 时间、地点、座位同样**不进身份**：它们变了才叫调整，否则会误判成一场新考试。
String _examIdentity(ExamEntry exam) {
  final code = exam.courseCode.trim();
  return code.isEmpty ? exam.courseName.trim() : code;
}

_ExamDiff _diffExams(List<ExamEntry> pending, List<ExamEntry> previous) {
  final previousByIdentity = {
    for (final exam in previous) _examIdentity(exam): exam,
  };
  final added = <ExamEntry>[];
  final updated = <ExamEntry>[];
  for (final exam in pending) {
    final old = previousByIdentity[_examIdentity(exam)];
    if (old == null) {
      added.add(exam);
      continue;
    }
    final changed =
        old.examTime.trim() != exam.examTime.trim() ||
        old.examRoom.trim() != exam.examRoom.trim() ||
        old.seatNumber.trim() != exam.seatNumber.trim();
    if (changed) {
      updated.add(exam);
    }
    // 完全相同的情况理论上不会出现：ExamScoreAlertService 的 key 已含
    // 时间地点，完全一致会被判为"提示过"。
  }
  return (added: added, updated: updated);
}
