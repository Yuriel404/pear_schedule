import 'package:flutter/widgets.dart';

/// 遥测（Clarity）的接入点——**Web 及其他平台的空实现**。
///
/// 原生端（Android / iOS）的真实实现在 `telemetry_gate_io.dart`，由 `app.dart`
/// 用 `if (dart.library.io)` 条件导入选择。Web 端取这一份：不包裹任何 widget。
///
/// 为什么必须拆成两个文件：Clarity 的 SDK 依赖 `dart:io`（或至少在 Web 上需要
/// 完全不同的初始化方式），而 Dart 的 import 是编译期解析的，没法用运行时平台
/// 判断绕开，只能靠条件导入把依赖整体排除在 Web 构建之外。
///
/// Firebase 已整体停用（原因与恢复方式见 `telemetry_gate_io.dart` 顶部注释），
/// 本文件不再有「读授权 / 初始化」两个入口——授权只影响 Clarity，由
/// [TelemetryGate] 这一层落地。
class TelemetryGate extends StatelessWidget {
  const TelemetryGate({super.key, required this.enabled, required this.child});

  /// 用户是否已明确允许数据收集。
  final bool enabled;

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
