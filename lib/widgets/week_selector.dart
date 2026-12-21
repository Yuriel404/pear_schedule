import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 周次选择入口。
///
/// 顶部只显示当前选中的周次与状态（本周 / 非本周），点击由外层在顶部横条
/// 下方弹出横向周次条（见 [WeekPickerPanel]）；这里只负责触发。
class WeekSelector extends StatelessWidget {
  const WeekSelector({
    super.key,
    required this.compact,
    required this.value,
    required this.currentWeek,
    required this.onTap,
    this.expanded = false,
    this.foreground,
  });

  final bool compact;
  final int value;

  /// 今天所在周。传入后，触发器标出「本周」或「非本周」。
  final int? currentWeek;

  /// 打开 / 关闭周次选择条；为空表示当前不可选择。
  final VoidCallback? onTap;

  /// 周次选择条是否正在下方展开。
  final bool expanded;

  /// 触发器前景色。为空时跟随 Hero 底色（白字 / 深字）；放在普通浅色
  /// 表面（例如桌面端顶部工具条）时由调用方传入正文色。
  final Color? foreground;

  String get _stateLabel {
    final current = currentWeek;
    if (current == null) return '';
    return value == current ? '本周' : '非本周';
  }

  @override
  Widget build(BuildContext context) {
    final onTrigger = foreground ?? AppColors.heroOnSurface(context);
    final stateLabel = _stateLabel;
    final semanticsLabel =
        '第 $value 周${stateLabel.isEmpty ? '' : '，$stateLabel'}，点击选择周次';
    final trigger = Semantics(
      button: true,
      label: semanticsLabel,
      child: Tooltip(
        message: '选择周次',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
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
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: compact ? 18 : 20,
                      color: onTrigger,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (onTap != null) return trigger;
    return Opacity(opacity: 0.55, child: trigger);
  }
}

/// 顶部横条下方弹出的横向周次条。
///
/// 用 [PageView] 做分页吸附：左右滑动松手后自动对齐到最近一周并带动画，
/// 不提供翻页箭头。滑动到某一周即选中；再次点击居中的那一周关闭弹层。
class WeekPickerPanel extends StatefulWidget {
  const WeekPickerPanel({
    super.key,
    required this.initialWeek,
    required this.currentWeek,
    required this.minWeek,
    required this.maxWeek,
    required this.onSelected,
    this.onClose,
  });

  final int initialWeek;
  final int? currentWeek;
  final int minWeek;
  final int maxWeek;
  final ValueChanged<int> onSelected;
  final VoidCallback? onClose;

  @override
  State<WeekPickerPanel> createState() => _WeekPickerPanelState();
}

class _WeekPickerPanelState extends State<WeekPickerPanel> {
  static const double _viewportFraction = 0.26;

  late final PageController _controller;
  late int _currentIndex;

  int get _count => widget.maxWeek - widget.minWeek + 1;

  @override
  void initState() {
    super.initState();
    _currentIndex =
        widget.initialWeek.clamp(widget.minWeek, widget.maxWeek) -
        widget.minWeek;
    _controller = PageController(
      viewportFraction: _viewportFraction,
      initialPage: _currentIndex,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
    widget.onSelected(widget.minWeek + index);
  }

  void _handleTap(int index) {
    if (index == _currentIndex) {
      widget.onClose?.call();
      return;
    }
    _controller.animateToPage(
      index,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Container(
      key: const ValueKey('week-picker-panel'),
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider(context)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: PageView.builder(
        controller: _controller,
        itemCount: _count,
        physics: const PageScrollPhysics(),
        onPageChanged: _onPageChanged,
        itemBuilder: (context, index) {
          final week = widget.minWeek + index;
          final selected = index == _currentIndex;
          final isCurrentWeek = week == widget.currentWeek;
          final badge = isCurrentWeek
              ? '本周'
              : (selected && widget.currentWeek != null ? '非本周' : null);
          final semanticsLabel = badge == null
              ? '第 $week 周'
              : '第 $week 周，$badge';
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Semantics(
              button: true,
              selected: selected,
              label: semanticsLabel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _handleTap(index),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? accent.withValues(alpha: 0.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected
                          ? accent.withValues(alpha: 0.45)
                          : Colors.transparent,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '第 $week 周',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected ? accent : textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                        ),
                      ),
                      if (badge != null)
                        Text(
                          badge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isCurrentWeek
                                ? accent
                                : textSecondary.withValues(alpha: 0.9),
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
          );
        },
      ),
    );
  }
}
