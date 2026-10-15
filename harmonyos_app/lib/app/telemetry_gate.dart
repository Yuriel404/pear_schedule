import 'package:flutter/widgets.dart';

/// 遥测（Clarity + Firebase）的接入点——**Web 及其他平台的空实现**。
///
/// 原生端（Android / iOS）的真实实现在 `telemetry_gate_io.dart`，由 `main.dart`
/// 用 `if (dart.library.io)` 条件导入选择。Web 端取这一份：不读授权、不初始化
/// 任何 SDK、也不包裹任何 widget。
///
/// 为什么必须拆成两个文件：Clarity 与 Firebase 的 SDK 都依赖 `dart:io`（或至少
/// 在 Web 上需要完全不同的初始化方式），而 Dart 的 import 是编译期解析的，
/// 没法用运行时平台判断绕开，只能靠条件导入把依赖整体排除在 Web 构建之外。
///
/// 本文件同时是**授权开关的唯一入口**：三条契约
/// 1. [readDataCollectionConsent] 决定启动时是否初始化遥测；
/// 2. [TelemetryGate] 在用户随时开关时动态生效；
/// 3. 未授权时：Clarity 与 Firebase 都不初始化，零采集、零上报。
Future<bool> readDataCollectionConsent() async => false;

/// 按用户授权初始化遥测。未授权时不产生任何网络请求。
Future<void> initTelemetry(bool enabled) async {}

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
