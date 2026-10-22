import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../models/day_schedule_plan.dart';

class DayScheduleView extends StatefulWidget {
  const DayScheduleView({
    super.key,
    required this.courses,
    required this.date,
    required this.dayIndex,
    required this.currentWeek,
    required this.onRefresh,
    this.onCourseTap,
    this.nowProvider,
  });

  final List<CourseBlockData> courses;
  final DateTime? date;
  final int dayIndex;
  final int currentWeek;
  final Future<void> Function() onRefresh;
  final ValueChanged<CourseBlockData>? onCourseTap;
  final DateTime Function()? nowProvider;

  @override
  State<DayScheduleView> createState() => _DayScheduleViewState();
}

class _DayScheduleViewState extends State<DayScheduleView> {
  late DateTime _now = (widget.nowProvider ?? DateTime.now)();
  Timer? _ticker;
  final Map<String, Set<String>> _dismissedByDate = {};

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() => _now = (widget.nowProvider ?? DateTime.now)());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _dateKey {
    final date = widget.date;
    if (date == null) {
      return '${widget.currentWeek}|${widget.dayIndex}';
    }
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  Set<String> get _dismissedPeriodKeys =>
      _dismissedByDate[_dateKey] ?? const {};

  bool get _isLiveDay {
    final date = widget.date;
    if (date == null) return false;
    return date.year == _now.year &&
        date.month == _now.month &&
        date.day == _now.day;
  }

  void _dismissReminder(DayScheduleSlot slot) {
    setState(() {
      _dismissedByDate
          .putIfAbsent(_dateKey, () => <String>{})
          .add(slot.periodKey);
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('已关闭本节提醒'),
          duration: const Duration(seconds: 3),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _dismissedByDate[_dateKey]?.remove(slot.periodKey);
              });
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final plan = const DaySchedulePlanner().build(
      courses: widget.courses,
      now: _now,
      liveStatus: _isLiveDay,
      dismissedPeriodKeys: _dismissedPeriodKeys,
    );
    final children = <Widget>[
      if (plan.reminder != null)
        _ReminderCard(
          reminder: plan.reminder!,
          next: plan.next,
          overlappingCount: plan.overlappingReminderSlots.length,
          note: plan.reminder!.slot.course.noteForWeek(widget.currentWeek),
          onDismiss: () => _dismissReminder(plan.reminder!.slot),
        )
      else if (_isLiveDay && plan.next != null)
        _NextArrangementHint(
          slot: plan.next!,
          minutesUntil: plan.minutesUntilNext!,
        ),
      if (plan.reminder != null || (_isLiveDay && plan.next != null))
        const SizedBox(height: 14),
      _DayHeading(
        date: widget.date,
        dayIndex: widget.dayIndex,
        currentWeek: widget.currentWeek,
        itemCount: plan.slots.length,
        isToday: _isLiveDay,
      ),
      const SizedBox(height: 12),
    ];

    if (plan.slots.isEmpty) {
      children.add(const _EmptyDay());
    } else {
      int? previousEndMinute;
      for (final slot in plan.slots) {
        if (slot.hasFixedTime) {
          final start = slot.startMinute!;
          final gap = previousEndMinute == null ? 0 : start - previousEndMinute;
          if (gap > 15) {
            children.add(
              _FreeGap(
                minutes: gap,
                isLunchBreak:
                    previousEndMinute! <= 12 * 60 + 15 && start >= 14 * 60,
              ),
            );
          }
          final end = slot.endMinute!;
          if (previousEndMinute == null || end > previousEndMinute) {
            previousEndMinute = end;
          }
        }
        children.add(
          _DayScheduleCard(
            slot: slot,
            currentWeek: widget.currentWeek,
            onTap: widget.onCourseTap == null
                ? null
                : () => widget.onCourseTap!(slot.course),
          ),
        );
      }
    }

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: children,
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.reminder,
    required this.next,
    required this.overlappingCount,
    required this.note,
    required this.onDismiss,
  });

  final DayScheduleReminder reminder;
  final DayScheduleSlot? next;
  final int overlappingCount;
  final String note;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final slot = reminder.slot;
    final accent = _accentFor(context, slot);
    final containerColor = Color.alphaBlend(
      accent.withValues(alpha: AppColors.isDark(context) ? 0.24 : 0.12),
      scheme.surfaceContainerHigh,
    );

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: containerColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: accent.withValues(alpha: 0.34)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _noticeTitle(slot.kind, reminder.notice),
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (_sourceLabel(slot.kind).isNotEmpty)
                        _SourceBadge(slot: slot),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onDismiss,
                  tooltip: '关闭本节提醒',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          slot.course.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 20,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${_countdownLead(slot.kind, reminder.notice)} '
                        '${_formatMinutes(reminder.minutesRemaining)}',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: accent,
                          fontSize: 13,
                          height: 1.35,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  if (overlappingCount > 1) ...[
                    const SizedBox(height: 4),
                    Text(
                      '同时段另有 ${overlappingCount - 1} 项安排',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 5,
                    children: [
                      _MetaItem(
                        icon: slot.kind == DayScheduleKind.exam
                            ? Icons.location_on_outlined
                            : Icons.place_outlined,
                        text: slot.course.location.trim().isEmpty
                            ? '地点待定'
                            : slot.course.location,
                      ),
                      _MetaItem(
                        icon: Icons.schedule_rounded,
                        text: slot.hasFixedTime
                            ? '${slot.clockLabel} · ${slot.sectionLabel}'
                            : '时间待定',
                      ),
                    ],
                  ),
                  if (note.trim().isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Text(
                      note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (next != null) ...[
                    const SizedBox(height: 11),
                    Divider(height: 1, color: accent.withValues(alpha: 0.20)),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Icon(
                          Icons.skip_next_rounded,
                          size: 16,
                          color: AppColors.textSecondary(context),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _nextSummary(next!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NextArrangementHint extends StatelessWidget {
  const _NextArrangementHint({required this.slot, required this.minutesUntil});

  final DayScheduleSlot slot;
  final int minutesUntil;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = _accentFor(context, slot);
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(Icons.upcoming_outlined, size: 19, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _nextSummary(slot),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '还有 ${_formatMinutes(minutesUntil)}',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayHeading extends StatelessWidget {
  const _DayHeading({
    required this.date,
    required this.dayIndex,
    required this.currentWeek,
    required this.itemCount,
    required this.isToday,
  });

  final DateTime? date;
  final int dayIndex;
  final int currentWeek;
  final int itemCount;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final weekday = scheduleDays[dayIndex];
    final dateText = date == null
        ? '$weekday · 第 $currentWeek 周'
        : '第 $currentWeek 周 · ${date!.month} 月 ${date!.day} 日 · $weekday';
    return Row(
      children: [
        Expanded(
          child: Text(
            dateText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (isToday) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '今天',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimaryContainer,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Text(
          '$itemCount 项安排',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _DayScheduleCard extends StatelessWidget {
  const _DayScheduleCard({
    required this.slot,
    required this.currentWeek,
    required this.onTap,
  });

  final DayScheduleSlot slot;
  final int currentWeek;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = AppColors.courseCardColor(context, slot.course.color);
    final note = slot.course.noteForWeek(currentWeek);
    final start = slot.hasFixedTime ? _formatMinute(slot.startMinute!) : '待定';
    final end = slot.hasFixedTime ? _formatMinute(slot.endMinute!) : '';
    final radius = BorderRadius.circular(14);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 55,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    start,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (end.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      end,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 13),
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.surface, width: 2),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: Ink(
                  decoration: BoxDecoration(
                    color: AppColors.courseCardColor(
                      context,
                      slot.course.color,
                    ),
                    borderRadius: radius,
                    border: Border.all(
                      color: AppColors.isDark(context)
                          ? const Color(0x3AFFFFFF)
                          : const Color(0x220F172A),
                      width: 0.8,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x16000000),
                        blurRadius: 12,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                slot.course.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 16,
                                  height: 1.25,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (slot.kind != DayScheduleKind.course) ...[
                              const SizedBox(width: 8),
                              _SourceBadge(slot: slot),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 5,
                          children: [
                            _MetaItem(
                              icon: slot.kind == DayScheduleKind.exam
                                  ? Icons.location_on_outlined
                                  : Icons.place_outlined,
                              text: slot.course.location.trim().isEmpty
                                  ? '地点待定'
                                  : slot.course.location,
                            ),
                            _MetaItem(
                              icon: Icons.view_agenda_outlined,
                              text: slot.kind == DayScheduleKind.exam
                                  ? slot.clockLabel
                                  : slot.sectionLabel,
                            ),
                          ],
                        ),
                        if (note.trim().isNotEmpty) ...[
                          const SizedBox(height: 7),
                          Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  const _MetaItem({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: AppColors.textSecondary(context)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.slot});

  final DayScheduleSlot slot;

  @override
  Widget build(BuildContext context) {
    final label = _sourceLabel(slot.kind);
    if (label.isEmpty) return const SizedBox.shrink();
    final accent = _accentFor(context, slot);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: AppColors.textPrimary(context),
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _FreeGap extends StatelessWidget {
  const _FreeGap({required this.minutes, required this.isLunchBreak});

  final int minutes;
  final bool isLunchBreak;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 73, bottom: 10),
      child: Row(
        children: [
          Expanded(child: Divider(color: AppColors.divider(context))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              isLunchBreak
                  ? '午休 · ${_formatMinutes(minutes)}'
                  : '空闲 ${_formatMinutes(minutes)}',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Divider(color: AppColors.divider(context))),
        ],
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 54),
      child: Column(
        children: [
          Icon(
            Icons.event_available_outlined,
            size: 36,
            color: AppColors.primaryDeep,
          ),
          const SizedBox(height: 10),
          Text(
            '这一天暂无安排',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

String _noticeTitle(DayScheduleKind kind, DayScheduleNotice notice) {
  if (kind == DayScheduleKind.exam) {
    return switch (notice) {
      DayScheduleNotice.upcoming => '即将考试',
      DayScheduleNotice.ongoing => '正在考试',
      DayScheduleNotice.endingSoon => '即将结束',
    };
  }
  if (kind == DayScheduleKind.custom) {
    return switch (notice) {
      DayScheduleNotice.upcoming => '即将开始',
      DayScheduleNotice.ongoing => '正在进行',
      DayScheduleNotice.endingSoon => '即将结束',
    };
  }
  return switch (notice) {
    DayScheduleNotice.upcoming => '即将上课',
    DayScheduleNotice.ongoing => '正在上课',
    DayScheduleNotice.endingSoon => '即将下课',
  };
}

String _countdownLead(DayScheduleKind kind, DayScheduleNotice notice) {
  if (notice == DayScheduleNotice.upcoming) {
    return kind == DayScheduleKind.exam ? '距开考' : '距开始';
  }
  if (kind == DayScheduleKind.course) {
    return '距下课';
  }
  return '距结束';
}

String _sourceLabel(DayScheduleKind kind) {
  return switch (kind) {
    DayScheduleKind.exam => '考试',
    DayScheduleKind.custom => '日程',
    DayScheduleKind.course => '',
  };
}

String _nextLead(DayScheduleKind kind) {
  return switch (kind) {
    DayScheduleKind.exam => '下一场考试',
    DayScheduleKind.custom => '下一项日程',
    DayScheduleKind.course => '下一门',
  };
}

String _nextSummary(DayScheduleSlot slot) {
  final location = slot.course.location.trim();
  final parts = <String>[
    _nextLead(slot.kind),
    slot.course.title,
    if (location.isNotEmpty) location,
    if (slot.hasFixedTime) _formatMinute(slot.startMinute!),
  ];
  return '${parts.first}：${parts.skip(1).join(' · ')}';
}

Color _accentFor(BuildContext context, DayScheduleSlot slot) {
  if (slot.kind == DayScheduleKind.course) {
    return AppColors.primaryDeep;
  }
  return AppColors.courseCardColor(context, slot.course.color);
}

String _formatMinutes(int minutes) {
  if (minutes < 60) {
    return '$minutes 分钟';
  }
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours 小时' : '$hours 小时 $rest 分钟';
}

String _formatMinute(int minute) {
  final hour = (minute ~/ 60).toString().padLeft(2, '0');
  final minutePart = (minute % 60).toString().padLeft(2, '0');
  return '$hour:$minutePart';
}
