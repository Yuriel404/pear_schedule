import 'package:flutter/foundation.dart';

import '../models/dorm_energy_memo.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';
import '../services/exam_score_alerts.dart';
import '../services/preferences_service.dart';
import 'background_sync_run_log.dart';
import 'background_sync_scheduler.dart';
import 'background_sync_state.dart';

/// 后台任务的注册状态机：什么时候该注册，什么时候该取消。
///
/// 把这件事单独收在这里，是为了让"用户改开关 / 登录 / 退出 / 换号"这些
/// 分散在各处的动作都只需要一句 `sync()`，而不用各自记住
/// `Workmanager().register...` 该怎么调。
///
/// ## 规则
/// - 考试与成绩的后台检查都关掉 → 取消任务（不删任何考试 / 成绩数据）；
/// - 退出登录（本地凭据被清）→ 取消任务 + 清掉与账号相关的同步状态；
/// - 换号 → 先清状态再注册，避免 A 的"已提醒"记录串到 B 名下；
/// - 其余情况 → 注册（用 `ExistingWorkPolicy.keep`，重复调用不产生新任务）。
class BackgroundSyncController {
  BackgroundSyncController(
    this._settings,
    this._account,
    this._alerts, {
    PreferencesService? storage,
    BackgroundSyncRunLog? runLog,
    // 注册 / 取消这两个动作可注入：单元测试里换成计数器即可，
    // 不必真的去调 WorkManager（那需要平台通道）。
    Future<void> Function()? register,
    Future<void> Function()? cancel,
    // 后台周期检查是 **Android 的能力**：iOS 的 BGTaskScheduler 不提供可控的
    // 周期任务（只有系统自行决定的 background refresh），桌面与 Web 更没有。
    // 因此非 Android 平台一律不注册，避免出现"看起来在跑、其实跑不了"的行为。
    bool? supported,
  }) : _state = storage == null ? null : BackgroundSyncStateStore(storage),
       _register = register ?? registerBackgroundSync,
       _cancel = cancel ?? cancelBackgroundSync,
       _runLog =
           runLog ?? (storage == null ? null : BackgroundSyncRunLog(storage)),
       _supported =
           supported ?? (defaultTargetPlatform == TargetPlatform.android);

  final SettingsRepository _settings;
  final AccountRepository _account;
  final ExamScoreAlertService _alerts;
  final BackgroundSyncStateStore? _state;
  final BackgroundSyncRunLog? _runLog;
  final Future<void> Function() _register;
  final Future<void> Function() _cancel;
  final bool _supported;

  /// 本平台是否支持后台周期检查（Android 才是 true）。
  bool get supported => _supported;

  /// 按当前设置与保存的凭据对齐任务注册状态。
  Future<void> sync() async {
    if (!_supported) return;
    if (_account.isDemoSession) {
      await _cancel();
      return;
    }
    // 冷启动时 restore() 只恢复保存的凭据，内存会话尚未恢复；后台 isolate
    // 本身就会用这份凭据静默重登。因此这里不能要求 isLoggedIn，否则会在
    // 真正需要后台任务时把它取消。
    // 扫码登录没有密码，但学号 + 落盘会话可以静默续期，同样算「可用」。
    final usable = _account.canResumeSession;
    // 「后台检查考试 / 成绩」是两个各自 opt-in 的开关；宿舍电费则在用户
    // 选择「记住该宿舍」后加入后台任务。三者都关掉时没有可查的东西，连请求
    // 都不必发——直接把任务撤掉，等用户重新打开其中一项。
    final examEnabled = _settings.backgroundExamCheckEnabled;
    final scoreEnabled = _settings.backgroundScoreCheckEnabled;
    final dormMemos = _settings.dormEnergyMemos;
    final hasTarget = examEnabled || scoreEnabled || dormMemos.isNotEmpty;
    // 江阴电费只认宿舍号，不需要教务登录；南京电费复用 CAS，必须能恢复账号。
    final hasNanjingDorm = dormMemos.any(
      (memo) => memo.campus == DormEnergyCampus.nanjing,
    );
    final needsAccount = examEnabled || scoreEnabled || hasNanjingDorm;
    if (!hasTarget || (needsAccount && !usable)) {
      await _cancel();
      // 退出登录后与账号相关的状态一并清掉：下次登录的是别人时，
      // 不该留着上一个账号的"已提醒过"。
      if (needsAccount && !usable) await _clearAccountState();
      return;
    }
    await _resetIfAccountChanged();
    await _register();
  }

  /// 换号时清空：已读记录与同步状态都跟着账号走。
  ///
  /// 学号为空（老数据 / 尚未登录）时不猜、不清理，宁可保留现状。
  Future<void> _resetIfAccountChanged() async {
    final state = _state;
    final studentId = _account.lastLoginStudentId?.trim() ?? '';
    if (state == null || studentId.isEmpty) return;
    final previous = (await state.read()).studentId?.trim() ?? '';
    if (previous.isEmpty || previous == studentId) {
      // 首次登记：写上学号，之后换号才比对得出来。
      if (previous != studentId) {
        await state.write((await state.read()).copyWith(studentId: studentId));
      }
      return;
    }
    await _clearAccountState();
    await state.write((await state.read()).copyWith(studentId: studentId));
  }

  Future<void> _clearAccountState() async {
    // 已读记录与同步状态都清空；考试 / 成绩数据本体不清——退出登录不该
    // 把用户已经看到的考试安排删掉。
    await _alerts.reset();
    await _state?.clear();
    // 运行日志属于上一个账号，一并清掉。
    await _runLog?.clear();
  }
}
