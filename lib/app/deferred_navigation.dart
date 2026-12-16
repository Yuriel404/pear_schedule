import 'package:flutter/material.dart';

import '../services/diagnostic_log.dart';
import 'app_page_route.dart';
import 'app_reload.dart';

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
///     label: '成绩学分',
///   ),
/// );
/// ```
///
/// - [load] 传延迟库的 `loadLibrary`；
/// - [path] 页面路径（如 `/settings`）：网页端拿它当 PV 的路径上报，原生端用不到；
/// - [label] 功能名，只用于失败提示与诊断日志，缺省时不显示名称；
/// - [diagnostics] 诊断日志，失败时记一条；为空则只提示不记录；
/// - [builder] 在加载完成后才被调用，所以里面可以放心使用延迟库的类型；
/// - 移动端（AOT）没有 chunk 概念，`loadLibrary()` 立即完成，行为与原来一致。
///
/// ## 失败必须让用户看见
///
/// 分块的加载失败在 Web 端表现为「点了完全没反应」，之前整条链路都是静默的
/// （外层是 `unawaited`，全局用 `runZoned` 而不是 `runZonedGuarded`，错误既不
/// 产生提示也不进日志），线上排查时没有任何线索。
///
/// 更关键的是恢复手段有限：分块加载失败后，Dart 会把失败的 Future 缓存住，
/// 本次会话内再次调用 `loadLibrary()` 只会立刻抛同一个错误。所以这里不能
/// 「重试」，只能提示用户重载整页（见 [reloadApp]）。
Future<void> pushDeferredPage(
  BuildContext context, {
  required Future<void> Function() load,
  required Widget Function() builder,
  required String path,
  String label = '',
  DiagnosticLog? diagnostics,
}) async {
  // await 之后不能再碰 context，所以先把要用的取出来。
  final navigator = Navigator.of(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final title = label.isEmpty ? '页面' : '「$label」';

  try {
    await load();
  } catch (error) {
    diagnostics?.addAction(
      '打开 $label  失败',
      detail: '页面组件加载失败：${error.toString().replaceFirst('Exception: ', '')}',
      isError: true,
    );
    messenger?.showSnackBar(
      SnackBar(
        content: Text('$title加载失败，刷新页面后可重试'),
        duration: const Duration(seconds: 10),
        // 带按钮的 SnackBar 默认永不自动消失，这里显式关掉。
        persist: false,
        action: SnackBarAction(label: '刷新', onPressed: reloadApp),
      ),
    );
    return;
  }

  if (!navigator.mounted) return;
  await navigator.push(
    // 应用中心 → 功能页是典型的「下一步」关系：用 shared-axis X（水平推进）
    // 比全站统一的 fade + 3% 上移更能表达层级；返回时反向略快一档。
    appPageRoute<void>(
      builder: (_) => builder(),
      reduceMotion: reduceMotion,
      // 页面路径：网页端拿它当 PV 的路径上报（见 page_view_observer.dart），
      // 原生端用不到。统一写成 `/功能[/子页]`，便于在统计后台按层级聚合。
      settings: RouteSettings(name: path),
    ),
  );
}
