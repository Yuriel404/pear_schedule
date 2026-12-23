import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import 'app_content_skeleton.dart';

/// 列表首屏加载时的静态骨架。
///
/// 失物招领 / 师生服务平台的首次请求常要 2~3 秒，只放一个居中转圈会让
/// 页面看起来是空的。骨架按这两个页面真实列表卡片的形状排布（16dp 圆角、
/// 12dp 内边距、10dp 卡片间距、16dp 列表边距），数据到达后直接替换，
/// 不会明显跳动。
///
/// 颜色取自 ColorScheme 的 onSurfaceVariant 低透明度叠层与卡片语义色，浅色 /
/// 深色都可用；默认不做动画，需要清晰的等待反馈时传 [pulse] 打开呼吸脉冲。
///
/// 已有外层滚动视图时传 [inline]：骨架改成普通 [Column]，不再嵌套一层
/// 纵向 [ListView]（后者在无界高度约束下会触发布局异常）。
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({
    super.key,
    this.itemCount = 5,
    this.inline = false,
    this.pulse = false,
  });

  /// 占位卡片数量：铺满常见手机首屏即可，不必和数据条数一致。
  final int itemCount;

  /// 作为外层列表的子项渲染：不创建自己的滚动视图，也不加列表边距。
  final bool inline;

  /// 是否显示缓慢的呼吸脉冲。系统开启「减少动态效果」时保持静止。
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (var index = 0; index < itemCount; index++)
        _ListSkeletonCard(
          key: ValueKey('list_skeleton_card_$index'),
          // 宽度略作变化，避免一整屏完全相同的条块显得机械。
          narrowTitle: index.isOdd,
        ),
    ];
    final Widget content = inline
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: cards,
          )
        : ListView.builder(
            // RefreshIndicator 需要可滚动的 child；骨架期间也能下拉。
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: itemCount,
            itemBuilder: (context, index) => cards[index],
          );
    // 骨架只是装饰：读屏时合成一句「正在加载」，别把每条灰块都念出来。
    return Semantics(
      label: '正在加载',
      child: ExcludeSemantics(
        child: pulse ? AppSkeletonPulse(child: content) : content,
      ),
    );
  }
}

class _ListSkeletonCard extends StatelessWidget {
  const _ListSkeletonCard({super.key, required this.narrowTitle});

  final bool narrowTitle;

  @override
  Widget build(BuildContext context) {
    final ink = _SkeletonInk.of(context);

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
                  _SkeletonBar(width: 32, height: 12, color: ink.badge),
                  const SizedBox(width: 6),
                  _SkeletonBar(width: 56, height: 10, color: ink.bar),
                  const Spacer(),
                  _SkeletonBar(width: 68, height: 10, color: ink.bar),
                ],
              ),
              const SizedBox(height: 8),
              FractionallySizedBox(
                widthFactor: narrowTitle ? 0.66 : 0.9,
                child: _SkeletonBar(
                  width: double.infinity,
                  height: 13,
                  radius: 5,
                  color: ink.bar,
                ),
              ),
              const SizedBox(height: 7),
              FractionallySizedBox(
                widthFactor: narrowTitle ? 0.84 : 0.72,
                child: _SkeletonBar(
                  width: double.infinity,
                  height: 10,
                  color: ink.bar,
                ),
              ),
              const SizedBox(height: 5),
              FractionallySizedBox(
                widthFactor: 0.42,
                child: _SkeletonBar(
                  width: double.infinity,
                  height: 10,
                  color: ink.bar,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 研讨室首屏骨架：日期条 + 房间卡。
///
/// 与 [ListSkeleton] 是同一套观感（静态灰块、无闪烁、卡片同底色同圆角），
/// 但形状照着 `study_room_page` 的房间卡排：一行房名 + 人数，随后是 10dp
/// 的房态条和两行时段说明。数据到达后替换成真卡片，落差比通用列表骨架小。
///
/// 这里刻意返回**不可滚动的 Column**：它要跟「正在申请 WebVPN 票据…」
/// 那行状态文案一起放在页面自己的 ListView 里，不能自带滚动视图。
class StudyRoomSkeleton extends StatelessWidget {
  const StudyRoomSkeleton({super.key, this.itemCount = 4});

  /// 占位房间数：铺满常见手机首屏即可，不跟真实的 16 间对齐。
  final int itemCount;

  /// 日期条里胶囊的宽度，照「今天 / 明天 / 周三」的实际宽度取近似值。
  static const _pillWidths = <double>[56, 56, 44, 44, 44, 44, 44];

  @override
  Widget build(BuildContext context) {
    final ink = _SkeletonInk.of(context);
    return Semantics(
      label: '正在加载',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (var index = 0; index < _pillWidths.length; index++) ...[
                  if (index > 0) const SizedBox(width: 8),
                  _SkeletonBar(
                    width: _pillWidths[index],
                    height: 34,
                    radius: 17,
                    color: index == 0 ? ink.badge : ink.bar,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            for (var index = 0; index < itemCount; index++)
              _RoomSkeletonCard(
                key: ValueKey('study_room_skeleton_card_$index'),
                ink: ink,
              ),
          ],
        ),
      ),
    );
  }
}

class _RoomSkeletonCard extends StatelessWidget {
  const _RoomSkeletonCard({super.key, required this.ink});

  final _SkeletonInk ink;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: 0.52,
                      child: _SkeletonBar(
                        width: double.infinity,
                        height: 13,
                        radius: 5,
                        color: ink.bar,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _SkeletonBar(width: 44, height: 10, color: ink.bar),
                ],
              ),
              const SizedBox(height: 9),
              _SkeletonBar(
                width: double.infinity,
                height: 10,
                radius: 5,
                color: ink.bar,
              ),
              const SizedBox(height: 9),
              FractionallySizedBox(
                widthFactor: 0.6,
                child: _SkeletonBar(
                  width: double.infinity,
                  height: 10,
                  color: ink.bar,
                ),
              ),
              const SizedBox(height: 5),
              FractionallySizedBox(
                widthFactor: 0.36,
                child: _SkeletonBar(
                  width: double.infinity,
                  height: 10,
                  color: ink.bar,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 骨架用色：浅色 / 深色都取 onSurfaceVariant 的低透明度叠层。
class _SkeletonInk {
  const _SkeletonInk({required this.bar, required this.badge});

  factory _SkeletonInk.of(BuildContext context) {
    final variant = Theme.of(context).colorScheme.onSurfaceVariant;
    return _SkeletonInk(
      bar: variant.withValues(alpha: 0.12),
      badge: variant.withValues(alpha: 0.18),
    );
  }

  /// 正文条块。
  final Color bar;

  /// 标签 / 选中态条块，比 [bar] 略深一档。
  final Color badge;
}

/// 骨架里的一根灰条。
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
