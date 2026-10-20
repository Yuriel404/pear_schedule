library;

/// 后台任务的注册 / 取消入口。
///
/// Android 走 WorkManager（`_io`），其余平台是空实现（`_stub`）：
/// 后台周期检查是原生端才有的能力，不该在 Web / 桌面上偷偷联网。
export 'background_sync_scheduler_io.dart'
    if (dart.library.js_interop) 'background_sync_scheduler_stub.dart';
