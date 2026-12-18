import '../repositories/account_repository.dart';
import '../services/diagnostic_log.dart';
import '../services/diagnostic_store.dart';
import '../services/exam_score_alerts.dart';
import '../services/njust_jwc_service.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';
import '../services/session_persistence.dart';
import 'background_sync_service.dart';
import 'background_sync_state.dart';
import 'dorm_energy_background_refresher.dart';

/// 在后台 isolate 里装配一次同步所需的全部依赖。
///
/// 后台跑在没有界面的 isolate 里，拿不到 `AppScope`，只能照着
/// `AppDependencies` 的装配方式重新搭一份**最小集合**：只要登录、查询、
/// 去重、通知与存档，不碰课表、蹭课、更新这些与后台无关的部分。
///
/// 装配顺序与前台保持一致（会话持久化 → 账号 → 提醒 → 通知），
/// 这样两边的行为不会有微妙差异。
Future<BackgroundSyncService> createBackgroundSyncService() async {
  final storage = SharedPreferencesService();
  await storage.open();
  final diagnostics = DiagnosticLog(storage, createDiagnosticStore(storage));
  // 诊断日志默认是关的；restore 之后若用户开过，后台这条链路才会落盘。
  // 读不到也不影响同步本身。
  await _restoreQuietly(diagnostics);
  final api = NjustJwcService(
    diagnostics: diagnostics,
    sessionPersistence: PreferencesSessionPersistence(storage),
  );
  final account = LocalAccountRepository(api, storage);
  final sessionPersistence = PreferencesSessionPersistence(storage);
  return BackgroundSyncService(
    storage: storage,
    api: api,
    account: account,
    alerts: ExamScoreAlertService(
      storage,
      studentIdProvider: () => account.lastLoginStudentId,
    ),
    notifications: AppNotificationService(
      diagnostics: diagnostics,
      requestPermissionWhenNeeded: false,
    ),
    state: BackgroundSyncStateStore(storage),
    diagnostics: diagnostics,
    dormEnergy: DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: sessionPersistence,
      diagnostics: diagnostics,
    ),
  );
}

Future<void> _restoreQuietly(DiagnosticLog log) async {
  try {
    await log.restore();
  } catch (_) {
    // 诊断只是旁路，读不出来就不记日志，照常同步。
  }
}
