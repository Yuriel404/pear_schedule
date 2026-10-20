import 'package:flutter/material.dart';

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
///   ),
/// );
/// ```
///
/// - [load] 传延迟库的 `loadLibrary`；
/// - [builder] 在加载完成后才被调用，所以里面可以放心使用延迟库的类型；
/// - 移动端（AOT）没有 chunk 概念，`loadLibrary()` 立即完成，行为与原来一致；
/// - 加载失败（离线、产物没更新完）不吞异常：交给 zone 的错误出口，会记进诊断
///   日志，用户点「反馈」时能带上。
Future<void> pushDeferredPage(
  BuildContext context, {
  required Future<void> Function() load,
  required Widget Function() builder,
}) async {
  // await 之后不能再碰 context，所以先把要用的取出来。
  final navigator = Navigator.of(context);
  await load();
  if (!navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(builder: (_) => builder()));
}
