import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 全应用统一的动效规格。
///
/// 之前时长与曲线散落在各页面（150/160/180/200/220/250/260/900 ms 各自写死），
/// 同一个「选中态」在不同页面快慢不一。这里按 Material 3 的面积/时长规则收敛：
/// 作用范围越大，时长越长；退出永远比进入快。
///
/// 同时提供 [reduced] / [durationOf]，供各组件在系统开启「减少动态效果」时
/// 退化为瞬时切换——这是无障碍要求，不是可选优化。
class MotionSpec {
  const MotionSpec._();

  /// 按压、滑块等指尖级反馈。
  static const Duration micro = Duration(milliseconds: 120);

  /// 键盘收起、小幅滑出。
  static const Duration short = Duration(milliseconds: 200);

  /// 组件状态变化：选中胶囊、内容切换、图标替换。
  static const Duration state = Duration(milliseconds: 220);

  /// 弹层、主题切换。
  static const Duration medium = Duration(milliseconds: 250);

  /// 页面转场、大容器展开。
  static const Duration long = Duration(milliseconds: 300);

  /// 共享元素（Hero）飞行，预留给后续课程卡 → 详情。
  static const Duration hero = Duration(milliseconds: 450);

  // 既有视觉曲线：保持原来的观感，但不再各处硬编码。
  static const Curve decelerate = Curves.easeOutCubic;
  static const Curve accelerate = Curves.easeInCubic;
  static const Curve balanced = Curves.easeInOutCubic;

  // Material 3 motion tokens。
  static const Curve standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve enter = Cubic(0.0, 0.0, 0.2, 1.0);
  static const Curve exit = Cubic(0.4, 0.0, 1.0, 1.0);
  static const Curve emphasized = Curves.easeInOutCubicEmphasized;
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  /// 系统「减少动态效果」开关。
  ///
  /// 用 maybe 版本：脱离 MediaQuery 的组件测试也不会断言失败。
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration durationOf(BuildContext context, Duration value) =>
      reduced(context) ? Duration.zero : value;

  static Curve curveOf(BuildContext context, Curve value) =>
      reduced(context) ? Curves.linear : value;

  /// 全局路由转场：Android/桌面用淡入 + 轻微上移，iOS 保留平台原生侧滑。
  static const PageTransitionsTheme pageTransitionsTheme = PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: AppPageTransitionsBuilder(),
      TargetPlatform.fuchsia: AppPageTransitionsBuilder(),
      TargetPlatform.linux: AppPageTransitionsBuilder(),
      TargetPlatform.macOS: AppPageTransitionsBuilder(),
      TargetPlatform.windows: AppPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    },
  );
}

/// 应用内页面转场：淡入 + 3% 上移，退出淡出。
///
/// 位移刻意压得很小——课表类工具 App 切页频繁，大幅度滑动会拖慢操作节奏。
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MotionSpec.reduced(context)) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: MotionSpec.enter,
      reverseCurve: MotionSpec.exit,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.03),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
