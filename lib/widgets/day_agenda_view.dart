import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/course_color_shading.dart';
import '../app/motion_spec.dart';
import '../data/schedule_data.dart';
import '../models/agenda_entry.dart';
import '../models/course_block_data.dart';
import '../models/section_clock.dart';

/// 单日时间轴的纵向比例：每分钟多少逻辑像素。
///
/// 1.15 是实测值：08:00-22:00 共 840 分钟，约 966 像素，一屏能看半天多一点，
/// 与周课表一屏 13 节的密度接近。
const double kAgendaMinuteHeight = 1.15;

/// 时间轴左侧刻度栏宽度。
const double kAgendaAxisWidth = 46;

/// 最小可见块高度，避免 10 分钟的条目被压成一条线。
const double kAgendaMinBlockHeight = 24;

/// 单日视图。
///
/// 与周课表共用同一份课程数据与同一套节次时钟，差异只在横向：周课表是 7 列，
/// 这里是 1 列，因此可以按真实钟点摆放任意时刻的条目，包括课间、午休、
/// 深夜，不再受节次吸附规则限制。
class DayAgendaView extends StatefulWidget {
  const DayAgendaView({
    super.key,
    required this.date,
    required this.courses,
    required this.timedEntries,
    required this.allDayEntries,
    this.onEntryTap,
    this.onEntryToggle,
    this.onCourseTap,
    this.onEmptySlotTap,
    this.onEmptyAllDayTap,
    this.onRefresh,
    this.bottomObstruction = 0,
    this.showCompleted = false,
    this.previousNightEntries = const [],
    this.highlightEntryId,
  });

  /// 查看的日期（只取年月日）。
  final DateTime date;

  /// 当天实际要上的课（调用方已按周次与星期筛过）。
  final List<CourseBlockData> courses;

  /// 当天带时刻的日程与待办。
  final List<AgendaEntry> timedEntries;

  /// 当天不进时间轴的条目：全天日程、没有时刻的待办。
  final List<AgendaEntry> allDayEntries;

  final ValueChanged<AgendaEntry>? onEntryTap;
  final ValueChanged<AgendaEntry>? onEntryToggle;
  final ValueChanged<CourseBlockData>? onCourseTap;

  /// 点击时间轴空白处；参数是该位置对应的距零点分钟数。
  final ValueChanged<int>? onEmptySlotTap;

  /// 点击顶部固定区的空白处。
  final VoidCallback? onEmptyAllDayTap;

  final Future<void> Function()? onRefresh;

  /// 列表底部需要让出的高度（给悬浮导航条）。
  final double bottomObstruction;

  /// 需要高亮的条目 id（从通知深链进来时用），为空表示不高亮。
  final String? highlightEntryId;

  /// 是否显示已完成的待办。关闭时直接不渲染；打开时集中在顶部「已完成」区，
  /// 不参与时间轴的分列，避免占掉未完成条目的列宽。
  final bool showCompleted;

  /// 前一天跨零点、延续到当天的日程，渲染为从 00:00 开始的一段。
  final List<AgendaEntry> previousNightEntries;

  @override
  State<DayAgendaView> createState() => _DayAgendaViewState();
}

class _DayAgendaViewState extends State<DayAgendaView> {
  Timer? _ticker;
  DateTime _now = DateTime.now();
  bool _completedExpanded = false;

