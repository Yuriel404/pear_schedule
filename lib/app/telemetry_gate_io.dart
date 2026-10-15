import 'dart:async';
import 'dart:io' show Platform;

import 'package:clarity_flutter/clarity_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Firebase 已整体停用（2026-10，约定，勿顺手改回）
//
// 本项目**任何情况下都不再初始化 Firebase**（Analytics / Crashlytics）：
// - Dart 侧：initializeApp、采集开关（setXxxCollectionEnabled）与 Crashlytics
//   错误出口已全部删除，代码里不再出现任何 firebase_* 的调用；
// - 原生侧：`android/app/src/main/AndroidManifest.xml` 用 tools:node="remove"
//   去掉了 `com.google.firebase.provider.FirebaseInitProvider`，进程启动时连
//   FirebaseApp 都不会被创建（详见该文件里的注释）。
//
// 原因（2026-10 实测）：Firebase 的关键域名在中国大陆直连不可达——
// `firebaseinstallations.googleapis.com` 与 `firebaselogging.googleapis.com`
// 的 TCP 443 超时，直接后果是 Crashlytics 拿不到认证令牌
// （`IdManager.fetchTrueFid` 等 10 秒超时后放弃上报）、Google 服务框架自身
// 注册报 AUTHENTICATION_FAILED：国内用户既没有崩溃上报也没有统计，只留下
// 启动期的白等与注定失败的重试。同时本机代理的规则集会把统计域名
// （`app-measurement.com`）直接 REJECT，「挂代理就能用」同样不成立。
//
// SDK 保留：pubspec 的 firebase_core / firebase_analytics / firebase_crashlytics
// 依赖、`lib/firebase_options.dart`、Android 的 google-services 配置与三条采集
// meta-data 都原样留着。以后要用时把这里删掉的初始化逻辑从 git 历史取回，
// 并删掉 manifest 里那两行 provider 移除即可，不必重新接入。
//
// Clarity 不受影响：它是国内可用的会话回放（Android / iOS），仍按用户授权
// 初始化，是**原生端**唯一的遥测；网页端的统计另走百度统计与 Clarity 网页
// 脚本（见 telemetry_gate.dart）。
// ─────────────────────────────────────────────────────────────────────────────

/// Clarity 项目 ID（clarity.microsoft.com 项目设置里那个）。
///
/// 不是密钥：它要随客户端一起分发，抓包就能看到，所以直接写在代码里。
const String _clarityProjectId = 'yu11c22alm';

/// 编译期排查开关：`--dart-define=CLARITY_RELEASE_LOGGING=true` 强制打开 Clarity
/// 全量日志，**任何构建模式下生效**。
///
/// 名字与 SDK 内的同名 define 保持一致：release 包的默认静默本来就是 SDK 自己
/// 按 `shouldOverride`（非 debug + 未开这个开关 + 级别 ≤ Error → 降为 None）
/// 做的，我们显式传 Verbose 不为「让 release 出声」，只为把「开关打开时能看到
/// 完整日志」这条排查出路留住。
const bool _clarityReleaseLogging = bool.fromEnvironment(
  'CLARITY_RELEASE_LOGGING',
);

/// Clarity 日志级别策略（按构建模式分档）。
///
/// - debug：`Info`——保留 `Clarity activated!` 等关键行，丢掉逐帧的
///   `Ignoring RenderXxx` 洪水（实测十几秒刷出上百条，logcat 与应用内诊断
///   日志一起被冲垮，且毫无排障价值）；
/// - release / profile：`Error`——与 SDK 的 `shouldOverride` 组成双保险：
///   未开 [_clarityReleaseLogging] 时 SDK 自行降为 `None`，一个字符都不打；
/// - [_clarityReleaseLogging]：强制 `Verbose`——排查「release 包会话传不上去」
///   这类问题的唯一入口，勿删。
LogLevel get _clarityLogLevel {
  if (_clarityReleaseLogging) return LogLevel.Verbose;
  if (kReleaseMode || kProfileMode) return LogLevel.Error;
  return LogLevel.Info;
}

/// 编译期总开关：`--dart-define=TELEMETRY_ENABLED=false` 可整体停用遥测。
///
/// 用于「只是想验证包体」「在无 Clarity 凭据的环境构建」这类场景，不改代码。
/// Firebase 停用后它只作用于 Clarity。
const bool _telemetryBuilt = bool.fromEnvironment(
  'TELEMETRY_ENABLED',
  defaultValue: true,
);

/// Clarity 支持 Android / iOS（与 SDK 的 pubspec 声明一致）。
bool get _claritySupported =>
    _telemetryBuilt && (Platform.isAndroid || Platform.isIOS);

/// 授权状态变化时即时生效（设置页开关 / 首次启动弹窗）：暂停 / 恢复 Clarity。
///
/// - 打开：恢复采集（widget 侧同时会插入 [ClarityWidget] 触发初始化）；
/// - 关闭：立即暂停。**已上报的数据无法撤回**，这一点在界面文案里已向用户说明。
Future<void> applyTelemetryConsent(bool enabled) async {
  if (!_claritySupported) return;
  if (enabled) {
    Clarity.resume();
  } else {
    Clarity.pause();
  }
}

/// 网页端 PV 上报的空实现——**原生端不做页面级统计**。
///
/// 与 Web 端同名（见 `telemetry_gate.dart`），由条件导入统一，调用方
/// （`PageViewObserver`）因此不必判断平台：原生端的统计只有 Clarity 的会话回放，
/// 没有「一次页面浏览」这种计数。
void reportWebPageView(String path) {}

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
        // 按构建模式分档，理由见 [_clarityLogLevel]：debug 收 Info 防刷屏，
        // release / profile 收 Error（SDK 未开 CLARITY_RELEASE_LOGGING 时自行
        // 降为 None），开了则强制 Verbose 供排查。
        logLevel: _clarityLogLevel,
      ),
    );
  }
}
