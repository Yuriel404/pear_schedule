import 'dart:async';
import 'dart:io' show Platform;

import 'package:clarity_flutter/clarity_flutter.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../firebase_options.dart';
import '../repositories/settings_repository.dart';
import '../services/preferences_service.dart';

/// Clarity 项目 ID（clarity.microsoft.com 项目设置里那个）。
///
/// 不是密钥：它要随客户端一起分发，抓包就能看到，所以直接写在代码里。
const String _clarityProjectId = 'yu11c22alm';

/// 编译期总开关：`--dart-define=TELEMETRY_ENABLED=false` 可整体停用遥测。
///
/// 用于「只是想验证包体」「在无 Firebase 凭据的环境构建」这类场景，不改代码。
const bool _telemetryBuilt = bool.fromEnvironment(
  'TELEMETRY_ENABLED',
  defaultValue: true,
);

/// Clarity 支持 Android / iOS（与 SDK 的 pubspec 声明一致）。
bool get _claritySupported =>
    _telemetryBuilt && (Platform.isAndroid || Platform.isIOS);

/// Firebase 目前只注册了 Android 应用（applicationId 见 firebase_options.dart）。
bool get _firebaseSupported => _telemetryBuilt && Platform.isAndroid;

/// 读取用户授权。存档里没有这个键 = 从未同意 = 不收集。
Future<bool> readDataCollectionConsent() async {
  if (!_claritySupported && !_firebaseSupported) return false;
  final prefs = await SharedPreferencesService().open();
  return prefs.getBool(LocalSettingsRepository.dataCollectionEnabledKey) ??
      false;
}

/// 启动阶段的遥测初始化：**只有拿到授权才会碰 SDK**。
///
/// 未授权时这里什么都不做，也就不会有任何初始化请求：Clarity 的初始化会去拉
/// 远端配置，Firebase 的 Analytics 也会立即发首启事件，都属于「收集」行为。
Future<void> initTelemetry(bool enabled) async {
  // 未授权时**显式关一遍采集**，而不是「什么都不做、指望 manifest 默认值」。
  //
  // 实测教训：manifest 里的 firebase_analytics_collection_enabled 与
  // firebase_data_collection_default_enabled 都设成 false 之后，Analytics 的
  // VERBOSE 日志依旧打印 "App measurement collection enabled"——meta-data 在这条
  // 链路上不可靠。显式调用 setXxxCollectionEnabled(false) 才是可验证的关闭方式。
  await _setCollectionEnabled(enabled);
  debugPrint(
    enabled
        ? '[遥测] 已授权：Firebase 采集开启，Clarity 按授权初始化'
        : '[遥测] 未授权：Firebase 采集已关闭，Clarity 未初始化',
  );
}

/// 授权状态变化时即时生效（设置页开关 / 首次启动弹窗）。
///
/// - 打开：确保 Firebase 就绪并恢复采集，同时恢复 Clarity；
/// - 关闭：立即关掉 Firebase 采集并暂停 Clarity。**已上报的数据无法撤回**，
///   这一点在界面文案里已向用户说明。
Future<void> applyTelemetryConsent(bool enabled) async {
  await _setCollectionEnabled(enabled);
  if (!_claritySupported) return;
  if (enabled) {
    Clarity.resume();
  } else {
    Clarity.pause();
  }
}

bool _firebaseReady = false;

/// 建立 FirebaseApp（幂等）并挂上 Flutter 错误出口。**不含采集开关**。
///
/// 采集与初始化分开，是因为两者的时机不同：未授权时也要建立（或复用原生
/// provider 已建立的）FirebaseApp，才能把采集明确关掉；而开启采集只发生在
/// 用户授权之后。
Future<void> _ensureFirebase() async {
  if (_firebaseReady || !_firebaseSupported) return;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.android);
    _firebaseReady = true;
    _installFlutterErrorHandler();
    debugPrint(
      '[遥测] FirebaseApp 就绪（projectId=${DefaultFirebaseOptions.android.projectId}）',
    );
  } catch (e) {
    // 遥测只是可观测性设施，绝不能影响启动或用户操作。
    debugPrint('[遥测] Firebase 初始化失败：$e');
  }
}

/// 打开 / 关闭 Analytics 与 Crashlytics 的采集。
///
/// 调 setXxxCollectionEnabled 之前必须先有 FirebaseApp：firebase_core 的 Dart
/// 侧只有在 [Firebase.initializeApp] 之后才认得 `[DEFAULT]` app（原生端由
/// FirebaseInitProvider 建立的那份，Dart 侧并不知情）。这里用 [_ensureFirebase]
/// 保证幂等：授权时是真正初始化，未授权时只是把 Dart 侧与原生端对齐。
///
/// 初始化本身不产生任何上报，采集开关才是「收集与否」的分界。
Future<void> _setCollectionEnabled(bool enabled) async {
  if (!_firebaseSupported) return;
  await _ensureFirebase();
  try {
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(enabled);
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(enabled);
    debugPrint('[遥测] Firebase 采集已${enabled ? '开启' : '关闭'}');
  } catch (e) {
    debugPrint('[遥测] 设置 Firebase 采集状态失败：$e');
  }
}

/// 把 Flutter 的错误出口接到 Crashlytics。
///
/// 只在授权后挂：未授权时错误仍然走 Flutter 默认路径（控制台 + 红屏），
/// 不做任何上报。
void _installFlutterErrorHandler() {
  // 框架层错误（build / layout / paint，以及 FlutterError.reportError 提交的错误）。
  // 先 presentError 保留原有行为：控制台照常打印、debug 下照常显示红屏，
  // 否则错误会被上报后就地消失，排查时反倒看不见。
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    FirebaseCrashlytics.instance.recordFlutterFatalError(details);
  };
  // 框架之外的异步错误（Future / Zone 里没人接的异常）。返回 true 表示已处理。
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };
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
