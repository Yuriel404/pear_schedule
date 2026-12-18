import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/agenda_entry.dart';

/// 课表页的折叠式待办托盘。
///
/// 课程网格负责空间布局，这里负责让有日期的事项保持可见：本周未完成待办、
/// 本周日程、逾期待办和未安排待办都能在周课表页面直接看到并勾选。
class ScheduleAgendaTray extends StatefulWidget {
  const ScheduleAgendaTray({
    super.key,
    required this.weekStart,
    required this.onOpenEntry,
    required this.onToggleEntry,
    required this.onOpenAgenda,
    this.onAddTodo,
    this.initiallyExpanded = false,
  });

  /// 当前查看周的周一零点。
  final DateTime weekStart;
  final ValueChanged<AgendaEntry> onOpenEntry;
  final ValueChanged<AgendaEntry> onToggleEntry;
  final VoidCallback onOpenAgenda;
  final VoidCallback? onAddTodo;
  final bool initiallyExpanded;

  @override
  State<ScheduleAgendaTray> createState() => _ScheduleAgendaTrayState();
}

class _ScheduleAgendaTrayState extends State<ScheduleAgendaTray> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final agenda = AppScope.of(context).agenda;
    return ListenableBuilder(
      listenable: agenda,
      builder: (context, child) {
        final weekEnd = widget.weekStart.add(const Duration(days: 6));
        final today = AgendaEntry.dayOnly(agenda.today);
        final allWeekEntries =
            agenda.entriesBetween(widget.weekStart, weekEnd).toList()
              ..sort(AgendaEntry.compareEntries);
        final weekTodos = [
          for (final entry in allWeekEntries)
            if (entry.isTodo &&
                (entry.date == null ||
                    !AgendaEntry.dayOnly(entry.date!).isBefore(today)))
              entry,
        ];
        final doneTodoCount = weekTodos.where((entry) => entry.done).length;
        final weekEvents = allWeekEntries
            .where((entry) => entry.isEvent)
            .toList();
        final weekEntries = [
          for (final entry in allWeekEntries)
            if (!(entry.isTodo &&
                entry.date != null &&
                AgendaEntry.dayOnly(entry.date!).isBefore(today)))
              entry,
        ];
        final visibleWeekEntries = [
          for (final entry in weekEntries)
            if (!(entry.isTodo && entry.done) || agenda.showCompleted) entry,
        ];
        final overdue = agenda.overdueTodoEntries;
        final unscheduled = agenda.unscheduledEntries;

        final dayGroups = <DateTime, List<AgendaEntry>>{};
        for (final entry in visibleWeekEntries) {
          final date = entry.date;
          if (date == null) continue;
          dayGroups.putIfAbsent(AgendaEntry.dayOnly(date), () => []).add(entry);
        }
        final todoProgress = weekTodos.isEmpty
            ? '本周待办'
            : '本周待办 $doneTodoCount/${weekTodos.length}';

        return Container(
          key: const ValueKey('schedule-agenda-tray'),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppColors.divider(context).withValues(alpha: 0.65),
              width: 0.8,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: const ValueKey('schedule-agenda-tray-toggle'),
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.checklist_rounded,
                        size: 18,
                        color: AppColors.accentDeep(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _SummaryText(
                              todoProgress,
                              key: const ValueKey('schedule-tray-todo-count'),
                            ),
                            if (weekEvents.isNotEmpty)
                              _SummaryText('日程 ${weekEvents.length}'),
                            if (overdue.isNotEmpty)
                              _SummaryText(
                                '逾期 ${overdue.length}',
                                color: AppColors.danger(context),
                              ),
                            if (unscheduled.isNotEmpty)
                              _SummaryText('未安排 ${unscheduled.length}'),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: AppColors.textSecondary(context),
                      ),
                    ],
                  ),
                ),
              ),
              if (_expanded) ...[
                Divider(
                  height: 0.8,
                  thickness: 0.8,
                  color: AppColors.divider(context).withValues(alpha: 0.6),
                ),
                if (visibleWeekEntries.isEmpty &&
                    overdue.isEmpty &&
                    unscheduled.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      '这一周没有待办或日程',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 210),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (overdue.isNotEmpty)
                            _buildGroup(
                              context,
                              title: '已逾期',
                              entries: overdue,
                              showDate: true,
                              danger: true,
                            ),
                          for (final group in dayGroups.entries)
                            _buildGroup(
                              context,
                              title: _dayLabel(group.key, agenda.today),
                              entries: group.value,
                            ),
                          if (unscheduled.isNotEmpty)
                            _buildGroup(
                              context,
                              title: '未安排',
                              entries: unscheduled,
                            ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 8, 4),
                  child: Row(
                    children: [
                      if (widget.onAddTodo != null)
                        TextButton.icon(
                          key: const ValueKey('schedule-agenda-tray-add'),
                          onPressed: widget.onAddTodo,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text(
                            '新建待办',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                      const Spacer(),
                      TextButton(
                        key: const ValueKey('schedule-agenda-tray-open'),
                        onPressed: widget.onOpenAgenda,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('打开完整日程'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildGroup(
    BuildContext context, {
    required String title,
    required List<AgendaEntry> entries,
    bool showDate = false,
    bool danger = false,
  }) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 2),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: danger ? AppColors.danger(context) : secondary,
            ),
          ),
        ),
        for (final entry in entries) _buildEntryRow(context, entry, showDate),
        const SizedBox(height: 2),
      ],
    );
  }

  Widget _buildEntryRow(
    BuildContext context,
    AgendaEntry entry,
    bool showDate,
  ) {
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final date = entry.date;
    final meta = [
      if (showDate && date != null) '${date.month}/${date.day}',
      entry.timeLabel,
      if (entry.courseTitle.isNotEmpty) '课程 · ${entry.courseTitle}',
    ].join(' · ');
    return InkWell(
      key: ValueKey('schedule-agenda-tray-entry-${entry.id}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => widget.onOpenEntry(entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            if (entry.isTodo)
              IconButton(
                key: ValueKey('schedule-agenda-tray-toggle-${entry.id}'),
                tooltip: entry.done ? '取消完成' : '标记完成',
                onPressed: () => widget.onToggleEntry(entry),
                style: IconButton.styleFrom(
                  minimumSize: const Size(32, 36),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  entry.done
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 19,
                  color: entry.done ? secondary : accent,
                ),
              )
            else
              SizedBox(
                width: 32,
                height: 36,
                child: Center(
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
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
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: entry.done
                          ? secondary
                          : AppColors.textPrimary(context),
                      decoration: entry.done
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: secondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 17,
              color: secondary.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }

  static String _dayLabel(DateTime date, DateTime today) {
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final todayOnly = AgendaEntry.dayOnly(today);
    final prefix = date == todayOnly ? '今天 · ' : '';
    return '$prefix${date.month}/${date.day} 周${weekdays[date.weekday - 1]}';
  }
}

/// 课表页右下角的待办入口：不占课表纵向空间，点开底部待办面板。
class ScheduleAgendaButton extends StatelessWidget {
  const ScheduleAgendaButton({
    super.key,
    required this.weekStart,
    required this.onPressed,
    this.onDelete,
  });

  final DateTime weekStart;
  final VoidCallback onPressed;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final agenda = AppScope.of(context).agenda;
    return ListenableBuilder(
      listenable: agenda,
      builder: (context, child) {
        final today = AgendaEntry.dayOnly(agenda.today);
        final weekEntries = agenda.entriesBetween(
          weekStart,
          weekStart.add(const Duration(days: 6)),
        );
        final weekTodos = [
          for (final entry in weekEntries)
            if (entry.isTodo &&
                (entry.date == null ||
                    !AgendaEntry.dayOnly(entry.date!).isBefore(today)))
              entry,
        ];
        final doneCount = weekTodos.where((entry) => entry.done).length;
        final overdueCount = agenda.overdueTodoEntries.length;
        final label = weekTodos.isEmpty
            ? '待办'
            : '待办 $doneCount/${weekTodos.length}';
        return Material(
          color: AppColors.card(context),
          elevation: 4,
          shadowColor: AppColors.shadow(context),
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: const ValueKey('schedule-agenda-button'),
                onTap: onPressed,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 8, 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.checklist_rounded,
                        size: 18,
                        color: AppColors.accentDeep(context),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      if (overdueCount > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.danger(
                              context,
                            ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '逾期 $overdueCount',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.danger(context),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (onDelete != null)
                Tooltip(
                  message: '隐藏待办按钮',
                  child: InkWell(
                    key: const ValueKey('schedule-agenda-delete'),
                    onTap: onDelete,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(2, 10, 10, 10),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 从课表页打开底部待办面板。
Future<void> showScheduleAgendaSheet(
  BuildContext context, {
  required DateTime weekStart,
  required ValueChanged<AgendaEntry> onOpenEntry,
  required ValueChanged<AgendaEntry> onToggleEntry,
  required VoidCallback onOpenAgenda,
  VoidCallback? onAddTodo,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: ScheduleAgendaTray(
          weekStart: weekStart,
          initiallyExpanded: true,
          onOpenEntry: (entry) {
            Navigator.of(sheetContext).pop();
            onOpenEntry(entry);
          },
          onToggleEntry: onToggleEntry,
          onAddTodo: onAddTodo == null
              ? null
              : () {
                  Navigator.of(sheetContext).pop();
                  onAddTodo();
                },
          onOpenAgenda: () {
            Navigator.of(sheetContext).pop();
            onOpenAgenda();
          },
        ),
      ),
    ),
  );
}

class _SummaryText extends StatelessWidget {
  const _SummaryText(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.textPrimary(context),
      ),
    );
  }
}
