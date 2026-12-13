import 'package:flutter/material.dart';

import 'motion_spec.dart';

/// 先把延迟加载的页面库拉下来，再压栈。
///
/// Web 端的 `main.dart.js` 是整包下载，只有点进去才会用到的页面（成绩、校园
/// 工具、设置、诊断日志等）用 deferred import 之后，dart2js 会把它们切到独立
/// 的 chunk，首屏因此少下一块。代价是第一次进入这些页面要先下载对应 chunk，
/// 这一点由本函数统一处理：
///
/// ```dart
/// unawaited(
///   pushDeferredPage(
///     context,
///     load: scores_page.loadLibrary,
///     builder: () => const scores_page.ScoresPage(),
///     path: '/scores',
///   ),
/// );
/// ```
///
/// - [load] 传延迟库的 `loadLibrary`；
/// - [path] 页面路径（如 `/settings`）：网页端拿它当 PV 的路径上报，原生端用不到；
/// - [builder] 在加载完成后才被调用，所以里面可以放心使用延迟库的类型；
/// - 移动端（AOT）没有 chunk 概念，`loadLibrary()` 立即完成，行为与原来一致；
/// - 加载失败（离线、产物没更新完）不吞异常：交给 zone 的错误出口，会记进诊断
///   日志，用户点「反馈」时能带上。
Future<void> pushDeferredPage(
  BuildContext context, {
  required Future<void> Function() load,
  required Widget Function() builder,
  required String path,
}) async {
  // await 之后不能再碰 context，所以先把要用的取出来。
  final navigator = Navigator.of(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  await load();
  if (!navigator.mounted) return;
  await navigator.push(
    // 应用中心 → 功能页是典型的「下一步」关系：用 shared-axis X（水平推进）
    // 比全站统一的 fade + 3% 上移更能表达层级；返回时反向略快一档。
    PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => builder(),
      transitionDuration: reduceMotion ? Duration.zero : MotionSpec.medium,
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : MotionSpec.short,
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
      // 页面路径：网页端拿它当 PV 的路径上报（见 page_view_observer.dart），
      // 原生端用不到。统一写成 `/功能[/子页]`，便于在统计后台按层级聚合。
      settings: RouteSettings(name: path),
    ),
  );
}