  bool get _isToday => AgendaEntry.isSameDay(widget.date, _now);

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant DayAgendaView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!AgendaEntry.isSameDay(oldWidget.date, widget.date)) {
      _syncTicker();
    }
  }

  /// 「现在」线只在看今天时才有意义，别的日期不起定时器。
  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (!_isToday) return;
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 已完成的待办一律从时间轴与全天行里取出，集中在顶部「已完成」区。
    bool isCompletedTodo(AgendaEntry entry) => entry.isTodo && entry.done;
    final completed = <AgendaEntry>[
      if (widget.showCompleted)
        for (final entry in [...widget.timedEntries, ...widget.allDayEntries])
          if (isCompletedTodo(entry)) entry,
    ];

    final allDay = <_AgendaBlock>[
      for (final entry in widget.allDayEntries)
        if (!isCompletedTodo(entry)) _entryBlock(entry, timed: false),
      // 网课没有钟点，放进顶部固定区，否则它在时间轴上没有位置。
      for (final course in widget.courses)
        if (!course.hasClockAnchor &&
            SectionClock.startMinuteOf(course.startSection) == null)
          _AgendaBlock(
            id: 'course-${course.title}-${course.startSection}',
            title: course.title,
            subtitle: course.location,
            course: course,
          ),
    ];
    final timed = <_AgendaBlock>[
      for (final entry in widget.timedEntries)
        if (!isCompletedTodo(entry)) _entryBlock(entry, timed: true),
      for (final entry in widget.previousNightEntries)
        _AgendaBlock(
          id: 'carry-${entry.id}',
          title: entry.title,
          subtitle: entry.location.isNotEmpty ? entry.location : entry.note,
          startMinute: 0,
          endMinute: entry.nextDayEndMinute ?? 0,
          entry: entry,
          carriesFromPreviousDay: true,
        ),
      for (final course in widget.courses) ?_courseBlock(course),
    ];

    final range = _axisRange(timed);
    final minuteHeight = kAgendaMinuteHeight;
    final totalHeight = (range.end - range.start) * minuteHeight;

    Widget body = SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: EdgeInsets.only(
        bottom: widget.bottomObstruction > 0 ? widget.bottomObstruction : 24,
      ),
      child: SizedBox(
        height: totalHeight,
        child: Stack(
          children: [
            _HourGrid(
              startMinute: range.start,
              endMinute: range.end,
              minuteHeight: minuteHeight,
            ),
            if (_isToday) _buildNowLine(range.start, minuteHeight),
            Positioned.fill(
              left: kAgendaAxisWidth,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) {
                  final handler = widget.onEmptySlotTap;
                  if (handler == null) return;
                  final minute =
                      range.start +
                      (details.localPosition.dy / minuteHeight).round();
                  handler(_snapMinute(minute));
                },
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final laid = _layoutColumns([
                      for (final block in timed)
                        _TimedRange(
                          block: block,
                          start: _startOf(block),
                          end: _endOf(block),
                        ),
                    ]);
                    final available = constraints.maxWidth;
                    const gap = 4.0;
                    return Stack(
                      children: [
                        for (final item in laid)
                          Positioned(
                            top:
                                (_startOf(item.block) - range.start) *
                                    minuteHeight +
                                1,
                            height:
                                ((_endOf(item.block) - _startOf(item.block)) *
                                            minuteHeight -
                                        2)
                                    .clamp(
                                      kAgendaMinBlockHeight,
                                      double.infinity,
                                    ),
                            left:
                                (available - gap * (item.columns - 1)) /
                                item.columns *
                                item.column,
                            width:
                                (available - gap * (item.columns - 1)) /
                                item.columns,
                            child: _withHighlight(
                              item.block,
                              _buildBlock(item.block),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.onRefresh != null) {
      body = RefreshIndicator(
        onRefresh: widget.onRefresh!,
        color: AppColors.accentDeep(context),
        child: body,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildAllDayStrip(allDay, completed),
        Expanded(child: body),
      ],
    );
  }

  /// 顶部固定区：全天日程、没有时刻的待办、网课，以及已完成待办的折叠行。
  ///
  /// 没有内容时保留一条 32 像素的「全天」窄条，作为「添加全天日程」的常驻
  /// 入口。以前整块隐藏，用户想加全天条目时在时间轴上找不到落点。
  Widget _buildAllDayStrip(
    List<_AgendaBlock> items,
    List<AgendaEntry> completed,
  ) {
    if (items.isEmpty && completed.isEmpty) {
      final onAdd = widget.onEmptyAllDayTap;
      if (onAdd == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onAdd,
            child: SizedBox(
              height: 32,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Text(
                      '全天',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.add_rounded,
                      size: 15,
                      color: AppColors.accentDeep(context),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '添加',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accentDeep(context),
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
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 0, 0, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 168),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final block in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: _buildAllDayRow(block),
                ),
              if (completed.isNotEmpty) _buildCompletedSection(completed),
              if (widget.onEmptyAllDayTap != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.onEmptyAllDayTap,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accentDeep(context),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('添加'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAllDayRow(_AgendaBlock block) {
    final entry = block.entry;
    final isTodo = entry?.isTodo ?? false;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: entry == null
          ? (block.course == null
                ? null
                : () => widget.onCourseTap?.call(block.course!))
          : () => widget.onEntryTap?.call(entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            if (isTodo)
              _TodoCheck(entry: entry, onTap: widget.onEntryToggle)
            else
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: block.swatch(context),
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                block.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: entry != null && entry.done
                      ? AppColors.textSecondary(context)
                      : AppColors.textPrimary(context),
                  decoration: entry != null && entry.done
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              block.tag,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 已完成待办的折叠行。默认收起，只显示条数，点开才能取消勾选。
  Widget _buildCompletedSection(List<AgendaEntry> completed) {
    final accent = AppColors.accentDeep(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _completedExpanded = !_completedExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              children: [
                Icon(
                  _completedExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 16,
                  color: AppColors.textSecondary(context),
                ),
                const SizedBox(width: 6),
                Text(
                  '已完成 ${completed.length} 项',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_completedExpanded)
          for (final entry in completed)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => widget.onEntryTap?.call(entry),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onEntryToggle?.call(entry),
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 17,
                        color: accent.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary(context),
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      entry.timeLabel,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  /// 时间轴上的块。已完成的待办不会进到这里：`build` 已把它们抽到顶部折叠行，
  /// 所以这里不需要处理完成态的不透明度与删除线。
  /// 从通知深链进来时，给目标块加一圈描边，几秒后自动消失。
  Widget _withHighlight(_AgendaBlock block, Widget child) {
    final target = widget.highlightEntryId;
    if (target == null || block.entry?.id != target) return child;
    return Container(
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.accentDeep(context),
          width: 2,
        ),
      ),
      child: child,
    );
  }

  Widget _buildBlock(_AgendaBlock block) {
    final entry = block.entry;
    final isTodo = entry?.isTodo ?? false;
    final surface = block.surface(context);
    final ink = block.ink(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: entry == null
            ? (block.course == null
                  ? null
                  : () => widget.onCourseTap?.call(block.course!))
            : () => widget.onEntryTap?.call(entry),
        child: Container(
          // 日程与课程是「占住一段时间」，用填色块加左侧色条；
          // 待办是「要干的一件事」，用描边卡片，靠左边的勾选圈识别。
          // 两者同屏时形状不同，扫一眼就能分开，不依赖读文字。
          decoration: BoxDecoration(
            color: isTodo ? AppColors.card(context) : surface,
            borderRadius: BorderRadius.circular(12),
            border: isTodo
                ? Border.all(
                    color: AppColors.accentDeep(
                      context,
                    ).withValues(alpha: 0.42),
                    width: 1,
                  )
                : Border(
                    left: BorderSide(color: block.swatch(context), width: 3),
                  ),
          ),
          padding: const EdgeInsets.fromLTRB(8, 5, 6, 4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final height = constraints.maxHeight;
              final showMeta = height >= 52;
              final showTime = height >= 30;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showTime)
                    Text(
                      block.timeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: ink.withValues(alpha: 0.72),
                      ),
                    ),
                  if (showTime) const SizedBox(height: 1),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isTodo) ...[
                        _TodoCheck(entry: entry, onTap: widget.onEntryToggle),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          block.title,
                          maxLines: showMeta ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.22,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (showMeta && block.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      block.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        color: ink.withValues(alpha: 0.74),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildNowLine(int axisStart, double minuteHeight) {
    final minute = _now.hour * 60 + _now.minute;
    if (minute < axisStart) return const SizedBox.shrink();
    return Positioned(
      top: (minute - axisStart) * minuteHeight,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Row(
          children: [
            SizedBox(
              width: kAgendaAxisWidth - 4,
              child: Text(
                '${_now.hour.toString().padLeft(2, '0')}:'
                '${_now.minute.toString().padLeft(2, '0')}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentDeep(context),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 1.4,
                color: AppColors.accentDeep(context).withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  _AgendaBlock? _courseBlock(CourseBlockData course) {
    final span = _courseSpan(course);
    if (span == null) return null;
    return _AgendaBlock(
      id: 'course-${course.title}-${course.startSection}-${course.dayIndex}',
      title: course.title,
      subtitle: course.location,
      startMinute: span.start,
      endMinute: span.end,
      course: course,
    );
  }

  _AgendaBlock _entryBlock(AgendaEntry entry, {required bool timed}) {
    return _AgendaBlock(
      id: entry.id,
      title: entry.title,
      subtitle: entry.location.isNotEmpty ? entry.location : entry.note,
      startMinute: timed ? entry.startMinute : null,
      endMinute: timed ? entry.effectiveEndMinute : null,
      entry: entry,
    );
  }

  /// 课程的钟点区间。网课返回 null（它进顶部固定区）。
  ({int start, int end})? _courseSpan(CourseBlockData course) {
    if (course.hasClockAnchor) {
      return (start: course.clockStartMinute!, end: course.clockEndMinute!);
    }
    final start = SectionClock.startMinuteOf(course.startSection);
    if (start == null) return null;
    final lastIndex = (course.startSection + course.sectionCount - 1).clamp(
      0,
      scheduleEndTimes.length - 1,
    );
    final end = SectionClock.endMinuteOf(lastIndex) ?? (start + 45);
    return (start: start, end: end > start ? end : start + 45);
  }

  int _startOf(_AgendaBlock block) => block.startMinute ?? 0;

  int _endOf(_AgendaBlock block) {
    final start = _startOf(block);
    // 跨零点条目在当天只画到 24:00，次日部分由次日视图的另一段承担。
    final end = math.min(block.endMinute ?? start + 30, 24 * 60);
    return end > start ? end : start + 30;
  }

  /// 时间轴范围：基准 08:00-22:00，被内容撑开时向外取整到小时。
  ({int start, int end}) _axisRange(List<_AgendaBlock> blocks) {
    var start = 8 * 60;
    var end = 22 * 60;
    for (final block in blocks) {
      final blockStart = _startOf(block);
      final blockEnd = _endOf(block);
      if (blockStart < start) start = blockStart;
      if (blockEnd > end) end = blockEnd;
    }
    start = (start ~/ 60) * 60;
    end = ((end + 59) ~/ 60) * 60;
    return (start: start.clamp(0, 24 * 60), end: end.clamp(0, 24 * 60));
  }

  static int _snapMinute(int minute) {
    final snapped = (minute / 5).round() * 5;
    return snapped.clamp(0, 24 * 60 - 5);
  }
}

/// 时间轴上的一块（课程 / 日程 / 待办）。
class _AgendaBlock {
  const _AgendaBlock({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.startMinute,
    this.endMinute,
    this.entry,
    this.course,
    this.carriesFromPreviousDay = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final int? startMinute;
  final int? endMinute;
  final AgendaEntry? entry;
  final CourseBlockData? course;

  /// 这一段是前一天跨零点条目的次日部分。
  final bool carriesFromPreviousDay;

  bool get isCourse => course != null;

  String get timeLabel {
    final entry = this.entry;
    // 次日切片不直接复用 entry.timeLabel：那条会输出「22:30-次日 01:00」，
    // 而在次日视图里看到这一块时，用户需要知道它是「00:00-01:00，接昨天」。
    // 两处文案不同是刻意的，不是遗漏。
    if (carriesFromPreviousDay && entry != null) {
      final startMinute = entry.startMinute;
      final from = startMinute == null
          ? ''
          : '（接昨日 ${AgendaEntry.formatMinute(startMinute)}）';
      final end = endMinute ?? 0;
      return '00:00-${AgendaEntry.formatMinute(end)}$from';
    }
    if (entry != null) return entry.timeLabel;
    final start = startMinute;
    final end = endMinute;
    if (start == null) return '网课';
    if (end == null) return AgendaEntry.formatMinute(start);
    return '${AgendaEntry.formatMinute(start)}-'
        '${AgendaEntry.formatMinute(end)}';
  }

  /// 固定区右侧的小标签。
  String get tag {
    if (isCourse) return '网课';
    final entry = this.entry;
    if (entry == null) return '';
    return entry.timeLabel;
  }

  /// 卡片左色条的颜色来源：课程用课程色，日程用主题色，待办用次要文字色。
  Color swatch(BuildContext context) {
    final course = this.course;
    if (course != null) {
      return AppColors.courseCardColor(
        context,
        course.color,
        colorSet: AppScope.of(context).settings.activeCourseColorSet,
      );
    }
    final entry = this.entry;
    if (entry != null && entry.isTodo) {
      return AppColors.accentDeep(context);
    }
    return AppColors.accentDeep(context);
  }

  /// 卡片底色。
  Color surface(BuildContext context) {
    final course = this.course;
    if (course != null) {
      return AppColors.courseCardColor(
        context,
        course.color,
        colorSet: AppScope.of(context).settings.activeCourseColorSet,
      );
    }
    // 日程与待办统一走「次要淡底」，与课程卡明显区分，又不引入新色板。
    return AppColors.accentTint(context);
  }

  Color ink(BuildContext context) {
    final course = this.course;
    if (course != null) {
      return onDarkCourseSurface(surface(context));
    }
    return AppColors.textPrimary(context);
  }
}

class _TimedRange {
  const _TimedRange({
    required this.block,
    required this.start,
    required this.end,
  });

  final _AgendaBlock block;
  final int start;
  final int end;
}

class _LaidOutBlock {
  const _LaidOutBlock({
    required this.block,
    required this.column,
    required this.columns,
  });

  final _AgendaBlock block;
  final int column;
  final int columns;
}

/// 重叠分列：同一重叠组内按贪心分配列号，组内统一列数。
///
/// 与周课表的 `overlapLayers` 同一个目标（互不遮挡），但这里是单列时间轴，
/// 只需要横向切分，逻辑可以独立成立，不必复用那边的错位规则。
List<_LaidOutBlock> _layoutColumns(List<_TimedRange> ranges) {
  final sorted = [...ranges]
    ..sort((left, right) {
      final byStart = left.start.compareTo(right.start);
      return byStart != 0 ? byStart : left.end.compareTo(right.end);
    });
  final result = <_LaidOutBlock>[];
  var group = <_TimedRange>[];
  var groupEnd = -1;

  void flush() {
    if (group.isEmpty) return;
    final columnEnds = <int>[];
    final assignment = <_TimedRange, int>{};
    for (final item in group) {
      var placed = false;
      for (var index = 0; index < columnEnds.length; index++) {
        if (columnEnds[index] <= item.start) {
          columnEnds[index] = item.end;
          assignment[item] = index;
          placed = true;
          break;
        }
      }
      if (!placed) {
        columnEnds.add(item.end);
        assignment[item] = columnEnds.length - 1;
      }
    }
    final columns = columnEnds.length;
    for (final item in group) {
      result.add(
        _LaidOutBlock(
          block: item.block,
          column: assignment[item] ?? 0,
          columns: columns,
        ),
      );
    }
    group = <_TimedRange>[];
    groupEnd = -1;
  }

  for (final item in sorted) {
    if (group.isNotEmpty && item.start >= groupEnd) flush();
    group.add(item);
    if (item.end > groupEnd) groupEnd = item.end;
  }
  flush();
  return result;
}

/// 小时刻度与横线。
class _HourGrid extends StatelessWidget {
  const _HourGrid({
    required this.startMinute,
    required this.endMinute,
    required this.minuteHeight,
  });

  final int startMinute;
  final int endMinute;
  final double minuteHeight;

  @override
  Widget build(BuildContext context) {
    final lineColor = AppColors.divider(context).withValues(alpha: 0.7);
    final labelColor = AppColors.textSecondary(context);
    final items = <Widget>[];
    for (var minute = startMinute; minute <= endMinute; minute += 60) {
      final top = (minute - startMinute) * minuteHeight;
      items.add(
        Positioned(
          top: top,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: kAgendaAxisWidth - 8,
                  child: Text(
                    AgendaEntry.formatMinute(minute),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1,
                      color: labelColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Container(height: 1, color: lineColor)),
              ],
            ),
          ),
        ),
      );
    }
    return Stack(children: items);
  }
}

/// 待办的勾选圈。
class _TodoCheck extends StatelessWidget {
  const _TodoCheck({required this.entry, required this.onTap});

  final AgendaEntry? entry;
  final ValueChanged<AgendaEntry>? onTap;

  @override
  Widget build(BuildContext context) {
    final value = entry;
    final done = value?.done ?? false;
    final accent = AppColors.accentDeep(context);
    return GestureDetector(
      // 稳定 key：勾选圈没有文字，界面测试只能靠它定位。
      key: ValueKey('agenda-todo-check-${value?.id ?? ''}'),
      behavior: HitTestBehavior.opaque,
      onTap: value == null || onTap == null ? null : () => onTap!(value),
      child: AnimatedContainer(
        duration: MotionSpec.durationOf(context, MotionSpec.micro),
        width: 18,
        height: 18,
        margin: const EdgeInsets.only(top: 1),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: done ? accent : accent.withValues(alpha: 0.5),
            width: 1.6,
          ),
          color: done ? accent : Colors.transparent,
        ),
        child: done
            ? const Icon(Icons.check_rounded, size: 12, color: Colors.white)
            : null,
      ),
    );
  }
}
