import 'package:flutter/widgets.dart';

import 'telemetry_gate.dart' if (dart.library.io) 'telemetry_gate_io.dart';

/// 把「页面路由」的变化上报成网页端的 PV（pageview）。
///
/// 为什么需要它：网页端是单页应用，百度统计的脚本只在页面加载时自动记一次 PV，
/// 之后的路由切换不会产生新的 PV——用户点进设置、成绩、诊断这些页面，统计后台
/// 里永远只有开头那一行。而路由事件只有 [Navigator] 知道，所以用
/// [NavigatorObserver] 统一接出来，页面自己不必各自上报。
///
/// 只报**页面级**路由：
/// - 弹窗、底部面板、下拉菜单都是 [PopupRoute] 的子类，直接排除——它们不是
///   「一次页面浏览」，混进来只会把数据搞脏；
/// - 没有 `RouteSettings.name` 的路由也跳过：宁可少报，也不要报出一堆无法解读的
///   名字。给页面起名的约定见各页面 push 处的 `RouteSettings(name: ...)`。
///
/// 原生端调用的是空实现（见 `telemetry_gate_io.dart`），所以这个 observer 挂在
/// 哪个平台都没有副作用——只多一次字符串比较。
class PageViewObserver extends NavigatorObserver {
  /// [onPageView] 是上报出口，默认走各平台的实现（Web 端百度统计、原生端空实现）。
  /// 单测注入一个记录函数，就能断言「什么时候报了什么路径」，不必真的联网。
  PageViewObserver({void Function(String path)? onPageView})
    : _onPageView = onPageView ?? reportWebPageView;

  final void Function(String path) _onPageView;

  /// 上一次上报的路径：连续两次同一路径只记一次。
  ///
  /// 典型场景是「pop 回上一页」：被露出来的那一页刚刚已经报过，中间没有别的
  /// 页面时再报一次就是重复计数。
  String? _lastPath;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _report(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    // 返回也算一次浏览：报「被露出来」的那一页，而不是被关掉的那一页。
    _report(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _report(newRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _report(previousRoute);
  }

  void _report(Route<dynamic>? route) {
    if (route is! PageRoute) return;
    final name = route.settings.name;
    if (name == null || name.isEmpty) return;
    if (name == _lastPath) return;
    _lastPath = name;
    _onPageView(name);
  }
}
