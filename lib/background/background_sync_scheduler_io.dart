import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../app/runtime_support.dart';
import 'background_sync_bootstrap.dart';
import 'background_sync_config.dart';

/// 初始化 WorkManager（只需一次，重复调用是安全的）。
///
/// [callbackDispatcher] 必须是**顶层函数**：它跑在独立的 Dart isolate 里，
/// 闭包与实例方法都会因为 isolate 无法回调而失效。
///
/// 桌面端直接返回：`workmanager` 只有 Android / iOS 实现，条件导入区分不了
/// Web 与桌面，会照常走到这里来调一个不存在的方法。判断收在
/// [RuntimeSupport.supportsBackgroundSync] 一处，三个函数共用。
Future<void> initializeBackgroundSync() async {
  if (!RuntimeSupport.supportsBackgroundSync) return;
  await Workmanager().initialize(backgroundSyncDispatcher);
}

/// 注册（或确认）周期任务。
///
/// 用 [ExistingWorkPolicy.keep]：任务已经存在时保持原样，不会每次启动 App
/// 都重新排一次——否则"首次执行时间"会被无限往后推，任务可能永远跑不到。
Future<void> registerBackgroundSync() async {
  if (!RuntimeSupport.supportsBackgroundSync) return;
  await Workmanager().registerPeriodicTask(
    backgroundSyncTaskName,
    backgroundSyncTaskName,
    frequency: backgroundSyncInterval,
    // flex 让系统在周期末尾这段时间里自己挑个省电的时刻跑；不给 flex 的话
    // 系统会尽量贴近"每 15 分钟"，反而更耗电、也更可能被限制。
    flexInterval: const Duration(minutes: 5),
    // 只在有网络时才跑：没网时的执行注定失败，白白唤醒一次系统。
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    // 任务失败后的退避重试；上限由系统掌握，不会无限重试。
    backoffPolicy: BackoffPolicy.exponential,
    backoffPolicyDelay: const Duration(minutes: 10),
  );
}

/// 取消周期任务（用户关闭后台检查、退出登录时调用）。
///
/// 只取消调度，不碰任何考试 / 成绩数据。
Future<void> cancelBackgroundSync() async {
  if (!RuntimeSupport.supportsBackgroundSync) return;
  await Workmanager().cancelByUniqueName(backgroundSyncTaskName);
}

/// WorkManager 的回调入口（顶层函数 + vm:entry-point，缺一不可）。
///
/// 这里**只做转接**：真正的事情在 [BackgroundSyncService] 里。把业务逻辑
/// 堆在回调里既没法测试，也会让 isolate 出现异常时难以定位。
@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  ensureBackgroundFlutterBinding();
  Workmanager().executeTask((task, inputData) async {
    if (task != backgroundSyncTaskName) {
      // 不是我们的任务：当作成功，别让系统为它重试。
      return true;
    }
    try {
      final service = await createBackgroundSyncService();
      final outcome = await service.run();
      // 返回 true = 本次结束，false = 让系统按退避策略重试一次。
      // 只有网络类失败与超时会走到 false，其余失败都安全结束。
      return !outcome.shouldRetry;
    } catch (_) {
      // 兜底：任何漏出来的异常都按"本次结束"处理，绝不无限重试。
      return true;
    }
  });
}

/// 后台 isolate 里也能拿到 Flutter 插件（SharedPreferences / 通知）的前提。
///
/// WorkManager 拉起的是一个独立的 FlutterEngine，插件需要绑定已初始化。
void ensureBackgroundFlutterBinding() {
  WidgetsFlutterBinding.ensureInitialized();
}
