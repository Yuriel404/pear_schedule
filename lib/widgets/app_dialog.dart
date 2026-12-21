/// 符合 Material Design 3（下称 MD3）规范的通用弹窗组件。
///
/// 为什么不直接用 [AlertDialog]：Material 自带的 AlertDialog 能满足基本场景，
/// 但它的标题/内容/操作区是固定排版，图标位置、关闭按钮、按钮堆叠规则、遮罩
/// 颜色与动效曲线都不可调；而项目的弹窗形态越来越多（协议、更新、公告、
/// 提醒…），需要一套**统一且可配置**的壳，避免每个弹窗各写一套内边距和按钮。
///
/// 本组件实现的 MD3 要点（对应需求逐条）：
/// - **视觉**：28dp 圆角、6dp 层级阴影（同时给 `surfaceTint`，符合 MD3「用色调
///   表达高度」的做法）、表面色 `surfaceContainerHigh`、强调色 `primary`、
///   破坏性动作 `error`；排版走 `headlineSmall` / `bodyMedium` / `labelLarge`。
/// - **结构**：可选图标 + 标题区 + 内容区 + 操作按钮区 + 可选右上角关闭按钮。
/// - **交互状态**：所有按钮都是 MD 按钮（[FilledButton] / [TextButton]），悬停
///   8%、聚焦 12%、按下 12%、禁用 38% 的状态层由 Material 内置实现，不需要自己
///   画；动效用 MD3 的 emphasized 曲线（见 [MotionSpec]）。
/// - **响应式**：宽度取 `min(560, 屏幕宽 - 48)`（MD3 建议 280~560dp、左右各
///   24dp 边距）；操作按钮在窄屏改为纵向堆叠，且主操作排在最后（MD3 规范：
///   堆叠时主要动作在最下方，符合拇指触达习惯）。
/// - **可访问性**：路由语义（`scopesRoute` / `namesRoute`）让读屏软件播报标题；
///   遮罩提供 `barrierLabel`；颜色一律取自 `ColorScheme`，深浅色主题下对比度都由
///   主题保证；`autofocus` 让键盘/遥控器用户进入弹窗即有落点。
/// - **可配置**：标题、内容、图标、按钮（文案/样式/禁用态/自动聚焦）、是否显示
///   关闭按钮、遮罩点击是否关闭，全部通过参数控制。
///
/// ## 使用示例
///
/// ```dart
/// final confirmed = await showAppDialog<bool>(
///   context: context,
///   icon: Icons.delete_outline,
///   iconColor: Theme.of(context).colorScheme.error,
///   title: '清除缓存？',
///   content: const Text('清除后可随时重新下载，不影响已保存的课表与成绩。'),
///   actions: [
///     AppDialogAction(
///       label: '取消',
///       onPressed: () => Navigator.of(context).pop(false),
///     ),
///     AppDialogAction(
///       label: '清除',
///       variant: AppDialogActionVariant.destructive,
///       onPressed: () => Navigator.of(context).pop(true),
///     ),
///   ],
///   barrierDismissible: true,   // 点遮罩等同取消
///   showCloseButton: true,      // 右上角关闭按钮
/// );
/// if (confirmed == true) { /* … */ }
/// ```
///
/// 简单提示（无按钮）：
/// ```dart
/// await showAppDialog<void>(
///   context: context,
///   title: '已保存',
///   content: const Text('课表已导出到相册。'),
///   actions: [
///     AppDialogAction(
///       label: '知道了',
///       variant: AppDialogActionVariant.primary,
///       onPressed: () => Navigator.of(context).pop(),
///       autofocus: true,
///     ),
///   ],
/// );
/// ```
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_typography.dart';
import '../app/motion_spec.dart';

/// MD3 动作按钮的语义级别，决定用哪种 MD 按钮与颜色。
enum AppDialogActionVariant {
  /// 主要动作：`FilledButton`（实心、主色）。一个弹窗最多一个。
  primary,

  /// 次要动作：`TextButton`（文字按钮），用于「取消」这类不强调的操作。
  secondary,

  /// 破坏性动作：`FilledButton` 但用 `error` 配色，用于删除/清除等不可逆操作。
  destructive,
}

/// 弹窗里的一个动作按钮。
class AppDialogAction {
  const AppDialogAction({
    required this.label,
    required this.onPressed,
    this.variant = AppDialogActionVariant.secondary,
    this.autofocus = false,
  });

  /// 按钮文案。
  final String label;

