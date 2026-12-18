import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/course_color_shading.dart';
import '../app/motion_spec.dart';
import '../models/agenda_day_data.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_schedule_link.dart';
import '../models/agenda_view_mode.dart';
import '../models/course_block_data.dart';
import '../models/section_clock.dart';

/// 月视图：上方是可横向翻月的月历网格，下方固定展示选中日的清单。
///
/// 网格里的色条只负责「一眼看出哪天忙」，不承担精确点按；点任意日期格
/// 选中当天，再在下方清单里打开条目或勾选待办，保证小屏上的可点区域。
/// 密度只改变单元格高度和色条数量，不会隐藏选中日清单。
class AgendaMonthView extends StatefulWidget {
  const AgendaMonthView({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.density,
    required this.loader,
    required this.showCompleted,
    required this.onSelectDate,
    required this.onOpenDayView,
    this.onEntryTap,
    this.onEntryToggle,
    this.onCourseTap,
  });

  final DateTime selectedDate;
  final DateTime today;
  final AgendaCalendarDensity density;
  final AgendaDayLoader loader;
  final bool showCompleted;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onOpenDayView;
  final ValueChanged<AgendaEntry>? onEntryTap;
  final ValueChanged<AgendaEntry>? onEntryToggle;
  final ValueChanged<CourseBlockData>? onCourseTap;

  @override
  State<AgendaMonthView> createState() => _AgendaMonthViewState();
}

class _AgendaMonthViewState extends State<AgendaMonthView> {
  static const int _homePage = 10000;

  late final PageController _controller;
  late final int _anchorMonth;
  int _visiblePage = _homePage;
  bool _syncScheduled = false;

  @override
  void initState() {
    super.initState();
    _anchorMonth = widget.selectedDate.year * 12 + widget.selectedDate.month;
    _controller = PageController(initialPage: _homePage);
  }

