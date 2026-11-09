import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 列表首屏加载时的静态骨架。
///
/// 失物招领 / 师生服务平台的首次请求常要 2~3 秒，只放一个居中转圈会让
/// 页面看起来是空的。骨架按这两个页面真实列表卡片的形状排布（16dp 圆角、
/// 12dp 内边距、10dp 卡片间距、16dp 列表边距），数据到达后直接替换，
/// 不会明显跳动。
///
/// 颜色取自 ColorScheme 的 onSurfaceVariant 低透明度叠层与卡片语义色，浅色 /
/// 深色都可用；刻意不做闪烁或渐变动画——等待本身已经够久，再闪会更难受。
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.itemCount = 5});

  /// 占位卡片数量：铺满常见手机首屏即可，不必和数据条数一致。
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    // 骨架只是装饰：读屏时合成一句「正在加载」，别把每条灰块都念出来。
    return Semantics(
      label: '正在加载',
      child: ExcludeSemantics(
        child: ListView.builder(
          // RefreshIndicator 需要可滚动的 child；骨架期间也能下拉。
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          itemCount: itemCount,
          itemBuilder: (context, index) => _ListSkeletonCard(
            key: ValueKey('list_skeleton_card_$index'),
            // 宽度略作变化，避免一整屏完全相同的条块显得机械。
            narrowTitle: index.isOdd,
          ),
        ),
      ),
    );
  }
}

class _ListSkeletonCard extends StatelessWidget {
  const _ListSkeletonCard({super.key, required this.narrowTitle});

  final bool narrowTitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final barColor = scheme.onSurfaceVariant.withValues(alpha: 0.12);
    final badgeColor = scheme.onSurfaceVariant.withValues(alpha: 0.18);

    Widget bar({
      required double width,
      required double height,
      Color? color,
      double radius = 4,
    }) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: color ?? barColor,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  bar(width: 32, height: 12, color: badgeColor),
                  const SizedBox(width: 6),
                  bar(width: 56, height: 10),
                  const Spacer(),
                  bar(width: 68, height: 10),
                ],
              ),
              const SizedBox(height: 8),
              FractionallySizedBox(
                widthFactor: narrowTitle ? 0.66 : 0.9,
                child: bar(width: double.infinity, height: 13, radius: 5),
              ),
              const SizedBox(height: 7),
              FractionallySizedBox(
                widthFactor: narrowTitle ? 0.84 : 0.72,
                child: bar(width: double.infinity, height: 10),
              ),
              const SizedBox(height: 5),
              FractionallySizedBox(
                widthFactor: 0.42,
                child: bar(width: double.infinity, height: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
