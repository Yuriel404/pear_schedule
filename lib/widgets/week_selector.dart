import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 横向周次选择条。
///
/// 不再使用下拉菜单：一次只露出选中周附近的几个周次，左右滑动浏览，
/// 点某一周切换。选中项自动滚到中间；当前周显示「本周」，选中的非本周
/// 显示「非本周」。紧凑抬头与宽屏工具条共用，尺寸由 [compact] 决定。
class WeekSelector extends StatefulWidget {
  const WeekSelector({
    super.key,
    required this.compact,
    required this.value,
    required this.minWeek,
    required this.maxWeek,
    required this.onChanged,
    this.foreground,
    this.currentWeek,
  });

  final bool compact;
  final int value;
  final int minWeek;
  final int maxWeek;
  final ValueChanged<int>? onChanged;

  /// 选择条的前景色。为空时跟随 Hero 底色（白字 / 深字）；放在普通浅色
  /// 表面（例如桌面端顶部工具条）时由调用方传入正文色。
  final Color? foreground;

  /// 今天所在周。传入后，当前周显示「本周」徽标，非本周的选中项显示「非本周」。
  final int? currentWeek;

  @override
  State<WeekSelector> createState() => _WeekSelectorState();
}

class _WeekSelectorState extends State<WeekSelector> {
  late final ScrollController _controller;

  double get _itemExtent => widget.compact ? 52 : 58;

  /// 紧凑模式露出 2.5 个周次，宽屏完整露出 3 个。
  double get _viewportWidth =>
      widget.compact ? _itemExtent * 2.5 : _itemExtent * 3;

  double get _height => widget.compact ? 36 : 40;

  int get _count => widget.maxWeek - widget.minWeek + 1;

  double _maxScrollOffset() {
    final content = _count * _itemExtent;
    return (content - _viewportWidth).clamp(0.0, double.infinity);
  }

  /// 让选中的周次落在视口中间；首尾两端由滚动边界自然对齐。
  double _centeredOffset(int week) {
    final clamped = week.clamp(widget.minWeek, widget.maxWeek);
    final index = clamped - widget.minWeek;
    final raw = (index + 0.5) * _itemExtent - _viewportWidth / 2;
    return raw.clamp(0.0, _maxScrollOffset());
  }

  @override
  void initState() {
    super.initState();
    _controller = ScrollController(
      initialScrollOffset: _centeredOffset(widget.value),
    );
  }

  @override
  void didUpdateWidget(covariant WeekSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value &&
        oldWidget.minWeek == widget.minWeek &&
        oldWidget.maxWeek == widget.maxWeek &&
        oldWidget.compact == widget.compact) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final target = _centeredOffset(widget.value);
      if ((_controller.offset - target).abs() < 0.5) return;
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onTrigger = widget.foreground ?? AppColors.heroOnSurface(context);
    return SizedBox(
      key: const ValueKey('week-strip'),
      width: _viewportWidth,
      height: _height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ListView.builder(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          itemExtent: _itemExtent,
          itemCount: _count,
          padding: EdgeInsets.zero,
          physics: widget.onChanged == null
              ? const NeverScrollableScrollPhysics()
              : const ClampingScrollPhysics(),
          itemBuilder: (context, index) {
            final week = widget.minWeek + index;
            return _WeekPill(
              key: ValueKey('week-option-$week'),
              week: week,
              selected: week == widget.value,
              currentWeek: widget.currentWeek,
              enabled: widget.onChanged != null,
              foreground: onTrigger,
              fontSize: widget.compact ? 11.5 : 12.5,
              badgeSize: widget.compact ? 8.5 : 9.5,
              onTap: widget.onChanged == null
                  ? null
                  : () => widget.onChanged!(week),
            );
          },
        ),
      ),
    );
  }
}

class _WeekPill extends StatelessWidget {
  const _WeekPill({
    super.key,
    required this.week,
    required this.selected,
    required this.currentWeek,
    required this.enabled,
    required this.foreground,
    required this.fontSize,
    required this.badgeSize,
    required this.onTap,
  });

  final int week;
  final bool selected;
  final int? currentWeek;
  final bool enabled;
  final Color foreground;
  final double fontSize;
  final double badgeSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badge = week == currentWeek
        ? '本周'
        : (selected && currentWeek != null ? '非本周' : null);
    final label = badge == null ? '第 $week 周' : '第 $week 周，$badge';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected
              ? foreground.withValues(alpha: 0.16)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected
                  ? foreground.withValues(alpha: 0.48)
                  : Colors.transparent,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: Center(
              // 大字号下整体等比缩小，周次条高度不随系统字号撑破抬头。
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '第 $week 周',
                      maxLines: 1,
                      style: TextStyle(
                        color: foreground.withValues(
                          alpha: selected ? 1 : 0.72,
                        ),
                        fontSize: fontSize,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                    if (badge != null)
                      Text(
                        badge,
                        maxLines: 1,
                        style: TextStyle(
                          color: foreground.withValues(alpha: 0.8),
                          fontSize: badgeSize,
                          fontWeight: FontWeight.w600,
                          height: 1.15,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
