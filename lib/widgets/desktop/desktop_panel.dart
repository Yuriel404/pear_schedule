import 'package:flutter/material.dart';

import '../../app/app_colors.dart';
import '../../app/app_typography.dart';

/// 桌面端的内容面板：白底 + 一像素描边，不用大阴影。
///
/// 桌面窗口里同时出现导航、工具条、网格与侧栏，再把每块内容都托起来会显得
/// 很吵。统一用「表面色 + 细描边」表达边界，只有真正浮在内容之上的层
/// （列表目录、命令面板）才带浅阴影。
class DesktopPanel extends StatelessWidget {
  const DesktopPanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 16,
    this.border = true,
    this.elevated = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool border;

  /// 改为弹层质感：保留细描边，另加一层很淡的阴影。
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(radius),
        border: border
            ? Border.all(
                color: AppColors.divider(context).withValues(alpha: 0.82),
                width: 0.8,
              )
            : null,
        boxShadow: elevated
            ? <BoxShadow>[
                BoxShadow(
                  color: AppColors.shadow(context),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// 桌面主页面标题区：标题 + 一行说明 + 右侧动作。
///
/// 手机页面的标题往往只有一个大字，桌面窗口高度有限、横向空间多，标题旁边
/// 应该直接说明这一页是做什么的，并把动作放在同一条基线上。页面自己决定
/// 传入哪些动作；这里只负责排版与响应式换行。
class DesktopPageHeader extends StatelessWidget {
  const DesktopPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing = const <Widget>[],
  });

  final String title;
  final String? subtitle;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: AppType.display.copyWith(
            fontSize: 24,
            letterSpacing: -0.2,
            color: AppColors.textPrimary(context),
          ),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.secondary.copyWith(
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ],
    );
    if (trailing.isEmpty) {
      return SizedBox(width: double.infinity, child: titleBlock);
    }
    return Row(
      children: [
        Expanded(child: titleBlock),
        const SizedBox(width: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.end,
          children: trailing,
        ),
      ],
    );
  }
}
