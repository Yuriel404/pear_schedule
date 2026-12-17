import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/runtime_support.dart';

/// 统一的下拉刷新容器。
///
/// 页面只需要提供一处 [onRefresh]；指示器样式、语义标签、并发防重入由这里
/// 统一处理。子节点必须是竖直可滚动内容（ListView / CustomScrollView /
/// SingleChildScrollView 等），短内容要配 `AlwaysScrollableScrollPhysics`，
/// 或者在组件内提供可滚动的空态/错误态。
///
/// 桌面与 Web 的鼠标滚轮、键盘用户无法可靠触发下拉手势，调用方应使用
/// [showExplicitRefreshAction] 决定是否保留显式的刷新入口。
class AppRefreshView extends StatefulWidget {
  const AppRefreshView({
    super.key,
    required this.onRefresh,
    required this.child,
    this.color,
    this.backgroundColor,
    this.semanticsLabel = '刷新',
    this.displacement = 40,
    this.edgeOffset = 0,
  });

  /// 页面级刷新动作。通常直接复用 ViewModel 的用户主动刷新方法。
  final Future<void> Function() onRefresh;

  /// 竖直可滚动内容。
  final Widget child;

  final Color? color;
  final Color? backgroundColor;
  final String semanticsLabel;
  final double displacement;
  final double edgeOffset;

  /// 是否应展示显式的刷新按钮。
  ///
  /// 触屏平台可以下拉；桌面端的鼠标滚轮与 Web 浏览器的滚动行为并不适合
  /// RefreshIndicator 的拖拽手势，所以保留旧有刷新入口。Web 上部分设备支持
  /// 触摸，但为了键鼠用户仍给一个可见入口。
  static bool get showExplicitRefreshAction =>
      kIsWeb || RuntimeSupport.isDesktop;

  @override
  State<AppRefreshView> createState() => _AppRefreshViewState();
}

class _AppRefreshViewState extends State<AppRefreshView> {
  Future<void>? _inFlight;

  Future<void> _handleRefresh() {
    final running = _inFlight;
    if (running != null) return running;
    final future = Future<void>.sync(widget.onRefresh);
    _inFlight = future;
    future.then<void>(
      (_) {
        if (identical(_inFlight, future)) _inFlight = null;
      },
      onError: (Object _, StackTrace _) {
        if (identical(_inFlight, future)) _inFlight = null;
      },
    );
    return future;
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator.adaptive(
      onRefresh: _handleRefresh,
      color: widget.color ?? AppColors.accentDeep(context),
      backgroundColor: widget.backgroundColor ?? AppColors.card(context),
      semanticsLabel: widget.semanticsLabel,
      displacement: widget.displacement,
      edgeOffset: widget.edgeOffset,
      child: widget.child,
    );
  }
}
