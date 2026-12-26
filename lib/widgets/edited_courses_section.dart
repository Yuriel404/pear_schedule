import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_override.dart';
import 'app_confirm_dialog.dart';

/// 「已编辑的教务课程」列表：列出本地改过的教务课程修改记录，可逐条撤回。
///
/// 一条记录只对应一个周次段。同一门课被教务拆成多段时会有多条，撤回互不影响。
/// 没有记录时整块不占位。
class EditedCoursesSection extends StatelessWidget {
  const EditedCoursesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final schedule = AppScope.of(context).schedule;
    return ListenableBuilder(
      listenable: schedule,
      builder: (context, child) {
        final entries = schedule.courseOverrideEntries;
        if (entries.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      '已编辑的教务课程',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  _CountBadge(count: entries.length),
                ],
              ),
              const SizedBox(height: 10),
              for (final entry in entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _EditedCourseCard(entry: entry),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count 条',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.accentDeep(context),
        ),
      ),
    );
  }
}

class _EditedCourseCard extends StatelessWidget {
  const _EditedCourseCard({required this.entry});

  final CourseOverrideEntry entry;

  @override
  Widget build(BuildContext context) {
    final changes = entry.changes;
    final secondary = AppColors.textSecondary(context);
    final primary = AppColors.textPrimary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '第 ${entry.weeksLabel} 周',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: secondary,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => _withdraw(context),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: AppColors.accentDeep(context),
                ),
                child: const Text('撤回'),
              ),
            ],
          ),
          if (changes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final change in changes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: _ChangeRow(change: change),
                    ),
                ],
              ),
            ),
          ],
          if (!entry.applied) ...[
            const SizedBox(height: 8),
            Text(
              '课表中已找不到这一段',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: secondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _withdraw(BuildContext context) async {
    final schedule = AppScope.of(context).schedule;
    final diagnostics = AppScope.of(context).diagnostics;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '撤回修改',
      message: '将把「${entry.title}」（第 ${entry.weeksLabel} 周）恢复为教务系统原值，备注保留。',
      confirmLabel: '撤回',
    );
    if (!confirmed) return;
    diagnostics.addAction('撤回课程修改', detail: entry.title);
    await schedule.removeCourseOverrideByKey(entry.override.key);
  }
}

/// 一行差异：左侧字段名，右侧上下两行分别是教务原值与本地改后的值。
class _ChangeRow extends StatelessWidget {
  const _ChangeRow({required this.change});

  final CourseOverrideChange change;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Text(
            change.label,
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: secondary,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                change.original,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: secondary,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: secondary.withValues(alpha: 0.6),
                ),
              ),
              Text(
                change.edited,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
