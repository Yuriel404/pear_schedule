/// Firebase 的初始化入口——**Web 及其他平台的空实现**。
///
/// Web 端取这一份（由 `main.dart` 用 `if (dart.library.io)` 条件导入选择），
/// 什么都不做、直接返回。原因与 `clarity_wrapper.dart` 一样：`firebase_core`
/// 与 `firebase_crashlytics` 在 Web 上要么没有实现、要么要额外的 SDK 配置，
/// 而 import 是编译期解析的，只能靠条件导入把依赖整体排除在 Web 构建之外。
///
/// 原生端（Android）的真实实现在 `firebase_bootstrap_io.dart`。
Future<void> initFirebase() async {}
