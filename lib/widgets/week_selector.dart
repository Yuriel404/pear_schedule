import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 周次选择入口。
///
/// 顶部只显示当前选中的周次与状态（本周 / 非本周），点击后弹出横向周次条：
/// 一次显示附近几个周次，可左右滑动浏览，点某一周即切换并关闭弹层。
class WeekSelector extends StatelessWidget {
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

  /// 触发器前景色。为空时跟随 Hero 底色（白字 / 深字）；放在普通浅色
  /// 表面（例如桌面端顶部工具条）时由调用方传入正文色。
  final Color? foreground;

  /// 今天所在周。传入后，触发器与弹层内都标出「本周」。
  final int? currentWeek;

  String get _stateLabel {
    final current = currentWeek;
    if (current == null) return '';
    return value == current ? '本周' : '非本周';
  }

  Future<void> _openPicker(BuildContext context) async {
    if (onChanged == null) return;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => _WeekPickerDialog(
        initialWeek: value,
        currentWeek: currentWeek,
        minWeek: minWeek,
        maxWeek: maxWeek,
      ),
    );
    if (selected != null && context.mounted) {
      onChanged!(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onTrigger = foreground ?? AppColors.heroOnSurface(context);
    final stateLabel = _stateLabel;
    final semanticsLabel =
        '第 $value 周${stateLabel.isEmpty ? '' : '，$stateLabel'}，点击选择周次';
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: Tooltip(
        message: '选择周次',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onChanged == null ? null : () => _openPicker(context),
            borderRadius: BorderRadius.circular(compact ? 12 : 14),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 6 : 8,
                vertical: compact ? 4 : 5,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '第 $value 周',
                        maxLines: 1,
                        style: TextStyle(
                          color: onTrigger,
                          fontSize: compact ? 13 : 15,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                      if (stateLabel.isNotEmpty)
                        Text(
                          stateLabel,
                          maxLines: 1,
                          style: TextStyle(
                            color: onTrigger.withValues(alpha: 0.78),
                            fontSize: compact ? 9 : 10,
                            fontWeight: FontWeight.w500,
                            height: 1.15,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.expand_more_rounded,
                    size: compact ? 18 : 20,
                    color: onTrigger,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹出的横向周次条：固定高度、横向滚动，点选即关闭。
class _WeekPickerDialog extends StatelessWidget {
  const _WeekPickerDialog({
    required this.initialWeek,
    required this.currentWeek,
    required this.minWeek,
    required this.maxWeek,
  });

  final int initialWeek;
  final int? currentWeek;
  final int minWeek;
  final int maxWeek;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Dialog(
      backgroundColor: AppColors.card(context),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '选择周次',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  if (currentWeek != null)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(currentWeek),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.accentDeep(context),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('回到本周'),
                    ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      foregroundColor: textSecondary,
                      minimumSize: const Size(36, 36),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth.clamp(160.0, 260.0);
                  return Align(
                    alignment: Alignment.center,
                    child: _WeekStrip(
                      initialWeek: initialWeek,
                      currentWeek: currentWeek,
                      minWeek: minWeek,
                      maxWeek: maxWeek,
                      viewportWidth: width,
                      foreground: textPrimary,
                      highlight: AppColors.accentDeep(context),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekStrip extends StatefulWidget {
  const _WeekStrip({
    required this.initialWeek,
    required this.currentWeek,
    required this.minWeek,
    required this.maxWeek,
    required this.viewportWidth,
    required this.foreground,
    required this.highlight,
  });

  final int initialWeek;
  final int? currentWeek;
  final int minWeek;
  final int maxWeek;
  final double viewportWidth;
  final Color foreground;
  final Color highlight;

  @override
  State<_WeekStrip> createState() => _WeekStripState();
}

class _WeekStripState extends State<_WeekStrip> {
  static const double _itemExtent = 52;
  static const double _height = 64;

  late final ScrollController _controller;

  double _maxScrollOffset() {
    final count = widget.maxWeek - widget.minWeek + 1;
    return (count * _itemExtent - widget.viewportWidth).clamp(
      0.0,
      double.infinity,
    );
  }

  /// 让当前选中的周次落在条中央；首尾由滚动边界自然贴齐。
  double _centeredOffset(int week) {
    final clamped = week.clamp(widget.minWeek, widget.maxWeek);
    final index = clamped - widget.minWeek;
    final raw = (index + 0.5) * _itemExtent - widget.viewportWidth / 2;
    return raw.clamp(0.0, _maxScrollOffset());
  }

  @override
  void initState() {
    super.initState();
    _controller = ScrollController(
      initialScrollOffset: _centeredOffset(widget.initialWeek),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.maxWeek - widget.minWeek + 1;
    return SizedBox(
      key: const ValueKey('week-strip'),
      width: widget.viewportWidth,
      height: _height,
      child: ListView.builder(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        itemExtent: _itemExtent,
        itemCount: count,
        padding: EdgeInsets.zero,
        physics: const ClampingScrollPhysics(),
        itemBuilder: (context, index) {
          final week = widget.minWeek + index;
          return _WeekPill(
            key: ValueKey('week-option-$week'),
            week: week,
            selected: week == widget.initialWeek,
            currentWeek: widget.currentWeek,
            foreground: widget.foreground,
            highlight: widget.highlight,
            onTap: () => Navigator.of(context).pop(week),
          );
        },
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
    required this.foreground,
    required this.highlight,
    required this.onTap,
  });

  final int week;
  final bool selected;
  final int? currentWeek;
  final Color foreground;
  final Color highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCurrent = week == currentWeek;
    final badge = isCurrent
        ? '本周'
        : (selected && currentWeek != null ? '非本周' : null);
    final label = badge == null ? '第 $week 周' : '第 $week 周，$badge';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected
              ? highlight.withValues(alpha: 0.14)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected
                  ? highlight.withValues(alpha: 0.5)
                  : Colors.transparent,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '第 $week 周',
                    maxLines: 1,
                    style: TextStyle(
                      color: selected
                          ? highlight
                          : foreground.withValues(alpha: 0.78),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                  if (badge != null)
                    Text(
                      badge,
                      maxLines: 1,
                      style: TextStyle(
                        color: isCurrent
                            ? highlight
                            : foreground.withValues(alpha: 0.68),
                        fontSize: 9.5,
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
    );
  }
}
