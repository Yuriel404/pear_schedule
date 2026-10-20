import 'package:flutter/widgets.dart';

/// 遥测（Clarity）的接入点——**Web 及其他平台的空实现**。
///
/// 原生端（Android / iOS）的真实实现在 `telemetry_gate_io.dart`，由 `app.dart`
/// 用 `if (dart.library.io)` 条件导入选择。Web 端取这一份：不初始化任何 SDK、
/// 也不包裹任何 widget。Firebase 已彻底移除，不再是遥测的一部分。
///
/// 契约只有一条：[TelemetryGate] 在用户随时开关数据收集时动态生效；未授权时
/// Clarity 不初始化，零采集、零上报。
///
/// 按当前授权决定是否把应用包进 Clarity。
///
/// Web 端没有遥测实现，原样返回 [child]。
class TelemetryGate extends StatelessWidget {
  const TelemetryGate({super.key, required this.enabled, required this.child});

  /// 用户是否已明确允许数据收集。
  final bool enabled;

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
