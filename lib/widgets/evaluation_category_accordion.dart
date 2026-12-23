import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';

/// 评教页面共用的分类折叠卡片：点击标题展开或收起内容。
///
/// 结果页、确认提交页和总评价页的一键评教区域都使用这一种展开动画，
/// 避免不同页面各自 `if (expanded)` 硬切显示导致手感不一致。
class EvaluationCategoryAccordion extends StatefulWidget {
  const EvaluationCategoryAccordion({
    super.key,
    required this.toggleKey,
    required this.label,
    required this.expanded,
    required this.onToggle,
    required this.stats,
    required this.children,
    this.scoreRange,
    this.leading,
    this.trailing,
    this.showDivider = true,
  });

  final Key toggleKey;
  final String label;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> stats;
  final List<Widget> children;
  final String? scoreRange;
  final Widget? leading;
  final Widget? trailing;
  final bool showDivider;

  @override
  State<EvaluationCategoryAccordion> createState() =>
      _EvaluationCategoryAccordionState();
}

class _EvaluationCategoryAccordionState
    extends State<EvaluationCategoryAccordion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 180),
    value: widget.expanded ? 1 : 0,
  );
  late final Animation<double> _sizeFactor = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.16, 1, curve: Curves.easeOut),
    reverseCurve: const Interval(0.18, 1, curve: Curves.easeIn),
  );
  late final Animation<Offset> _slide =
      Tween<Offset>(begin: const Offset(0, -0.012), end: Offset.zero).animate(
        CurvedAnimation(
          parent: _controller,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );
  final GlobalKey _headerKey = GlobalKey();

  @override
  void didUpdateWidget(covariant EvaluationCategoryAccordion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded == oldWidget.expanded) return;
    if (widget.expanded) {
      _controller.forward();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.expanded) return;
        final context = _headerKey.currentContext;
        if (context == null) return;
        Scrollable.ensureVisible(
          context,
          alignment: 0.04,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      });
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    final tint = Theme.of(context).colorScheme.primary.withValues(alpha: 0.06);
    return Material(
      color: AppColors.card(context),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: AppColors.divider(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: widget.expanded,
            child: KeyedSubtree(
              key: widget.toggleKey,
              child: InkWell(
                key: _headerKey,
                onTap: widget.onToggle,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  color: widget.expanded ? tint : Colors.transparent,
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.leading != null) ...[
                        widget.leading!,
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.label,
                              style: AppType.section.copyWith(
                                color: AppColors.textPrimary(context),
                              ),
                            ),
                            if (widget.stats.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: widget.stats,
                              ),
                            ],
                            if (widget.scoreRange != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                '分数 ${widget.scoreRange}',
                                style: AppType.secondary.copyWith(
                                  color: AppColors.textSecondary(context),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (widget.trailing != null) ...[
                        const SizedBox(width: 8),
                        widget.trailing!,
                      ],
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: AnimatedRotation(
                          turns: widget.expanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: Icon(
                            Icons.expand_more_rounded,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                children: [
                  if (widget.showDivider)
                    Divider(height: 1, color: AppColors.divider(context)),
                  for (var i = 0; i < widget.children.length; i++)
                    Padding(
                      padding: EdgeInsets.only(
                        top: i == 0
                            ? (widget.showDivider ? 12 : 4)
                            : 10,
                      ),
                      child: widget.children[i],
                    ),
                ],
              ),
            ),
            builder: (context, child) {
              if (_controller.isDismissed) return const SizedBox.shrink();
              return ExcludeSemantics(
                excluding: !widget.expanded,
                child: IgnorePointer(
                  ignoring: !widget.expanded,
                  child: SizeTransition(
                    sizeFactor: _sizeFactor,
                    alignment: Alignment.topCenter,
                    child: SlideTransition(
                      position: _slide,
                      child: FadeTransition(opacity: _fade, child: child!),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