  /// 点击回调；传 `null` 表示**禁用**（MD3 下按钮整体降到 38% 不透明度，
  /// 且不响应指针与键盘）。
  final VoidCallback? onPressed;

  final AppDialogActionVariant variant;

  /// 进入弹窗时是否让该按钮获得焦点（键盘/遥控器无障碍的关键）。
  final bool autofocus;
}

/// MD3 弹窗的视觉容器。一般通过 [showAppDialog] 使用，不直接构造。
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.content,
    this.icon,
    this.iconColor,
    this.actions = const <AppDialogAction>[],
    this.onClose,
    this.closeTooltip = '关闭',
    this.centerTitle = false,
    this.semanticLabel,
  });

  /// MD3 规范：弹窗圆角 28dp。
  static const double cornerRadius = 28;

  /// MD3 规范：弹窗层级 6dp。
  static const double elevation = 6;

  /// MD3 规范：内容区左右内边距 24dp。
  static const double padding = 24;

  /// MD3 建议的最大宽度（超出会难读，尤其在平板上）。
  static const double maxWidth = 560;

  /// MD3 建议的最小宽度。
  static const double minWidth = 280;

  final String title;
  final Widget content;

  /// 可选的顶部图标（MD3 中图标取 secondary 色，不与标题抢注意力）。
  final IconData? icon;
  final Color? iconColor;

  final List<AppDialogAction> actions;

  /// 非空时在右上角显示关闭按钮；一般不传（有明确按钮时多余），
  /// 用于「内容较长、可有可无」的提示类弹窗。
  final VoidCallback? onClose;
  final String closeTooltip;

  /// 标题是否居中。MD3 官方在有图标时标题居中，无图标时左对齐；
  /// 项目内既有弹窗都是左对齐，因此默认 false，需要时可开。
  final bool centerTitle;

  /// 读屏软件播报用；不传时用 [title]。
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    // MD3：左右各留 24dp，同时不超过 560dp、不小于 280dp。
    final available = screenWidth - padding * 2;
    final maxWidth = math.min(AppDialog.maxWidth, available);
    final minWidth = math.min(AppDialog.minWidth, maxWidth);

    return Semantics(
      // scopesRoute + namesRoute：把弹窗声明为一个独立语义路由，并让读屏在
      // 进入时播报标题——这是不写 ARIA role 也要有的等价能力。
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: semanticLabel ?? title,
      child: SafeArea(
        // 输入法弹出时把弹窗整体抬到键盘上方，避免输入框被遮住。
        child: AnimatedPadding(
          duration: MotionSpec.durationOf(context, MotionSpec.medium),
          curve: MotionSpec.emphasizedDecelerate,
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: minWidth,
                maxWidth: maxWidth,
              ),
              child: Padding(
                // 上下留白：避免弹窗贴在状态栏或导航栏上。
                padding: const EdgeInsets.symmetric(
                  horizontal: padding,
                  vertical: padding,
                ),
                child: Material(
                  color: colors.surfaceContainerHigh,
                  // MD3 用色调（surfaceTint）表达高度，阴影保留但很轻。
                  surfaceTintColor: colors.surfaceTint,
                  shadowColor: colors.shadow,
                  elevation: elevation,
                  clipBehavior: Clip.antiAlias,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(
                      Radius.circular(AppDialog.cornerRadius),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(padding),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildHeader(context),
                        const SizedBox(height: 16),
                        // 内容可能很长：内部滚动，弹窗自身不超出屏幕。
                        Flexible(child: SingleChildScrollView(child: content)),
                        if (actions.isNotEmpty) ...[
                          const SizedBox(height: 24),
                          _buildActions(context),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final iconWidget = icon == null
        ? null
        : Padding(
            // 图标与标题之间留 16dp（MD3 有图标弹窗的间距）。
            padding: const EdgeInsets.only(bottom: 16),
            child: Icon(icon, size: 24, color: iconColor ?? colors.secondary),
          );

    final titleWidget = Text(
      title,
      style: AppType.section.copyWith(
        fontSize: 18,
        color: colors.onSurface,
        fontWeight: FontWeight.w700,
      ),
    );

    // 有关闭按钮时标题需要让出位置，否则关闭按钮会压在标题文字上。
    final titleRow = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: centerTitle
              ? Align(alignment: Alignment.center, child: titleWidget)
              : titleWidget,
        ),
        if (onClose != null)
          IconButton(
            onPressed: onClose,
            tooltip: closeTooltip,
            icon: const Icon(Icons.close),
            iconSize: 24,
            color: colors.onSurfaceVariant,
            // 让关闭按钮与标题首行视觉对齐，而不是把标题顶下去。
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
      ],
    );

    if (iconWidget == null) return titleRow;
    return Column(
      crossAxisAlignment: centerTitle
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        if (centerTitle) Center(child: iconWidget) else iconWidget,
        titleRow,
      ],
    );
  }

  /// 操作区：宽屏横排右对齐，窄屏纵向堆叠（主操作在最后=最下方）。
  Widget _buildActions(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 320dp 以下改用堆叠：横排会把两个中文按钮挤成换行，反而更乱。
        final stacked = constraints.maxWidth < 320;
        final buttons = [
          for (final action in actions) _buildActionButton(context, action),
        ];
        if (!stacked) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (final button in buttons)
                Padding(padding: const EdgeInsets.only(left: 8), child: button),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 保持 actions 的原始顺序：调用方的约定是把主操作放在数组最后一个
            //（横排时它本来就排在最右），堆叠后自然落到最下方，靠近拇指。
            for (final button in buttons)
              Padding(padding: const EdgeInsets.only(top: 8), child: button),
          ],
        );
      },
    );
  }

  Widget _buildActionButton(BuildContext context, AppDialogAction action) {
    final colors = Theme.of(context).colorScheme;
    switch (action.variant) {
      case AppDialogActionVariant.primary:
        return FilledButton(
          onPressed: action.onPressed,
          autofocus: action.autofocus,
          child: Text(action.label),
        );
      case AppDialogActionVariant.secondary:
        return TextButton(
          onPressed: action.onPressed,
          autofocus: action.autofocus,
          child: Text(action.label),
        );
      case AppDialogActionVariant.destructive:
        return FilledButton(
          onPressed: action.onPressed,
          autofocus: action.autofocus,
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          child: Text(action.label),
        );
    }
  }
}