  @override
  void didUpdateWidget(covariant AgendaMonthView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedDate.year != widget.selectedDate.year ||
        oldWidget.selectedDate.month != widget.selectedDate.month) {
      final target = _pageForMonth(widget.selectedDate);
      if (target != _visiblePage) {
        _visiblePage = target;
        _scheduleControllerSync();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int _monthIndex(DateTime date) => date.year * 12 + date.month;

  int _pageForMonth(DateTime date) =>
      _homePage + _monthIndex(date) - _anchorMonth;

  DateTime _monthOfPage(int page) {
    final index = _anchorMonth + page - _homePage;
    final year = (index - 1) ~/ 12;
    final month = (index - 1) % 12 + 1;
    return DateTime(year, month, 1);
  }

  void _scheduleControllerSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted || !_controller.hasClients) return;
      final target = _pageForMonth(widget.selectedDate);
      final current = _controller.page?.round();
      if (current == target) return;
      if (!MotionSpec.reduced(context) &&
          current != null &&
          (target - current).abs() <= 1) {
        unawaited(
          _controller.animateToPage(
            target,
            duration: MotionSpec.state,
            curve: MotionSpec.decelerate,
          ),
        );
      } else {
        _controller.jumpToPage(target);
      }
    });
  }

  void _onPageChanged(int page) {
    if (_visiblePage != page) setState(() => _visiblePage = page);
    // 程序化翻月（点日期、切今天、月份导航）已经更新过选中日，不再二次推算。
    if (_pageForMonth(widget.selectedDate) == page) return;
    final month = _monthOfPage(page);
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    widget.onSelectDate(
      DateTime(
        month.year,
        month.month,
        math.min(widget.selectedDate.day, lastDay),
      ),
    );
  }

  static double _gridScale(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(11) / 11).clamp(1.0, 1.35);

  double _rowHeight(BuildContext context) =>
      (widget.density == AgendaCalendarDensity.compact ? 62.0 : 78.0) *
      _gridScale(context);

  static int _weeksForMonth(DateTime month) {
    final first = DateTime(month.year, month.month, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final leading = first.weekday - 1;
    return (leading + days + 6) ~/ 7;
  }

  @override
  Widget build(BuildContext context) {
    final scale = _gridScale(context);
    final visibleMonth = _monthOfPage(_visiblePage);
    final weekRows = _weeksForMonth(visibleMonth);
    final gridHeight = 28 + _rowHeight(context) * weekRows;
    final data = widget.loader(widget.selectedDate);
    final rows = _dayRows(data, widget.showCompleted);

    return CustomScrollView(
      key: const ValueKey('agenda-month-scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: Material(
                color: AppColors.card(context),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: AppColors.divider(context).withValues(alpha: 0.65),
                    width: 0.8,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: SizedBox(
                  height: gridHeight,
                  child: PageView.builder(
                    key: const ValueKey('agenda-month-pager'),
                    controller: _controller,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (context, page) {
                      final month = _monthOfPage(page);
                      return _MonthGridPage(
                        key: ValueKey(
                          'agenda-month-page-${month.year}-${month.month}',
                        ),
                        monthStart: month,
                        selectedDate: widget.selectedDate,
                        today: widget.today,
                        density: widget.density,
                        rowHeight: _rowHeight(context),
                        weekRows: weekRows,
                        loader: widget.loader,
                        showCompleted: widget.showCompleted,
                        onSelectDate: widget.onSelectDate,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: _buildSelectedDayHeader(context, data, rows)),
        if (rows.isEmpty)
          SliverToBoxAdapter(child: _buildEmptyDayHint(context))
        else
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: _MonthDayList(
                rows: rows,
                onEntryTap: widget.onEntryTap,
                onEntryToggle: widget.onEntryToggle,
                onCourseTap: widget.onCourseTap,
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 96)),
      ],
    );
  }

  Widget _buildSelectedDayHeader(
    BuildContext context,
    AgendaDayData data,
    List<_MonthRow> rows,
  ) {
    final date = widget.selectedDate;
    final isToday = AgendaEntry.isSameDay(date, widget.today);
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final year = date.year == widget.today.year ? '' : '${date.year} 年 ';
    final label =
        '${isToday ? '今天 · ' : ''}$year${date.month} 月 ${date.day} 日 '
        '周${weekdays[date.weekday - 1]}';
    final eventCount = [
      ...data.timedEntries,
      ...data.allDayEntries,
    ].where((entry) => entry.isEvent).length;
    final todoEntries = [
      for (final entry in [...data.timedEntries, ...data.allDayEntries])
        if (entry.isTodo) entry,
    ];
    final todoCount = todoEntries.length;
    final todoDoneCount = todoEntries.where((entry) => entry.done).length;
    final meta = [
      if (eventCount > 0) '$eventCount 项日程',
      if (todoCount > 0) '待办 $todoDoneCount/$todoCount',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 10, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            key: const ValueKey('agenda-month-open-day'),
            onPressed: widget.onOpenDayView,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.navSelected(context),
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.view_agenda_outlined, size: 17),
            label: const Text('时间轴', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyDayHint(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Icon(
              Icons.event_available_rounded,
              size: 22,
              color: AppColors.navSelected(context),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '这一天没有安排。可以在上方切换日期，或打开时间轴新建一条。',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthGridPage extends StatelessWidget {
  const _MonthGridPage({
    super.key,
    required this.monthStart,
    required this.selectedDate,
    required this.today,
    required this.density,
    required this.rowHeight,
    required this.weekRows,
    required this.loader,
    required this.showCompleted,
    required this.onSelectDate,
  });

  final DateTime monthStart;
  final DateTime selectedDate;
  final DateTime today;
  final AgendaCalendarDensity density;
  final double rowHeight;
  final int weekRows;
  final AgendaDayLoader loader;
  final bool showCompleted;
  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final gridStart = monthStart.subtract(
      Duration(days: monthStart.weekday - 1),
    );
    final selectedVisibleCount = density == AgendaCalendarDensity.compact
        ? 1
        : 2;
    return Column(
      children: [
        SizedBox(
          height: 28,
          child: Row(
            children: [
              for (final label in const ['一', '二', '三', '四', '五', '六', '日'])
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: weekRows * 7,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: rowHeight,
            ),
            itemBuilder: (context, index) {
              final date = gridStart.add(Duration(days: index));
              final data = loader(date);
              final items = _monthItems(data, showCompleted);
              return _MonthDayCell(
                date: date,
                items: items,
                inMonth:
                    date.year == monthStart.year &&
                    date.month == monthStart.month,
                selected: AgendaEntry.isSameDay(date, selectedDate),
                today: AgendaEntry.isSameDay(date, today),
                visibleCount: selectedVisibleCount,
                onTap: () => onSelectDate(date),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MonthDayCell extends StatelessWidget {
  const _MonthDayCell({
    required this.date,
    required this.items,
    required this.inMonth,
    required this.selected,
    required this.today,
    required this.visibleCount,
    required this.onTap,
  });

  final DateTime date;
  final List<_MonthItem> items;
  final bool inMonth;
  final bool selected;
  final bool today;
  final int visibleCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.navSelected(context);
    final fill = AppColors.accentButtonSurface(context);
    final dateKey = AgendaEntry.formatDateKey(date);
    final visible = items.take(visibleCount).toList();
    final remaining = items.length - visible.length;
    final weekday = const ['一', '二', '三', '四', '五', '六', '日'][date.weekday - 1];
    final semantics = StringBuffer(
      '${date.month} 月 ${date.day} 日 周$weekday'
      '${today ? '，今天' : ''}'
      '${items.isEmpty ? '，无安排' : '，${items.length} 项安排'}',
    );
    return Padding(
      padding: const EdgeInsets.all(1.5),
      child: Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: semantics.toString(),
        child: Material(
          color: selected ? AppColors.accentTint(context) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey('agenda-month-day-$dateKey'),
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 23,
                      height: 23,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? fill : Colors.transparent,
                        shape: BoxShape.circle,
                        border: today && !selected
                            ? Border.all(color: accent, width: 1.2)
                            : null,
                      ),
                      child: Text(
                        '${date.day}',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? Colors.white
                              : today
                              ? accent
                              : inMonth
                              ? primary
                              : secondary.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  for (final item in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: _MonthMiniItem(item: item),
                    ),
                  if (remaining > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 2, top: 0),
                      child: Text(
                        '+$remaining',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 9,
                          height: 1.1,
                          fontWeight: FontWeight.w600,
                          color: secondary,
                        ),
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

class _MonthMiniItem extends StatelessWidget {
  const _MonthMiniItem({required this.item});

  final _MonthItem item;

  @override
  Widget build(BuildContext context) {
    final course = item.course;
    final done = item.done;
    final background = course != null
        ? AppColors.courseCardColor(
            context,
            course.color,
            colorSet: AppScope.of(context).settings.activeCourseColorSet,
          )
        : item.isTodo
        ? AppColors.cardSoft(context)
        : AppColors.accentTint(context);
    final ink = course != null
        ? onDarkCourseSurface(background)
        : done
        ? AppColors.textSecondary(context)
        : AppColors.textPrimary(context);
    return Container(
      height: 14,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          if (item.isTodo) ...[
            Icon(
              item.done
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 9,
              color: ink,
            ),
            const SizedBox(width: 2),
          ],
          Expanded(
            child: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9,
                height: 1.05,
                fontWeight: FontWeight.w600,
                decoration: done ? TextDecoration.lineThrough : null,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthDayList extends StatelessWidget {
  const _MonthDayList({
    required this.rows,
    required this.onEntryTap,
    required this.onEntryToggle,
    required this.onCourseTap,
  });

  final List<_MonthRow> rows;
  final ValueChanged<AgendaEntry>? onEntryTap;
  final ValueChanged<AgendaEntry>? onEntryToggle;
  final ValueChanged<CourseBlockData>? onCourseTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: AppColors.divider(context).withValues(alpha: 0.65),
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0)
              Divider(
                height: 0.8,
                thickness: 0.8,
                indent: 56,
                color: AppColors.divider(context).withValues(alpha: 0.6),
              ),
            _MonthAgendaRow(
              row: rows[index],
              onTap: () {
                final entry = rows[index].entry;
                if (entry != null) {
                  onEntryTap?.call(entry);
                } else if (rows[index].course != null) {
                  onCourseTap?.call(rows[index].course!);
                }
              },
              onToggle: rows[index].entry?.isTodo == true
                  ? () => onEntryToggle?.call(rows[index].entry!)
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthAgendaRow extends StatelessWidget {
  const _MonthAgendaRow({
    required this.row,
    required this.onTap,
    this.onToggle,
  });

  final _MonthRow row;
  final VoidCallback onTap;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final entry = row.entry;
    final course = row.course;
    final done = entry?.isTodo == true && entry!.done;
    final accent = AppColors.navSelected(context);
    final secondary = AppColors.textSecondary(context);
    final primary = AppColors.textPrimary(context);
    final swatch = course != null
        ? AppColors.courseCardColor(
            context,
            course.color,
            colorSet: AppScope.of(context).settings.activeCourseColorSet,
          )
        : accent;
    final subtitle = <String>[
      if (row.isCarry) '接昨日' else row.timeLabel,
      if ((entry?.location ?? course?.location ?? '').trim().isNotEmpty)
        (entry?.location ?? course!.location).trim(),
      if (entry != null && entry.courseTitle.isNotEmpty)
        '课程 · ${entry.courseTitle}',
      if (course != null && course.teacher.isNotEmpty) course.teacher,
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
          child: Row(
            children: [
              if (entry?.isTodo == true)
                SizedBox(
                  width: 40,
                  height: 44,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggle,
                    child: Center(
                      child: Icon(
                        done
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 20,
                        color: done ? accent.withValues(alpha: 0.55) : accent,
                      ),
                    ),
                  ),
                )
              else
                SizedBox(
                  width: 40,
                  height: 44,
                  child: Center(
                    child: Container(
                      width: 3.5,
                      height: 28,
                      decoration: BoxDecoration(
                        color: swatch,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: done ? secondary : primary,
                        decoration: done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: secondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, size: 18, color: secondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthItem {
  const _MonthItem({
    required this.title,
    required this.sortMinute,
    this.entry,
    this.course,
    this.isTodo = false,
    this.done = false,
  });

  final String title;
  final int sortMinute;
  final AgendaEntry? entry;
  final CourseBlockData? course;
  final bool isTodo;
  final bool done;
}

List<_MonthItem> _monthItems(AgendaDayData data, bool showCompleted) {
  final items = <_MonthItem>[];
  for (final entry in [...data.allDayEntries, ...data.timedEntries]) {
    if (entry.isTodo && entry.done && !showCompleted) continue;
    items.add(
      _MonthItem(
        title: entry.title,
        sortMinute: entry.isTimed ? (entry.startMinute ?? 0) : -1,
        entry: entry,
        isTodo: entry.isTodo,
        done: entry.isTodo && entry.done,
      ),
    );
  }
  for (final course in data.courses) {
    final start = course.hasClockAnchor
        ? course.clockStartMinute
        : SectionClock.startMinuteOf(course.startSection);
    items.add(
      _MonthItem(title: course.title, sortMinute: start ?? -1, course: course),
    );
  }
  items.sort((left, right) {
    final byTime = left.sortMinute.compareTo(right.sortMinute);
    return byTime != 0 ? byTime : left.title.compareTo(right.title);
  });
  return items;
}

class _MonthRow {
  const _MonthRow({
    required this.title,
    required this.timeLabel,
    required this.sortMinute,
    this.entry,
    this.course,
    this.isCarry = false,
  });

  final String title;
  final String timeLabel;
  final int sortMinute;
  final AgendaEntry? entry;
  final CourseBlockData? course;
  final bool isCarry;
}

List<_MonthRow> _dayRows(AgendaDayData data, bool showCompleted) {
  final rows = <_MonthRow>[];
  for (final entry in data.allDayEntries) {
    if (entry.isTodo && entry.done && !showCompleted) continue;
    rows.add(
      _MonthRow(
        title: entry.title,
        timeLabel: entry.timeLabel,
        sortMinute: -1,
        entry: entry,
      ),
    );
  }
  for (final entry in data.timedEntries) {
    if (entry.isTodo && entry.done && !showCompleted) continue;
    rows.add(
      _MonthRow(
        title: entry.title,
        timeLabel: entry.timeLabel,
        sortMinute: entry.startMinute ?? 0,
        entry: entry,
      ),
    );
  }
  for (final entry in data.previousNightEntries) {
    rows.add(
      _MonthRow(
        title: entry.title,
        timeLabel:
            '00:00-${AgendaEntry.formatMinute(entry.nextDayEndMinute ?? 0)}',
        sortMinute: 0,
        entry: entry,
        isCarry: true,
      ),
    );
  }
  for (final course in data.courses) {
    final start = course.hasClockAnchor
        ? course.clockStartMinute
        : SectionClock.startMinuteOf(course.startSection);
    rows.add(
      _MonthRow(
        title: course.title,
        timeLabel: agendaCourseTimeText(course),
        sortMinute: start ?? -1,
        course: course,
      ),
    );
  }
  rows.sort((left, right) {
    final byTime = left.sortMinute.compareTo(right.sortMinute);
    return byTime != 0 ? byTime : left.title.compareTo(right.title);
  });
  return rows;
}
