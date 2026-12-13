import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_typography.dart';

/// 标题与正文的疏密档位。
enum AppSectionDensity {
  /// 页面级分区：标题 18，内边距 18。与设置页的卡片一致。
  regular,

  /// 卡片内小节：标题 15，内边距 16。用于一屏里出现多张卡的页面。
  compact,
}

/// 内容卡片的统一外壳：底色、圆角、阴影、内边距与标题排版收在一处。
///
/// 此前同样的外壳在六个页面里各写一份（圆角 16 / 18 / 20 / 24，内边距 16 或 18，
/// 有阴影或无阴影，标题 14 到 18 不等），另有四处直接内联。取色与尺寸改由
/// [AppColors] 与 [AppRadius] / [AppSpacing] / [AppElevation] 提供，这里只负责结构。
///
/// [child] 由调用方决定，卡片只保证外框与标题区一致。需要「卡片外还有一行分组
/// 小标题」的页面（如导师档案）自己在外层排，不要把标题塞进来。
class AppSectionCard extends StatelessWidget {
  const AppSectionCard({
    super.key,
    this.title,
    this.description,
    this.trailing,
    this.padding,
    this.density = AppSectionDensity.regular,
    this.elevated = true,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.child,
  });

  final String? title;

  /// 标题下的一行说明。为空时不占高度。
  final String? description;

  /// 标题行右侧的附加内容（计数、状态、右对齐的副标题）。
  final Widget? trailing;

  /// 覆盖内边距。只有「卡片内是一行行明细」这类需要收紧上下留白的场景才传。
  final EdgeInsetsGeometry? padding;

  final AppSectionDensity density;

  /// 是否带卡片阴影。
  ///
  /// 默认带。导航空白较少、一屏里有多张卡的页面（导师档案、分享码、江阴电费）
  /// 原本就是无边线的平面卡片，同页其它容器也没有阴影，此时传 false 让整页保持
  /// 同一层级，否则只有被改写的那张卡浮起来，比改之前更不整齐。
  final bool elevated;

  /// 正文在横轴上的对齐方式。
  ///
  /// 默认左对齐（`start`）。正文是「自己已按 stretch 排好的 Column」时传 `stretch`，
  /// 让每行铺满卡片宽度；否则那些行会按最宽一行的宽度居中，看起来比原来窄。
  final CrossAxisAlignment crossAxisAlignment;

  /// 卡片正文。只有标题与说明的卡片可以不传，此时不再留出正文间距。
  final Widget? child;

  bool get _compact => density == AppSectionDensity.compact;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final description = this.description;
    final gapAfterHeader = _compact ? AppSpacing.md : AppSpacing.lg;

    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.surfaceLow(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        // 0.5px 描边让卡片在浅色/深色下都有明确边界；阴影只保留很轻的一层。
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.6),
          width: 0.5,
        ),
        boxShadow: elevated ? AppElevation.card(context) : null,
      ),
      child: Column(
        crossAxisAlignment: crossAxisAlignment,
        children: [
          // 标题行用 center 而非 baseline：右侧的 trailing 常常是胶囊按钮这类
          // 没有基线的控件，而横向 Flex 在 baseline 对齐时会把没有基线的子节点
          // 顶到行首（dy = 0），按钮就会高于标题文字。
          if (title != null || trailing != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      title,
                      style: AppType.section.copyWith(
                        height: 1.25,
                        color: AppColors.textPrimary(context),
                        fontSize: _compact ? 15 : 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                ?trailing,
              ],
            ),
          if (description != null) ...[
            const SizedBox(height: AppSpacing.xs + AppSpacing.xxs),
            Text(
              description,
              style: AppType.secondary.copyWith(
                color: AppColors.textSecondary(context),
                fontSize: _compact ? 12.5 : 13,
              ),
            ),
          ],
          if (child != null) ...[
            if (title != null || trailing != null || description != null)
              SizedBox(height: gapAfterHeader),
            child!,
          ],
        ],
      ),
    );
  }
}