/// 打开一个 MD3 弹窗，返回结果由调用方通过 `Navigator.pop(value)` 决定。
///
/// 参数见 [AppDialog]；这里额外处理的是**遮罩**与**动效**：
/// - 遮罩色取 `ColorScheme.scrim` 的 32% 不透明度（MD3 规范值）；
/// - 进出统一 250ms（[MotionSpec.medium]），配合 emphasized 曲线：
///   进场「快进稳停」，退场「干脆利落」；
/// - `barrierLabel` 是无障碍必需项：读屏用户需要知道「点击这块区域会发生什么」。
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required String title,
  required Widget content,
  IconData? icon,
  Color? iconColor,
  List<AppDialogAction> actions = const <AppDialogAction>[],
  bool barrierDismissible = false,
  bool showCloseButton = false,
  bool centerTitle = false,
  String barrierLabel = '关闭弹窗',
  String? semanticLabel,
}) {
  return showAppDialogBuilder<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    builder: (dialogContext) => AppDialog(
      title: title,
      content: content,
      icon: icon,
      iconColor: iconColor,
      actions: actions,
      centerTitle: centerTitle,
      semanticLabel: semanticLabel,
      onClose: showCloseButton ? () => Navigator.of(dialogContext).pop() : null,
    ),
  );
}

/// 与 [showAppDialog] 共用遮罩、动效与无障碍语义，但弹窗本体由 [builder]
/// 自己构造。
///
/// 用于**内容与按钮需要跟着弹窗内部状态变化**的场合：[showAppDialog] 的
/// `content` / `actions` 在打开时就固定了，而这里的 [builder] 会随调用方自己
/// 的 `StatefulWidget` 一起重建，例如输入不合法时把主按钮切成禁用态。
///
/// [builder] 里的 `dialogContext` 就是弹窗所在的 `BuildContext`，`Navigator.pop`
/// 应使用它而不是页面自己的 context。
Future<T?> showAppDialogBuilder<T>({
  required BuildContext context,
  required Widget Function(BuildContext dialogContext) builder,
  bool barrierDismissible = false,
  String barrierLabel = '关闭弹窗',
}) {
  final colors = Theme.of(context).colorScheme;
  final duration = MotionSpec.durationOf(context, MotionSpec.medium);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    barrierColor: colors.scrim.withValues(alpha: 0.32),
    transitionDuration: duration,
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      if (duration == Duration.zero) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: MotionSpec.emphasizedDecelerate,
        reverseCurve: MotionSpec.emphasizedAccelerate,
      );
      return FadeTransition(
        opacity: curved,
        // 从 92% 放大到 100%：MD3 弹窗的进场是「轻微放大 + 淡入」。
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
  );
}
