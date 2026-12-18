import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/motion_spec.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_view_mode.dart';

/// 周一到周日的单字标签，日程页与课程表共用同一套口径。
const List<String> kAgendaWeekdayLabels = ['一', '二', '三', '四', '五', '六', '日'];

/// 周条的动态高度：系统字体放大时一起长高，避免星期、日期和圆点互相挤压。
double agendaWeekStripHeight(BuildContext context) {
  final scale = (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(
    1.0,
    2.0,
  );
  return 58 + (scale - 1) * 28;
}

double _headerTextScale(BuildContext context) =>
    (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(1.0, 2.0);

/// 月标题：同月只写一次年月，跨月/跨年时写完整区间。
String agendaMonthLabel(DateTime weekStart) {
  final end = weekStart.add(const Duration(days: 6));
  if (weekStart.year == end.year && weekStart.month == end.month) {
    return '${weekStart.year} 年 ${weekStart.month} 月';
  }
  if (weekStart.year == end.year) {
    return '${weekStart.year} 年 ${weekStart.month} 月 – ${end.month} 月';
  }
  return '${weekStart.year} 年 ${weekStart.month} 月 – '
      '${end.year} 年 ${end.month} 月';
}

/// 日程页顶部的月份导航。
///
/// 点月份标题选日期，两侧箭头按天前后移动；不在今天时右侧出现可点的
/// 「今天」。所有按钮保留 44 逻辑像素的命中区，视觉上仍是紧凑的工具条。
class AgendaMonthNavigation extends StatelessWidget {
  const AgendaMonthNavigation({
    super.key,
    required this.label,
    required this.isToday,
    required this.onPreviousDay,
    required this.onNextDay,
    required this.onToday,
    required this.onPickDate,
    this.previousLabel = '前一天',
    this.nextLabel = '后一天',
  });

  final String label;
  final bool isToday;
  final VoidCallback onPreviousDay;
  final VoidCallback onNextDay;
  final VoidCallback onToday;
  final VoidCallback onPickDate;

  /// 随当前视图变化的导航提示：日视图是「前一天」，月视图是「上个月」。
  final String previousLabel;
  final String nextLabel;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final ink = AppColors.navSelected(context);
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: '选择日期',
              child: Semantics(
                button: true,
                excludeSemantics: true,
                label: '选择日期，$label',
                child: InkWell(
                  key: const ValueKey('agenda-month-picker'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: onPickDate,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                              letterSpacing: 0.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(Icons.expand_more_rounded, size: 18, color: ink),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          _NavIconButton(
            key: const ValueKey('agenda-previous-day'),
            tooltip: '$previousLabel (←)',
            icon: Icons.chevron_left_rounded,
            onTap: onPreviousDay,
            color: secondary,
          ),
          _NavIconButton(
            key: const ValueKey('agenda-next-day'),
            tooltip: '$nextLabel (→)',
            icon: Icons.chevron_right_rounded,
            onTap: onNextDay,
            color: secondary,
          ),
          const SizedBox(width: 2),
          _TodayPill(isToday: isToday, onTap: onToday),
        ],
      ),
    );
  }
}

class _NavIconButton extends StatelessWidget {
  const _NavIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    required this.color,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 23, color: color),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        splashRadius: 22,
      ),
    );
  }
}

/// 不在今天时是「回到今天」动作；已在今天时退化为状态标签，避免无效点击。
class _TodayPill extends StatelessWidget {
  const _TodayPill({required this.isToday, required this.onTap});

  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = AppColors.navSelected(context);
    final background = AppColors.accentTint(context);
    final pill = Container(
      height: 32,
      constraints: const BoxConstraints(minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '今天',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
    if (isToday) {
      return Semantics(
        container: true,
        excludeSemantics: true,
        label: '正在查看今天',
        child: SizedBox(height: 44, child: Center(child: pill)),
      );
    }
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '回到今天',
      child: Tooltip(
        message: '回到今天 (T)',
        child: InkWell(
          key: const ValueKey('agenda-today'),
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: SizedBox(height: 44, child: Center(child: pill)),
        ),
      ),
    );
  }
}

/// 日程页的视图分段：周入口 / 日 / 月 / 清单。
///
/// 「周」不是日程页内部视图，而是打开原课表页的入口；选中的永远只会是
/// 日 / 月 / 清单之一。各段等宽并放进横向滚动容器，避免窄屏挤压。
class AgendaViewModeSwitch extends StatelessWidget {
  const AgendaViewModeSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.onOpenWeek,
  });

  final AgendaViewMode value;
  final ValueChanged<AgendaViewMode> onChanged;

  /// 周视图由原课表页承载；提供这个回调时在分段最前面增加「周」入口。
  final VoidCallback? onOpenWeek;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '日程视图',
      child: Container(
        height: 44,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColors.divider(context).withValues(alpha: 0.7),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onOpenWeek != null)
              _ModeSegment(
                key: const ValueKey('agenda-open-week'),
                label: '周',
                semanticLabel: '周课表，打开原课表页',
                selected: false,
                onTap: onOpenWeek!,
              ),
            for (final mode in AgendaViewMode.values)
              _ModeSegment(
                key: ValueKey(_modeKeyOf(mode)),
                label: mode.shortLabel,
                semanticLabel: mode.fullLabel,
                selected: value == mode,
                onTap: () => onChanged(mode),
              ),
          ],
        ),
      ),
    );
  }
}

