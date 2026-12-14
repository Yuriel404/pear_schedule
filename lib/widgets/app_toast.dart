import 'package:flutter/material.dart';

/// 全站统一的提示条入口。
///
/// 各页面此前各写一份 `hideCurrentSnackBar + showSnackBar`：先把上一条关掉再弹
/// 新的，避免连点按钮后提示排队四秒才轮到——这是提示条唯一正确的调用姿势，
/// 但同一段代码在 10+ 个页面里各抄了一遍。收敛到这里之后，提示条形态仍由全局
/// `SnackBarThemeData` 决定（设置里的「Toast / SnackBar」开关），本类只负责
/// 「先关再弹」。
///
/// 用 `maybeOf` 而不是 `of`：组件测试里经常没有 ScaffoldMessenger，此时直接
/// 丢弃提示比抛异常更合理（提示条本来就不是必须的反馈通道）。
abstract final class AppToast {
  static void show(
    BuildContext context,
    String message, {
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 3),
    bool error = false,
    bool persist = false,
  }) {
    showOn(
      ScaffoldMessenger.maybeOf(context),
      message,
      action: action,
      duration: duration,
      error: error,
      persist: persist,
      scheme: Theme.of(context).colorScheme,
    );
  }

  /// 已经捕获了 [ScaffoldMessengerState] 的场景（例如先关弹窗再 await 的流程），
  /// 避免跨异步间隙继续使用 `BuildContext`。
  static void showOn(
    ScaffoldMessengerState? messenger,
    String message, {
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 3),
    bool error = false,
    bool persist = false,
    ColorScheme? scheme,
  }) {
    if (messenger == null) return;
    final colors = scheme ?? Theme.of(messenger.context).colorScheme;
    showBarOn(
      messenger,
      SnackBar(
        content: Text(
          message,
          style: error ? TextStyle(color: colors.onError) : null,
        ),
        action: action,
        duration: duration,
        persist: persist,
        backgroundColor: error ? colors.error : null,
      ),
    );
  }

  /// 需要自定义 `SnackBar`（自定义 builder / 富内容）时仍走统一入口，
  /// 保证「先关再弹」的行为一致。
  static void showBar(BuildContext context, SnackBar bar) {
    showBarOn(ScaffoldMessenger.maybeOf(context), bar);
  }

  static void showBarOn(ScaffoldMessengerState? messenger, SnackBar bar) {
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(bar);
  }
}
