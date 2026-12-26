import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/motion_spec.dart';
import 'press_scale.dart';

/// 周次选择入口。
///
/// 顶部只显示当前选中的周次与状态（本周 / 非本周），点击由外层在顶部横条
/// 下方弹出周次选择浮层（见 [showWeekPicker]）；这里只负责触发。
class WeekSelector extends StatelessWidget {
  const WeekSelector({
    super.key,
    required this.compact,
    required this.value,
    required this.currentWeek,
    required this.onTap,
    this.onBackToCurrent,
    this.foreground,
    this.prominent = false,
  });

  final bool compact;
  final int value;

  /// 今天所在周。传入后，触发器标出「本周」或「非本周」。
  final int? currentWeek;

  /// 打开 / 关闭周次选择条；为空表示当前不可选择。
  final VoidCallback? onTap;

  /// 「回本周」：仅在当前不是本周且提供时显示在「非本周」旁边。
  final VoidCallback? onBackToCurrent;

  /// 触发器前景色。为空时跟随 Hero 底色（白字 / 深字）；放在普通浅色
  /// 表面（例如桌面端顶部工具条）时由调用方传入正文色。
  final Color? foreground;

  /// 作为页面主标题使用：放大周次并显示下拉箭头，不额外显示「本周」状态行。
  /// 默认保持旧的紧凑样式，供原课表抬头继续使用。
  final bool prominent;

  String get _stateLabel {
    final current = currentWeek;
    if (current == null) return '';
    return value == current ? '本周' : '非本周';
  }

  @override
  Widget build(BuildContext context) {
    final onTrigger = foreground ?? AppColors.heroOnSurface(context);
    final stateLabel = _stateLabel;
    final showBack = onBackToCurrent != null && stateLabel == '非本周';
    final semanticsLabel =
        '第 $value 周${stateLabel.isEmpty ? '' : '，$stateLabel'}，点击选择周次';
    final selector = Semantics(
      button: true,
      label: semanticsLabel,
      child: Tooltip(
        message: '选择周次',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(compact ? 12 : 14),
            child: prominent
                ? ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 2 : 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '第 $value 周',
                            maxLines: 1,
                            style: TextStyle(
                              color: onTrigger,
                              fontSize: compact ? 21 : 22,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                          if (onTap != null) ...[
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 20,
                              color: onTrigger.withValues(alpha: 0.68),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 6 : 8,
                      vertical: compact ? 4 : 5,
                    ),
                    child: Column(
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
                  ),
          ),
        ),
      ),
    );
    if (onTap == null) {
      final locked = Opacity(opacity: 0.55, child: selector);
      if (!showBack) return locked;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          locked,
          const SizedBox(width: 4),
          _BackToCurrentChip(color: onTrigger, onTap: onBackToCurrent!),
        ],
      );
    }
    if (!showBack) return selector;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: prominent
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.end,
      children: [
        selector,
        prominent
            ? const SizedBox(width: 4)
            : const SizedBox(width: 2),
        Padding(
          padding: prominent
              ? EdgeInsets.zero
              : EdgeInsets.only(bottom: compact ? 4 : 5),
          child: _BackToCurrentChip(
            color: onTrigger,
            onTap: onBackToCurrent!,
          ),
        ),
      ],
    );
  }
}

