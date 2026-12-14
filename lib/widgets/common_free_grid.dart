import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../data/schedule_data.dart';
import '../models/schedule_snapshot.dart';

/// 整周空闲热力网格。
///
/// 一行是一节，一列是一天。格子颜色表示「这一节有几个人有空」：
/// 全员有空用主题色实心，部分人有空用淡色，全员有课留灰。
/// 逐日文字列表仍然保留在下面，用来精确读起止时刻。
class CommonFreeGrid extends StatelessWidget {
  const CommonFreeGrid({
    super.key,
    required this.snapshots,
    required this.week,
    this.totalSections = 13,
    this.includeWeekends = true,
  });

  /// 参与比较的课表，第一份通常是本机课表。
  final List<ScheduleSnapshot> snapshots;
  final int week;
  final int totalSections;
  final bool includeWeekends;

  int get _dayCount => includeWeekends ? 7 : 5;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final soft = AppColors.cardSoft(context);
    final counts = _busyCounts();
    final participants = snapshots.isEmpty ? 1 : snapshots.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox(width: 22),
            for (var day = 0; day < _dayCount; day++)
              Expanded(
                child: Center(
                  child: Text(
                    scheduleDays[day].substring(1),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: secondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var section = 0; section < totalSections; section++)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${section + 1}',
                    style: TextStyle(fontSize: 9.5, color: secondary),
                  ),
                ),
                for (var day = 0; day < _dayCount; day++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: Container(
                        height: 15,
                        decoration: BoxDecoration(
                          color: _colorFor(
                            counts[day][section],
                            participants,
                            accent,
                            soft,
                          ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            _legend(context, accent, '全员空闲'),
            _legend(context, accent.withValues(alpha: 0.30), '部分空闲'),
            _legend(context, soft, '全员有课'),
          ],
        ),
      ],
    );
  }

  Widget _legend(BuildContext context, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }

  Color _colorFor(int freeCount, int participants, Color accent, Color soft) {
    if (freeCount <= 0) return soft;
    if (freeCount >= participants) return accent;
    return accent.withValues(alpha: 0.30);
  }

  /// 返回 counts[day][section] = 这一节有空的人数（在所选周次下）。
  List<List<int>> _busyCounts() {
    final target = week < 1 ? 1 : week;
    final participants = snapshots.isEmpty ? 1 : snapshots.length;
    final free = List.generate(
      7,
      (_) => List<int>.filled(totalSections, participants),
    );
    for (final snapshot in snapshots) {
      for (final course in snapshot.courses) {
        final active = course.weeks.isEmpty || course.weeks.contains(target);
        if (!active) continue;
        if (course.dayIndex < 0 || course.dayIndex > 6) continue;
        final start = course.startSection.clamp(0, totalSections - 1);
        final end = (course.startSection + course.sectionCount).clamp(
          0,
          totalSections,
        );
        for (var section = start; section < end; section++) {
          if (free[course.dayIndex][section] > 0) {
            free[course.dayIndex][section] -= 1;
          }
        }
      }
    }
    return free;
  }
}
