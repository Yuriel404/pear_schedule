import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/motion_spec.dart';
import '../models/exam_score_carousel_item.dart';

/// 应用中心顶部的「新增」轮播条。
///
/// 只负责展示与自动翻页，条目的来源、已读登记由调用方（应用中心）处理；
/// 没有条目时不占位。右侧的关闭按钮收起整条轮播。
class ExamScoreCarousel extends StatefulWidget {
  const ExamScoreCarousel({
    super.key,
    required this.items,
    required this.onTapItem,
    this.visitedKeys = const <String>{},
    this.onShown,
    this.onDismiss,
    this.interval = const Duration(seconds: 4),
  });

  final List<ExamScoreCarouselItem> items;
  final ValueChanged<ExamScoreCarouselItem> onTapItem;

  /// 已经点开过的条目 key：仍留在轮播里，但按「已查看」弱化显示。
  ///
  /// 误触后不会以为提醒被吞了，用户还能再次点开或手动关闭整条。
  final Set<String> visitedKeys;

  /// 某条已经在轮播里完整展示过后回调：调用方据此登记「已展示」。
  final ValueChanged<ExamScoreCarouselItem>? onShown;

  /// 点右侧关闭按钮：调用方收起整条并写入偏好。
  final VoidCallback? onDismiss;

  final Duration interval;

  @override
  State<ExamScoreCarousel> createState() => _ExamScoreCarouselState();
}

class _ExamScoreCarouselState extends State<ExamScoreCarousel> {
  late final PageController _controller = PageController();
  Timer? _timer;
  int _index = 0;

  /// 已经通过「翻页完整展示」回调过的条目，避免重复登记。
  final Set<String> _shownKeys = <String>{};

  /// 当前页停留多久才算看过：首条在屏幕上停足两秒、其余页停足一秒。
  static const _firstShownDwell = Duration(seconds: 2);
  static const _shownDwell = Duration(seconds: 1);

  Timer? _dwellTimer;

  @override
  void initState() {
    super.initState();
    _scheduleShownReport(_index);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restartTimer();
  }

  /// 当前页停够时间才回调「已展示」：快速滑过不算看过。
  void _scheduleShownReport(int index) {
    _dwellTimer?.cancel();
    if (index < 0 || index >= widget.items.length) return;
    final item = widget.items[index];
    _dwellTimer = Timer(index == 0 ? _firstShownDwell : _shownDwell, () {
      if (!mounted) return;
      if (_index != index || index >= widget.items.length) return;
      if (widget.items[index].key != item.key) return;
      _reportShown(item);
    });
  }

  void _reportShown(ExamScoreCarouselItem item) {
    if (!_shownKeys.add(item.key)) return;
    widget.onShown?.call(item);
  }

  @override
  void didUpdateWidget(covariant ExamScoreCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final listChanged =
        oldWidget.items.length != widget.items.length ||
        !_sameItems(oldWidget.items, widget.items);
    if (listChanged) {
      _index = 0;
      _shownKeys.clear();
      if (_controller.hasClients) {
        _controller.jumpToPage(0);
      }
      _restartTimer();
      _scheduleShownReport(_index);
    }
  }

  bool _sameItems(
    List<ExamScoreCarouselItem> a,
    List<ExamScoreCarouselItem> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].key != b[i].key) return false;
    }
    return true;
  }

  void _restartTimer() {
    _timer?.cancel();
    if (widget.items.length < 2 || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _timer = Timer.periodic(widget.interval, (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_index + 1) % widget.items.length;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _dwellTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 84,
            child: Row(
              children: [
                const SizedBox(width: 14),
                Icon(
                  items[_index].isExam
                      ? Icons.event_note_rounded
                      : Icons.school_rounded,
                  size: 24,
                  color: accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: items.length,
                    onPageChanged: (value) {
                      setState(() => _index = value);
                      _scheduleShownReport(value);
                    },
                    itemBuilder: (context, index) => _CarouselSlide(
                      item: items[index],
                      visited: widget.visitedKeys.contains(items[index].key),
                      onTap: () => widget.onTapItem(items[index]),
                    ),
                  ),
                ),
                if (widget.onDismiss != null)
                  IconButton(
                    tooltip: '关闭',
                    onPressed: widget.onDismiss,
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: secondary,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    splashRadius: 20,
                  )
                else
                  const SizedBox(width: 14),
              ],
            ),
          ),
          if (items.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: _CarouselDots(
                count: items.length,
                index: _index,
                accent: accent,
              ),
            ),
          // 底部一条细分隔线之外的留白，与下方卡片区隔开。
          SizedBox(height: 2, child: DecoratedBox(
            decoration: BoxDecoration(color: secondary.withValues(alpha: 0.04)),
          )),
        ],
      ),
    );
  }
}

/// 轮播底部的圆点指示：最多同时显示 5 个，始终单行。
///
/// 条目超过 5 个时不换行、不溢出：圆点按当前页形成滑动窗口，内容仍可继续
/// 左右滑动或自动翻页。每个圆点仍对应真实页序，不与其它页共用。
class _CarouselDots extends StatelessWidget {
  const _CarouselDots({
    required this.count,
    required this.index,
    required this.accent,
  });

  static const int maxVisible = 5;

  final int count;
  final int index;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final visible = count < maxVisible ? count : maxVisible;
    var start = index - visible ~/ 2;
    if (start < 0) start = 0;
    final maxStart = count - visible;
    if (start > maxStart) start = maxStart;
    final duration = MotionSpec.durationOf(context, MotionSpec.state);
    final curve = MotionSpec.curveOf(context, MotionSpec.standard);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = start; i < start + visible; i++)
          Padding(
            padding: EdgeInsets.only(left: i == start ? 0 : 4),
            child: AnimatedContainer(
              key: ValueKey('exam-score-carousel-dot-$i'),
              duration: duration,
              curve: curve,
              width: i == index ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == index ? accent : accent.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
      ],
    );
  }
}

class _CarouselSlide extends StatelessWidget {
  const _CarouselSlide({
    required this.item,
    required this.visited,
    required this.onTap,
  });

  final ExamScoreCarouselItem item;

  /// 已经点开过：弱化显示，但仍保留、可再次点击。
  final bool visited;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final dim = secondary.withValues(alpha: 0.6);
    return Semantics(
      button: true,
      label:
          '${item.typeLabel} ${item.courseName}${item.hasDetail ? ' ${item.detail}' : ''}${visited ? '，已查看' : ''}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.typeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        color: visited ? dim : accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    for (final line in item.contentLines)
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.25,
                          fontWeight: line == item.courseName
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: visited
                              ? dim
                              : line == item.courseName
                              ? primary
                              : secondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (visited) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 16,
                  color: dim,
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: visited ? dim : accent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
