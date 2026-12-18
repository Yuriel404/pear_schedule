import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/semester_date_catalog.dart';
import '../models/semester_sync_plan.dart';

/// 用户在同步弹窗里的选择。
enum SemesterSyncChoice {
  /// 保留本地设置（或本地未设置时的「稍后自己设置」）。
  keepLocal,

  /// 采用参考日期（教务处、云端与智慧理工日期一致时）。
  useReference,

  /// 采用教务处系统给出的日期（来源冲突时）。
  useJwc,

  /// 采用云端校历给出的日期（来源冲突时）。
  useCloud,

  /// 采用智慧理工（ehall2）教学周历给出的日期（来源冲突时）。
  useEhall2,

  /// 暂不处理。
  postpone,
}

/// 弹出开学日期参考数据的询问框。
///
/// 两种形态共用这一个框：
/// - 参考数据一致（或只有一个来源）：展示来源明细 + 问句，
///   主按钮「使用参考日期」，次按钮「保留本地设置 / 稍后自己设置」；
/// - 来源互相冲突：教务处系统 / 云端校历 / 智慧理工周历 / 当前设置并列展示差异，
///   按钮由用户自己挑，**不替用户宣布哪个来源更正确**。
Future<SemesterSyncChoice?> showSemesterSyncDialog(
  BuildContext context,
  SemesterSyncPlan plan,
) {
  return showDialog<SemesterSyncChoice>(
    context: context,
    builder: (dialogContext) => SemesterSyncDialog(plan: plan),
  );
}

class SemesterSyncDialog extends StatelessWidget {
  const SemesterSyncDialog({super.key, required this.plan});

  final SemesterSyncPlan plan;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);

    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      title: Text(
        plan.title,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 来源明细按行展示：教务处系统 → 云端校历 → 智慧理工周历 → 当前设置。
          // 顺序与弹窗文案无关紧要，关键是用户能一眼对出差异在哪。
          if (plan.jwcDate != null)
            _PlanRow(label: '教务处系统', value: formatSemesterDate(plan.jwcDate!)),
          if (plan.cloudDate != null) ...[
            if (plan.jwcDate != null) const SizedBox(height: 8),
            _PlanRow(label: '云端校历', value: formatSemesterDate(plan.cloudDate!)),
          ],
          if (plan.ehall2Date != null) ...[
            if (plan.jwcDate != null || plan.cloudDate != null)
              const SizedBox(height: 8),
            _PlanRow(
              label: '智慧理工周历',
              value: formatSemesterDate(plan.ehall2Date!),
            ),
          ],
          if (plan.localDate != null) ...[
            const SizedBox(height: 8),
            _PlanRow(
              label: '当前设置',
              value: formatSemesterDate(plan.localDate!),
              highlight: true,
            ),
          ],
          const SizedBox(height: 14),
          Text(
            plan.message,
            style: TextStyle(fontSize: 14, height: 1.45, color: textSecondary),
          ),
        ],
      ),
      actions: [
        if (plan.hasConflict) ...[
          // 冲突：按可用来源并列展示选项，不预设哪个来源更正确；
          // 研究生 / 本科教务不可用时没有教务处按钮，避免点了无反应。
          if (plan.jwcDate != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: textSecondary),
              onPressed: () =>
                  Navigator.of(context).pop(SemesterSyncChoice.useJwc),
              child: const Text('使用教务处日期'),
            ),
          if (plan.cloudDate != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: textSecondary),
              onPressed: () =>
                  Navigator.of(context).pop(SemesterSyncChoice.useCloud),
              child: const Text('使用云端校历日期'),
            ),
          if (plan.ehall2Date != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: textSecondary),
              onPressed: () =>
                  Navigator.of(context).pop(SemesterSyncChoice.useEhall2),
              child: const Text('使用智慧理工日期'),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentButtonSurface(context),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(
              plan.localDate != null
                  ? SemesterSyncChoice.keepLocal
                  : SemesterSyncChoice.postpone,
            ),
            child: Text(plan.localDate != null ? '保留本地设置' : '稍后自己设置'),
          ),
        ] else ...[
          TextButton(
            style: TextButton.styleFrom(foregroundColor: textSecondary),
            onPressed: () => Navigator.of(context).pop(
              plan.localDate != null
                  ? SemesterSyncChoice.keepLocal
                  : SemesterSyncChoice.postpone,
            ),
            child: Text(plan.cancelLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentButtonSurface(context),
              foregroundColor: Colors.white,
            ),
            onPressed: () =>
                Navigator.of(context).pop(SemesterSyncChoice.useReference),
            child: Text(plan.confirmLabel),
          ),
        ],
      ],
    );
  }
}

/// 一行「标签：值」，值用等宽感的强调色标出。
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.label, required this.value, this.highlight});

  final String label;
  final String value;

  /// 当前设置行用强调色：它是弹窗里用户真正关心的「自己的」数据。
  final bool? highlight;

  @override
  Widget build(BuildContext context) {
    final isHighlight = highlight ?? false;
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary(context),
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isHighlight
                ? AppColors.accentDeep(context)
                : AppColors.textPrimary(context),
          ),
        ),
      ],
    );
  }
}
