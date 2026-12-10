import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';

/// 空态与错误态的外壳形态。
enum AppEmptyStateVariant {
  /// 卡内整块：带卡片外壳（圆角 28、阴影、内边距 24）。
  ///
  /// 用于「整页正文没有内容」的场合，例如考试安排、成绩、自定义课程。
  card,

  /// 无外壳：只排图标与文字。
  ///
  /// 用于外面已经有卡片或容器的场合，例如课表卡片内、宿舍电费卡内。
  plain,
}

/// 空态与错误态的统一排版：图标、标题、说明、可点示例、动作。
///
/// 此前同一个「图标 + 标题 + 说明」在十二个页面里各写一份：图标 40 / 42 / 44，
/// 标题 15 / 15.5 / 18，说明 12.5 / 13 / 14，圆角 20 / 28，内边距 20 到 32。
/// 这里按 M3 的空态指引收成一套：图标放在 56 的浅色圆角方块里，标题 18，
/// 说明 14，动作竖排、间距 8。
///
/// 不负责的事：
/// - 不做成「看起来可以点」的整块热区，点击只发生在 [suggestions] 与 [actions] 上。
/// - 不处理文案。标题、说明与示例词由调用方给，缺一个就少排一行。
/// - 不提供「一句居中灰字」的形态，那种场合用 [AppEmptyHint]。
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    this.icon,
    this.title,
    this.message,
    this.suggestions = const <String>[],
    this.onSuggestionTap,
    this.actions = const <Widget>[],
    this.variant = AppEmptyStateVariant.card,
    this.elevated = true,
    this.scrollable = false,
  }) : assert(
         title != null || message != null,
         '空态至少要给标题或说明，否则只剩一个图标',
       );

  final IconData? icon;

  /// 主标题。18 号粗体，居中。
  final String? title;

  /// 标题下的说明。14 号，行高 1.5，居中。
  final String? message;

  /// 可点的示例词，做成胶囊排在说明与动作之间。
  ///
  /// 用在「还没输入」的查询页：点一下即填入并直接发起查询，省掉手打。
  /// 没给 [onSuggestionTap] 时不排示例词——点了没反应的胶囊比没有更糟。
  final List<String> suggestions;

  /// 点中某个示例词时的回调，参数是被点的那个词。
  final ValueChanged<String>? onSuggestionTap;

  /// 动作区，竖排，间距 8。
  ///
  /// 需要整宽的按钮自己包 `SizedBox(width: double.infinity)`：横向对齐是
  /// center，无限宽会被约束夹到可用宽度，效果就是撑满。
  final List<Widget> actions;

  final AppEmptyStateVariant variant;

  /// 卡片形态是否带阴影。默认带。
  ///
  /// 与 [AppSectionCard.elevated] 同一口径：同页其它容器都是平面卡片时才传
  /// false，否则只有空态浮起来。无外壳形态不使用这个参数。
  final bool elevated;

  /// 外面没有可滚动容器、又需要下拉刷新时置 true。
  ///
  /// 会给内容套一层"撑满可用高度"的滚动视图，滚动本身不出内容，只把 overscroll
  /// 交给外层的 `RefreshIndicator`。父级高度无界时（例如放在 `ListView` 里）
  /// 不要置 true。
  final bool scrollable;

  /// 图标底板的边长。M3 的空态图标落在 48 到 80 之间，取中间值。
  static const double _iconTileSize = 56;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final message = this.message;
    final icon = this.icon;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Container(
            width: _iconTileSize,
            height: _iconTileSize,
            decoration: BoxDecoration(
              color: AppColors.placeholderTint(context),
              // 与内容卡片同一个圆角：56 的方块用 16 刚好是「方圆底」，
              // 不另造一个 18。
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Icon(icon, size: 28, color: AppColors.accentDeep(context)),
          ),
          const SizedBox(height: AppSpacing.md + AppSpacing.xxs),
        ],
        if (title != null)
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
        if (title != null && message != null)
          const SizedBox(height: AppSpacing.sm),
        if (message != null)
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
        if (suggestions.isNotEmpty && onSuggestionTap != null) ...[
          const SizedBox(height: AppSpacing.md + AppSpacing.xxs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.center,
            children: [
              for (final suggestion in suggestions)
                _SuggestionPill(
                  text: suggestion,
                  onTap: () => onSuggestionTap!(suggestion),
                ),
            ],
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg + AppSpacing.xxs),
          for (var index = 0; index < actions.length; index++) ...[
            if (index > 0) const SizedBox(height: AppSpacing.sm),
            actions[index],
          ],
        ],
      ],
    );

    // 卡片形态：Center 必须在 Container 外面。放进里面时，Container 的高度由
    // 一个在有界约束下会撑满的 Center 决定，卡片会拉成整段可用高度；而它正是被
    // 直接放在 Scaffold 的 body 里用的（考试安排、成绩学分、选课汇总）。
    if (variant == AppEmptyStateVariant.card) {
      return Center(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.xxl),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(AppRadius.large),
            boxShadow: elevated ? AppElevation.card(context) : null,
          ),
          child: content,
        ),
      );
    }

    final body = Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xxl + AppSpacing.xs,
          vertical: AppSpacing.xxl,
        ),
        child: content,
      ),
    );
    if (!scrollable) return body;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : 0,
          ),
          child: body,
        ),
      ),
    );
  }
}

/// 一个示例词胶囊。
///
/// 用胶囊而不是 [ActionChip]：chip 自带 32 的固定高与描边，在这个淡紫底上
/// 会多出一圈线；示例词之间也不该有"被选中"的语义。
class _SuggestionPill extends StatelessWidget {
  const _SuggestionPill({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.pill);
    return Material(
      color: AppColors.placeholderTint(context),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md + AppSpacing.xxs,
            vertical: AppSpacing.sm,
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.accentDeep(context),
            ),
          ),
        ),
      ),
    );
  }
}
