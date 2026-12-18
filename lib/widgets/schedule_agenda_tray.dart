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
  });

  /// 当前查看周的周一零点。
  final DateTime weekStart;
  final ValueChanged<AgendaEntry> onOpenEntry;
  final ValueChanged<AgendaEntry> onToggleEntry;
  final VoidCallback onOpenAgenda;

  @override
  State<ScheduleAgendaTray> createState() => _ScheduleAgendaTrayState();
}

class _ScheduleAgendaTrayState extends State<ScheduleAgendaTray> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final agenda = AppScope.of(context).agenda;
    return ListenableBuilder(
      listenable: agenda,
      builder: (context, child) {
        final weekEnd = widget.weekStart.add(const Duration(days: 6));
        final today = AgendaEntry.dayOnly(agenda.today);
        final weekEntries =
            agenda.entriesBetween(widget.weekStart, weekEnd).where((entry) {
              if (entry.isTodo && entry.done) return false;
              final date = entry.date;
              return !(entry.isTodo &&
                  date != null &&
                  AgendaEntry.dayOnly(date).isBefore(today));
            }).toList()..sort(AgendaEntry.compareEntries);
        final weekTodos = weekEntries.where((entry) => entry.isTodo).toList();
        final weekEvents = weekEntries.where((entry) => entry.isEvent).toList();
        final overdue = agenda.overdueTodoEntries;
        final unscheduled = agenda.unscheduledEntries;

        final dayGroups = <DateTime, List<AgendaEntry>>{};
        for (final entry in weekEntries) {
          final date = entry.date;
          if (date == null) continue;
          dayGroups.putIfAbsent(AgendaEntry.dayOnly(date), () => []).add(entry);
        }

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
                              '本周待办 ${weekTodos.length}',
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
                if (weekEntries.isEmpty &&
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
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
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
                  color: accent,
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
                      color: AppColors.textPrimary(context),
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