String _modeKeyOf(AgendaViewMode mode) => switch (mode) {
  AgendaViewMode.timeline => 'agenda-mode-timeline',
  AgendaViewMode.month => 'agenda-mode-month',
  AgendaViewMode.grouped => 'agenda-mode-grouped',
};

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? AppColors.navSelected(context)
        : AppColors.textSecondary(context);
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: selected ? null : onTap,
          child: AnimatedContainer(
            duration: MotionSpec.durationOf(context, MotionSpec.state),
            curve: MotionSpec.curveOf(context, MotionSpec.decelerate),
            height: 40,
            width: 50 + (_headerTextScale(context) - 1) * 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.card(context) : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AppColors.shadow(context),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: ink,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                height: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一周 7 天日期条。分页由日程页负责，这里只画一页。
class AgendaWeekStrip extends StatelessWidget {
  const AgendaWeekStrip({
    super.key,
    required this.weekStart,
    required this.selectedDate,
    required this.today,
    required this.activeCounts,
    required this.onSelectDate,
  });

  final DateTime weekStart;
  final DateTime selectedDate;
  final DateTime today;

  /// 与周一到周日一一对应的未完成条目数；0 不画圆点。
  final List<int> activeCounts;

  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: agendaWeekStripHeight(context),
      child: Row(
        children: [
          for (var index = 0; index < 7; index++)
            Expanded(
              child: _AgendaDayCell(
                date: weekStart.add(Duration(days: index)),
                label: kAgendaWeekdayLabels[index],
                selected: AgendaEntry.isSameDay(
                  weekStart.add(Duration(days: index)),
                  selectedDate,
                ),
                isToday: AgendaEntry.isSameDay(
                  weekStart.add(Duration(days: index)),
                  today,
                ),
                activeCount: index < activeCounts.length
                    ? activeCounts[index]
                    : 0,
                onTap: () => onSelectDate(weekStart.add(Duration(days: index))),
              ),
            ),
        ],
      ),
    );
  }
}

class _AgendaDayCell extends StatelessWidget {
  const _AgendaDayCell({
    required this.date,
    required this.label,
    required this.selected,
    required this.isToday,
    required this.activeCount,
    required this.onTap,
  });

  final DateTime date;
  final String label;
  final bool selected;
  final bool isToday;
  final int activeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.navSelected(context);
    final selectedFill = AppColors.accentButtonSurface(context);
    final markerCount = activeCount.clamp(0, 3);
    final circleSize = 32 + (_headerTextScale(context) - 1) * 8;
    final dateKey =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final semantics = StringBuffer('${date.month} 月 ${date.day} 日 周$label');
    if (isToday) semantics.write('，今天');
    if (activeCount > 0) semantics.write('，$activeCount 项安排');

    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: semantics.toString(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('agenda-day-$dateKey'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.1,
                  fontWeight: selected || isToday
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: selected || isToday ? accent : secondary,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: MotionSpec.durationOf(context, MotionSpec.state),
                curve: MotionSpec.curveOf(context, MotionSpec.decelerate),
                width: circleSize,
                height: circleSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? selectedFill : Colors.transparent,
                  shape: BoxShape.circle,
                  border: isToday && !selected
                      ? Border.all(color: accent, width: 1.4)
                      : null,
                ),
                child: Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? Colors.white
                        : isToday
                        ? accent
                        : primary,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 4,
                child: markerCount == 0
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < markerCount; i++)
                            Container(
                              width: 4,
                              height: 4,
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: selected
                                    ? Colors.white.withValues(alpha: 0.92)
                                    : accent.withValues(alpha: 0.85),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 单日内容区的标题：今天优先，其次日期与星期；右侧是当天的个人安排摘要。
class AgendaDayHeading extends StatelessWidget {
  const AgendaDayHeading({
    super.key,
    required this.date,
    required this.today,
    required this.eventCount,
    required this.todoCount,
    required this.todoDoneCount,
  });

  final DateTime date;
  final DateTime today;
  final int eventCount;
  final int todoCount;
  final int todoDoneCount;

  @override
  Widget build(BuildContext context) {
    final isToday = AgendaEntry.isSameDay(date, today);
    final weekday = kAgendaWeekdayLabels[date.weekday - 1];
    final year = date.year == today.year ? '' : '${date.year} 年 ';
    final label =
        '${isToday ? '今天 · ' : ''}$year${date.month} 月 ${date.day} 日 周$weekday';
    final parts = <String>[
      if (eventCount > 0) '$eventCount 项日程',
      if (todoCount > 0) '待办 $todoDoneCount/$todoCount',
    ];
    return SizedBox(
      height: 30 + (_headerTextScale(context) - 1) * 14,
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
          if (parts.isNotEmpty) ...[
            const SizedBox(width: 8),
            Flexible(
              flex: 2,
              child: Text(
                parts.join(' · '),
                maxLines: 1,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
