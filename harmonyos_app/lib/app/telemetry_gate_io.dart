import 'dart:async';
import 'dart:io' show Platform;

import 'package:clarity_flutter/clarity_flutter.dart';
import 'package:flutter/widgets.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Firebase 已彻底移除（2026-10）
//
// 鸿蒙子工程不再包含 firebase_core / firebase_analytics / firebase_crashlytics：
// pubspec 依赖、firebase_options.dart 与全部初始化 / 采集代码均已删除。原因是
// Firebase 关键域名在中国大陆不可达，且 Firebase 没有 OHOS 实现。
//
// 原生端遥测只剩 Clarity（Android / iOS）；鸿蒙端 Platform 不是 Android/iOS，
// 因此这里实际不会初始化任何遥测，保留本文件只是让跨平台代码继续编译。
// ─────────────────────────────────────────────────────────────────────────────

/// Clarity 项目 ID（clarity.microsoft.com 项目设置里那个）。
///
/// 不是密钥：它要随客户端一起分发，抓包就能看到，所以直接写在代码里。
const String _clarityProjectId = 'yu11c22alm';

/// 编译期总开关：`--dart-define=TELEMETRY_ENABLED=false` 可整体停用遥测。
const bool _telemetryBuilt = bool.fromEnvironment(
  'TELEMETRY_ENABLED',
  defaultValue: true,
);

/// Clarity 支持 Android / iOS（与 SDK 的 pubspec 声明一致）。
bool get _claritySupported =>
    _telemetryBuilt && (Platform.isAndroid || Platform.isIOS);

/// 授权状态变化时即时生效（设置页开关 / 首次启动弹窗）。
///
/// - 打开：恢复 Clarity；
/// - 关闭：立即暂停 Clarity。**已上报的数据无法撤回**，这一点在界面文案里已向
///   用户说明。
Future<void> applyTelemetryConsent(bool enabled) async {
  if (!_claritySupported) return;
  if (enabled) {
    Clarity.resume();
  } else {
    Clarity.pause();
  }
}

/// 按当前授权决定是否把应用包进 [ClarityWidget]。
///
/// 未授权时**直接返回 [child]，Clarity 连初始化都不会发生**——这比「先初始化
/// 再暂停」更干净：初始化本身就要联网拉远端配置并建立会话。
///
/// 授权状态在运行中变化时，本 widget 会被重建：从无到有时插入 [ClarityWidget]
/// 触发初始化；从有到无时被移除，配合 [applyTelemetryConsent] 里的
/// `Clarity.pause()` 停止采集。
class TelemetryGate extends StatefulWidget {
  const TelemetryGate({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<TelemetryGate> createState() => _TelemetryGateState();
}

class _TelemetryGateState extends State<TelemetryGate> {
  @override
  void initState() {
    super.initState();
    unawaited(applyTelemetryConsent(widget.enabled));
  }

  @override
  void didUpdateWidget(TelemetryGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      unawaited(applyTelemetryConsent(widget.enabled));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || !_claritySupported) return widget.child;
    return ClarityWidget(
      app: widget.child,
      clarityConfig: ClarityConfig(
        projectId: _clarityProjectId,
        // 恒为 Verbose，**不要**按 kReleaseMode 手动降级。
        //
        // release 下出不出声由 SDK 自己判断：只有「非 debug 构建 + 未开
        // CLARITY_RELEASE_LOGGING + level ≤ Error」三条同时成立才降级为 None。
        // 于是：flutter run / debug 包 → 输出 [Clarity] 日志；release 包默认静默；
        // release + --dart-define=CLARITY_RELEASE_LOGGING=true → 照常输出。
        // 若写成 `kReleaseMode ? None : Verbose`，最后那种排查场景会被一并掐死。
        logLevel: LogLevel.Verbose,
      ),
    );
  }
}
