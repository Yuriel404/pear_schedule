import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/widgets.dart';

/// 遥测的接入点——**Web 端实现**（原生端的实现在 `telemetry_gate_io.dart`，
/// 由 `app.dart` 用 `if (dart.library.io)` 条件导入选择）。
///
/// 为什么必须拆成两个文件：原生端用 Clarity（依赖 `dart:io`），Web 端用百度统计
/// （依赖 JS 互操作），两边连「怎么采集」都不一样，只能靠条件导入把各自的依赖
/// 排除在另一种构建之外——所以**百度统计的注入逻辑只存在于本文件**，原生端
/// （Android / iOS / 桌面）不会执行到它。
///
/// Firebase 已整体停用（原因与恢复方式见 `telemetry_gate_io.dart` 顶部注释）。
///
/// 采集的内容与时机：
/// - 网页端的统计脚本**不随页面加载自动执行**，而是拿到「数据收集」授权后由
///   [TelemetryGate] 动态注入（见 [_injectBaiduAnalytics]）；
/// - 未授权时连脚本都不会加载，自然也没有任何请求出去。
class TelemetryGate extends StatefulWidget {
  const TelemetryGate({super.key, required this.enabled, required this.child});

  /// 用户是否已明确允许数据收集。
  final bool enabled;

  final Widget child;

  @override
  State<TelemetryGate> createState() => _TelemetryGateState();
}

class _TelemetryGateState extends State<TelemetryGate> {
  @override
  void initState() {
    super.initState();
    _applyConsent();
  }

  @override
  void didUpdateWidget(TelemetryGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      _applyConsent();
    }
  }

  /// 授权状态变化时调用——**只处理「打开」这一侧**。
  ///
  /// 百度统计没有官方撤下接口，脚本一旦注入就无法卸载，所以关掉开关只能保证
  /// 「还没注入过的会话不再注入」，已经注入的这次会话无法回收。（原生端的
  /// Clarity 支持 `pause()`，能做到即时停止；网页端做不到，这一点在界面文案里
  /// 已按「已上报的数据无法撤回」说明。）
  void _applyConsent() {
    if (!widget.enabled) return;
    _injectBaiduAnalytics();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 编译期总开关：`--dart-define=TELEMETRY_ENABLED=false` 可整体停用遥测。
///
/// 用于「只是想验证包体」「在不想产生任何统计请求的环境构建」这类场景，不改代码。
/// 与原生端同名开关保持一致（那边作用于 Clarity）。
const bool _telemetryBuilt = bool.fromEnvironment(
  'TELEMETRY_ENABLED',
  defaultValue: true,
);

/// 注入函数的名字：由 `web/index.html` 定义（那里**只定义、不执行**）。
///
/// 把百度统计的官方接入片段留在 HTML 模板里、而不是在 Dart 里拼 script 标签，
/// 是为了让那段代码保持原样、便于对照官方文档；Dart 侧只负责决定「何时注入」。
const String _baiduInjectorName = '__pearInjectBaiduAnalytics';

/// 单页应用 PV 上报函数的名字：同样由 `web/index.html` 定义。
///
/// 百度统计的 hm.js 只在它自己加载时自动记一次 PV，之后的路由切换要显式调
/// `_hmt.push(['_trackPageview', path])`。这段数组 push 交给 JS 侧写最直观，
/// Dart 这边只负责「什么时候报」（见 [reportWebPageView] 的调用方
/// `PageViewObserver`）。
const String _baiduTrackPageViewFn = '__pearTrackPageview';

/// 幂等标记：一个页面会话里只注入一次。
bool _baiduInjected = false;

/// 动态注入百度统计脚本（**只在 Web 端执行**）。
void _injectBaiduAnalytics() {
  if (!_telemetryBuilt || _baiduInjected) return;
  final injector = globalContext.getProperty<JSAny?>(_baiduInjectorName.toJS);
  if (injector == null || !injector.isA<JSFunction>()) {
    // 模板没提供这个函数（例如页面被换成旧产物、或被其它部署方式接管）：
    // 静默跳过——统计永远不该影响应用能不能用。
    return;
  }
  _baiduInjected = true;
  (injector as JSFunction).callAsFunction();
}

/// 上报一次网页端 PV（**只在 Web 端有效**，原生端是空实现）。
///
/// 百度统计的 hm.js 只在它自己加载时记一次 PV；单页应用之后的路由切换要靠这里
/// 显式上报（调用方是 `PageViewObserver`，页面本身不必关心统计）。未注入（未授权
/// 或模板没提供函数）时静默跳过——那时统计根本不存在。
void reportWebPageView(String path) {
  if (!_telemetryBuilt || !_baiduInjected || path.isEmpty) return;
  final track = globalContext.getProperty<JSAny?>(_baiduTrackPageViewFn.toJS);
  if (track == null || !track.isA<JSFunction>()) return;
  (track as JSFunction).callAsFunction(path.toJS);
}
