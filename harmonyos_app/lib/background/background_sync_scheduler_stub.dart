import 'background_sync_config.dart';

/// 非原生平台（Web / 桌面）的空实现。
///
/// 这些平台没有系统级后台调度：Web 端页面刷新即最新，桌面端也不该偷偷联网。
/// 保留同名空实现，是为了让上层（条件导入）不必到处判平台。
Future<void> initializeBackgroundSync() async {}

Future<void> registerBackgroundSync() async {}

Future<void> cancelBackgroundSync() async {}

void backgroundSyncDispatcher() {}

void ensureBackgroundFlutterBinding() {}

/// 让 stub 与 io 实现一样"用到"公共常量，避免分析器报未使用的 import。
const String stubBackgroundSyncTaskName = backgroundSyncTaskName;