/// 「非本周」旁的小胶囊按钮：同用触发器前景色，描边透明底，和周围文字同族。
class _BackToCurrentChip extends StatelessWidget {
  const _BackToCurrentChip({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '回到本周',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('week-selector-back-to-current'),
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: color.withValues(alpha: 0.3),
                width: 0.8,
              ),
            ),
            child: Text(
              '回本周',
              maxLines: 1,
              style: TextStyle(
                color: color,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                height: 1.15,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 在 [anchorRect] 下方弹出周次选择浮层。
///
/// 浮层按五个周次一组横向分页，左右滑动整组吸附；点击某一周即选中并收起。
/// 点击或滑动浮层外部、向下滑动浮层、按 Esc / 系统返回键都会关闭。
Future<void> showWeekPicker({
  required BuildContext context,
  required Rect anchorRect,
  required int initialWeek,
  required int? currentWeek,
  required int minWeek,
  required int maxWeek,
  required ValueChanged<int> onSelected,
}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final route = _WeekPickerRoute<void>(
    anchorRect: anchorRect,
    barrierColor: Colors.black.withValues(
      alpha: AppColors.isDark(context) ? 0.3 : 0.08,
    ),
    barrierLabel: '关闭周次选择',
    transitionDuration: reduceMotion ? Duration.zero : MotionSpec.medium,
    reverseDuration: reduceMotion ? Duration.zero : MotionSpec.short,
    pageBuilder: (popupContext, animation, secondaryAnimation) =>
        _WeekPickerPopup(
          anchorRect: anchorRect,
          animation: animation,
          initialWeek: initialWeek,
          currentWeek: currentWeek,
          minWeek: minWeek,
          maxWeek: maxWeek,
          onSelected: onSelected,
        ),
    transitionBuilder: (context, animation, secondaryAnimation, child) => child,
  );
  return Navigator.of(context, rootNavigator: true).push<void>(route);
}

/// 周次选择浮层的路由。
///
/// 退出比进入更快，和 [MotionSpec] 的弹层节奏保持一致；[RawDialogRoute]
/// 的默认退出时长与进入相同，所以这里单独覆盖。
class _WeekPickerRoute<T> extends RawDialogRoute<T> {
  _WeekPickerRoute({
    required super.pageBuilder,
    required super.barrierColor,
    required super.barrierLabel,
    required super.transitionDuration,
    required Duration reverseDuration,
    required super.transitionBuilder,
    required this.anchorRect,
  }) : _reverseDuration = reverseDuration,
       super(barrierDismissible: false, requestFocus: true);

  final Rect anchorRect;
  final Duration _reverseDuration;

  @override
  Duration get reverseTransitionDuration => _reverseDuration;
}

/// 带动效、遮罩与多种收回方式的周次选择浮层。
class _WeekPickerPopup extends StatefulWidget {
  const _WeekPickerPopup({
    required this.anchorRect,
    required this.animation,
    required this.initialWeek,
    required this.currentWeek,
    required this.minWeek,
    required this.maxWeek,
    required this.onSelected,
  });

  final Rect anchorRect;
  final Animation<double> animation;
  final int initialWeek;
  final int? currentWeek;
  final int minWeek;
  final int maxWeek;
  final ValueChanged<int> onSelected;

  @override
  State<_WeekPickerPopup> createState() => _WeekPickerPopupState();
}

class _WeekPickerPopupState extends State<_WeekPickerPopup> {
  late final CurvedAnimation _progress;
  late final Animation<Offset> _slide;
  late final Animation<double> _scale;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _progress = CurvedAnimation(
      parent: widget.animation,
      curve: MotionSpec.emphasizedDecelerate,
      reverseCurve: MotionSpec.emphasizedAccelerate,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.08),
      end: Offset.zero,
    ).animate(_progress);
    _scale = Tween<double>(begin: 0.94, end: 1).animate(_progress);
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const margin = 4.0;
            const gap = 6.0;
            final overlaySize = Size(
              constraints.maxWidth,
              constraints.maxHeight,
            );
            final availableWidth = math.max(
              0.0,
              overlaySize.width - margin * 2,
            );
            final width = math
                .min(widget.anchorRect.width, 420.0)
                .clamp(0.0, availableWidth)
                .toDouble();
            final minLeft = math.min(margin, overlaySize.width - width);
            final maxLeft = math.max(
              minLeft,
              overlaySize.width - width - margin,
            );
            final rawLeft =
                widget.anchorRect.left + (widget.anchorRect.width - width) / 2;
            final left = rawLeft.clamp(minLeft, maxLeft).toDouble();
            final bottomInset = 8.0 + MediaQuery.paddingOf(context).bottom;
            final maxTop = math.max(
              0.0,
              overlaySize.height - WeekPickerPanel.panelHeight - bottomInset,
            );
            final top = (widget.anchorRect.bottom + gap)
                .clamp(0.0, maxTop)
                .toDouble();
            return Stack(
              children: [
                Positioned.fill(
                  child: Semantics(
                    button: true,
                    label: '关闭周次选择',
                    child: Listener(
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent) _close();
                      },
                      onPointerPanZoomStart: (_) => _close(),
                      child: GestureDetector(
                        key: const ValueKey('week-picker-backdrop'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _close,
                        onPanStart: (_) => _close(),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: left,
                  top: top,
                  width: width,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: (_) => _close(),
                    child: FadeTransition(
                      opacity: _progress,
                      child: SlideTransition(
                        position: _slide,
                        child: ScaleTransition(
                          scale: _scale,
                          alignment: Alignment.topCenter,
                          child: WeekPickerPanel(
                            initialWeek: widget.initialWeek,
                            currentWeek: widget.currentWeek,
                            minWeek: widget.minWeek,
                            maxWeek: widget.maxWeek,
                            onSelected: (week) {
                              widget.onSelected(week);
                              _close();
                            },
                            onClose: _close,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 顶部横条下方弹出的周次选择面板。
///
/// 每页固定五个周次，左右滑动整组切换并吸附；点击任一周次即回调选中，
/// 点击已选中的周次只触发关闭。是否在选中后收起由外层决定。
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

  /// 每页展示的周次数，同时也是左右滑动一次切换的周数。
  static const int weeksPerPage = 5;

  /// 面板高度，供浮层计算下方可用空间。
  static const double panelHeight = 86;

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
  late final PageController _controller;
  late int _pageIndex;
  late int _selectedIndex;

  int get _count => widget.maxWeek - widget.minWeek + 1;

  int get _pageCount =>
      (_count + WeekPickerPanel.weeksPerPage - 1) ~/
      WeekPickerPanel.weeksPerPage;

  int get _selectedWeek => widget.minWeek + _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex =
        widget.initialWeek.clamp(widget.minWeek, widget.maxWeek) -
        widget.minWeek;
    _pageIndex = _selectedIndex ~/ WeekPickerPanel.weeksPerPage;
    _controller = PageController(initialPage: _pageIndex);
  }

  @override
  void didUpdateWidget(WeekPickerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialWeek == widget.initialWeek &&
        oldWidget.minWeek == widget.minWeek &&
        oldWidget.maxWeek == widget.maxWeek) {
      return;
    }
    _selectedIndex =
        widget.initialWeek.clamp(widget.minWeek, widget.maxWeek) -
        widget.minWeek;
    final page = _selectedIndex ~/ WeekPickerPanel.weeksPerPage;
    if (page != _pageIndex) {
      _pageIndex = page;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controller.hasClients) {
          _controller.jumpToPage(page);
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onPageChanged(int page) {
    if (page == _pageIndex || !mounted) return;
    setState(() => _pageIndex = page);
  }

  void _handleTap(int week) {
    final index = week - widget.minWeek;
    if (index == _selectedIndex) {
      widget.onClose?.call();
      return;
    }
    setState(() => _selectedIndex = index);
    widget.onSelected(week);
  }

  Widget _buildWeekCell(BuildContext context, int week) {
    final selected = week == _selectedWeek;
    final isCurrentWeek = week == widget.currentWeek;
    final accent = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final badge = isCurrentWeek
        ? '本周'
        : (selected && widget.currentWeek != null ? '非本周' : null);
    final semanticsLabel = badge == null ? '第 $week 周' : '第 $week 周，$badge';
    final foreground = selected ? Colors.white : textPrimary;
    final badgeColor = selected
        ? Colors.white.withValues(alpha: 0.84)
        : (isCurrentWeek ? accent : textSecondary.withValues(alpha: 0.9));
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Semantics(
          button: true,
          selected: selected,
          label: semanticsLabel,
          excludeSemantics: true,
          child: PressScale(
            key: ValueKey('week-picker-week-$week'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => _handleTap(week),
            child: AnimatedContainer(
              duration: MotionSpec.durationOf(context, MotionSpec.state),
              curve: MotionSpec.decelerate,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? accent
                    : isCurrentWeek
                    ? AppColors.accentTint(context).withValues(alpha: 0.6)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected || !isCurrentWeek
                      ? Colors.transparent
                      : accent.withValues(alpha: 0.14),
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
                      color: foreground,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (badge != null)
                    Text(
                      badge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: badgeColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        height: 1.1,
                      ),
                    )
                  else
                    const SizedBox(height: 11),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final rows = <Widget>[];
    for (var page = 0; page < _pageCount; page++) {
      final firstIndex = page * WeekPickerPanel.weeksPerPage;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (
              var offset = 0;
              offset < WeekPickerPanel.weeksPerPage;
              offset++
            )
              if (firstIndex + offset < _count)
                _buildWeekCell(context, widget.minWeek + firstIndex + offset)
              else
                const Expanded(child: SizedBox.shrink()),
          ],
        ),
      );
    }
    return Container(
      key: const ValueKey('week-picker-panel'),
      height: WeekPickerPanel.panelHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 28,
            spreadRadius: -4,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: AppColors.surfaceHigh(context),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: AppColors.divider(context).withValues(alpha: 0.9),
              width: 0.8,
            ),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 60,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: const {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.mouse,
                          PointerDeviceKind.stylus,
                          PointerDeviceKind.invertedStylus,
                          PointerDeviceKind.trackpad,
                        },
                      ),
                      child: PageView.builder(
                        key: const ValueKey('week-picker-pages'),
                        controller: _controller,
                        itemCount: _pageCount,
                        physics: const PageScrollPhysics(),
                        onPageChanged: _onPageChanged,
                        itemBuilder: (context, page) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: rows[page],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var page = 0; page < _pageCount; page++)
                          AnimatedContainer(
                            duration: MotionSpec.durationOf(
                              context,
                              MotionSpec.state,
                            ),
                            curve: MotionSpec.standard,
                            width: page == _pageIndex ? 16 : 5,
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: page == _pageIndex
                                  ? accent
                                  : accent.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                      ],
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
