import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import 'list_skeleton.dart';

/// 导师信息相关页面的加载反馈：顶部一条持续流动的进度条，首屏无数据时
/// 再补一组与真实列表同几何的脉冲骨架。
///
/// 进度条是不确定进度：镜像索引走一次普通 HTTP GET，没有暴露可用的
/// 已接收字节数，因此不伪造百分比。系统开启「减少动态效果」时骨架停在
/// 不透明状态，进度条继续承担加载状态提示。
class MentorLoading extends StatelessWidget {
  const MentorLoading({super.key, this.itemCount = 0});

  /// 大于 0 时在进度条下方显示对应数量的骨架卡片；刷新已有缓存时传 0，
  /// 只保留顶部进度条，不遮住已经显示的内容。
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final track = AppColors.cardSoft(context);
    final Widget bar = ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        minHeight: 3,
        color: accent,
        backgroundColor: track,
      ),
    );

    return Semantics(
      label: '正在加载',
      liveRegion: true,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            if (itemCount > 0) ...[
              const SizedBox(height: 12),
              ListSkeleton(itemCount: itemCount, inline: true, pulse: true),
            ],
          ],
        ),
      ),
    );
  }
}
