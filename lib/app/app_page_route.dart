import 'package:flutter/material.dart';

import 'motion_spec.dart';

/// 统一的「下一层」页面转场：shared-axis X（淡入 + 3.5% 水平推进）。
///
/// 应用中心、设置二级页这类「从列表进入下一层」的关系用它，比全站默认的
/// fade + 上移更能表达层级；系统开启减弱动效时退化为零时长。
PageRoute<T> appPageRoute<T>({
  BuildContext? context,
  required WidgetBuilder builder,
  RouteSettings? settings,
  bool? reduceMotion,
}) {
  final reduce =
      reduceMotion ??
      (context != null && MediaQuery.disableAnimationsOf(context));
  return PageRouteBuilder<T>(
    pageBuilder: (context, _, _) => builder(context),
    transitionDuration: reduce ? Duration.zero : MotionSpec.medium,
    reverseTransitionDuration: reduce ? Duration.zero : MotionSpec.short,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: MotionSpec.emphasizedDecelerate,
        reverseCurve: MotionSpec.emphasizedAccelerate,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.035, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
    settings: settings,
  );
}
