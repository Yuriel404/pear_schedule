import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/motion_spec.dart';
import 'bottom_safe_area.dart';

/// 骨架的呼吸脉冲。色彩与形状由具体骨架决定，节奏全应用统一。
///
/// 系统开启「减少动态效果」时停在完全不透明的状态，不做呼吸。
class AppSkeletonPulse extends StatefulWidget {
  const AppSkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<AppSkeletonPulse> createState() => _AppSkeletonPulseState();
}

class _AppSkeletonPulseState extends State<AppSkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 0.5,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MotionSpec.reduced(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

/// 列表首屏骨架：与内容列表卡同几何的占位卡片。
///
/// 与 [AppArticleSkeleton] 刻意区分：列表是「多张同构卡片」，文章是「标题 +
/// 元信息 + 大正文卡 + 附件」，两者不会共用同一种通用条块，加载落差更小。
class AppContentListSkeleton extends StatelessWidget {
  const AppContentListSkeleton({
    super.key,
    this.itemCount = 5,
    this.showLead = false,
  });

  final int itemCount;

  /// 是否保留左侧 64 的媒体位（带图列表用）。
  final bool showLead;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '正在加载',
      child: ExcludeSemantics(
        child: AppSkeletonPulse(
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              24 + bottomSafePadding(context),
            ),
            itemCount: itemCount,
            itemBuilder: (context, index) => _ListSkeletonCard(
              key: ValueKey('content_list_skeleton_card_$index'),
              narrowTitle: index.isOdd,
              showLead: showLead,
            ),
          ),
        ),
      ),
    );
  }
}

class _ListSkeletonCard extends StatelessWidget {
  const _ListSkeletonCard({
    super.key,
    required this.narrowTitle,
    required this.showLead,
  });

  final bool narrowTitle;
  final bool showLead;

  @override
  Widget build(BuildContext context) {
    final ink = _SkeletonInk.of(context);
    final textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _SkeletonBar(width: 42, height: 12, color: ink.badge),
            const SizedBox(width: 8),
            _SkeletonBar(width: 56, height: 10, color: ink.bar),
            const Spacer(),
            _SkeletonBar(width: 64, height: 10, color: ink.bar),
          ],
        ),
        const SizedBox(height: 10),
        FractionallySizedBox(
          widthFactor: narrowTitle ? 0.72 : 0.92,
          child: _SkeletonBar(
            width: double.infinity,
            height: 13,
            radius: 5,
            color: ink.bar,
          ),
        ),
        const SizedBox(height: 8),
        FractionallySizedBox(
          widthFactor: narrowTitle ? 0.46 : 0.58,
          child: _SkeletonBar(
            width: double.infinity,
            height: 10,
            color: ink.bar,
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showLead) ...[
                _SkeletonBar(
                  width: 64,
                  height: 64,
                  radius: AppRadius.medium,
                  color: ink.badge,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(child: textColumn),
            ],
          ),
        ),
      ),
    );
  }
}

/// 文章/通知详情首屏骨架：标题、元信息胶囊、正文大卡与附件行。
///
/// 列表页不要用它；与 [AppContentListSkeleton] 的形态差异正是为了让用户
/// 在进入详情时看到「正在加载一篇文章」而不是又一组列表卡。
class AppArticleSkeleton extends StatelessWidget {
  const AppArticleSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final ink = _SkeletonInk.of(context);
    return Semantics(
      label: '正在加载',
      child: ExcludeSemantics(
        child: AppSkeletonPulse(
          child: ListView(
            key: const ValueKey('app_article_skeleton_list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              96 + bottomSafePadding(context),
            ),
            children: [
              FractionallySizedBox(
                widthFactor: 0.94,
                child: _SkeletonBar(
                  width: double.infinity,
                  height: 20,
                  radius: 6,
                  color: ink.bar,
                ),
              ),
              const SizedBox(height: 10),
              FractionallySizedBox(
                widthFactor: 0.62,
                child: _SkeletonBar(
                  width: double.infinity,
                  height: 20,
                  radius: 6,
                  color: ink.bar,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _SkeletonBar(
                    width: 64,
                    height: 24,
                    radius: 12,
                    color: ink.badge,
                  ),
                  const SizedBox(width: 8),
                  _SkeletonBar(
                    width: 80,
                    height: 24,
                    radius: 12,
                    color: ink.badge,
                  ),
                  const SizedBox(width: 8),
                  _SkeletonBar(
                    width: 56,
                    height: 24,
                    radius: 12,
                    color: ink.badge,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Material(
                key: const ValueKey('app_article_skeleton_body'),
                color: AppColors.card(context),
                borderRadius: BorderRadius.circular(AppRadius.card),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _paragraph(ink, const [1, 0.96, 0.88, 0.62]),
                      const SizedBox(height: 18),
                      _paragraph(ink, const [1, 0.92, 0.74]),
                      const SizedBox(height: 18),
                      _SkeletonBar(
                        width: double.infinity,
                        height: 148,
                        radius: AppRadius.medium,
                        color: ink.soft,
                      ),
                      const SizedBox(height: 18),
                      _paragraph(ink, const [1, 0.98, 0.82, 0.5]),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Material(
                key: const ValueKey('app_article_skeleton_attachments'),
                color: AppColors.card(context),
                borderRadius: BorderRadius.circular(AppRadius.card),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SkeletonBar(width: 48, height: 12, color: ink.badge),
                      const SizedBox(height: 12),
                      for (var index = 0; index < 2; index++) ...[
                        Row(
                          children: [
                            _SkeletonBar(
                              width: 18,
                              height: 18,
                              radius: 4,
                              color: ink.badge,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _SkeletonBar(
                                width: double.infinity,
                                height: 10,
                                color: ink.bar,
                              ),
                            ),
                          ],
                        ),
                        if (index == 0) const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _paragraph(_SkeletonInk ink, List<double> factors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < factors.length; index++) ...[
          if (index > 0) const SizedBox(height: 9),
          FractionallySizedBox(
            widthFactor: factors[index],
            child: _SkeletonBar(
              width: double.infinity,
              height: 10,
              color: ink.bar,
            ),
          ),
        ],
      ],
    );
  }
}

/// 骨架用色：浅色 / 深色都取 onSurfaceVariant 的低透明度叠层。
class _SkeletonInk {
  const _SkeletonInk({
    required this.bar,
    required this.badge,
    required this.soft,
  });

  factory _SkeletonInk.of(BuildContext context) {
    final variant = Theme.of(context).colorScheme.onSurfaceVariant;
    return _SkeletonInk(
      bar: variant.withValues(alpha: 0.12),
      badge: variant.withValues(alpha: 0.18),
      soft: variant.withValues(alpha: 0.09),
    );
  }

  final Color bar;
  final Color badge;
  final Color soft;
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    required this.width,
    required this.height,
    required this.color,
    this.radius = 4,
  });

  final double width;
  final double height;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
