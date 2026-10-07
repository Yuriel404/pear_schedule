import 'package:flutter/widgets.dart';

/// Clarity（会话回放 / 热图）的接入点——**Web 及其他平台的空实现**。
///
/// 直接原样返回 [app]，不做任何包装。
///
/// 真正把应用套进 `ClarityWidget` 的是 `clarity_wrapper_io.dart`，由 `main.dart`
/// 用 `if (dart.library.io)` 条件导入选择：原生端取那一份，Web 端取这一份。
///
/// 为什么必须拆成两个文件：`clarity_flutter` 内部有十几个文件
/// `import 'dart:io'`（session_manager、file_store、clarity_platform、
/// host_info 等），Web 端一旦编译到它就报
/// "Dart library 'dart:io' is not available on this platform"。
/// 而 Dart 的 import 是编译期解析的，**没法用运行时平台判断绕开**，
/// 只能靠条件导入把这份依赖整个排除在 Web 构建之外。
Widget wrapWithClarity(Widget app) => app;
