import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';
import 'evaluation_status_badge.dart';
import 'evaluation_tier_buttons.dart';

/// 总评价页与分类页共用的一门课程 / 教师卡片。
class EvaluationTaskCard extends StatelessWidget {
  const EvaluationTaskCard({
    super.key,
    required this.task,
    required this.onHigh,
    required this.onMedium,
    required this.onLow,
    required this.onViewAll,
    this.chosenTier,
    this.score,
    this.actionLabel = '查看全部',
  });

  final EvaluationTask task;
  final VoidCallback onHigh;
  final VoidCallback onMedium;
  final VoidCallback onLow;
  final VoidCallback? onViewAll;

  /// 已选档位（高 / 中 / 低 / 自定义），未设置时为空。
  final EvaluationTier? chosenTier;

  /// 教务或本地保存回显的总评分。
  final double? score;

  /// 右下角动作文案：未评 / 已保存为“自定义”，已评为“查看”。
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final turnedIn = task.status == EvaluationStatus.submitted;
    final accent = AppColors.accentDeep(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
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
                      task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.section.copyWith(
                        color: AppColors.textPrimary(context),
                        height: 1.35,
                      ),
                    ),
                    if (task.teacherName.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        task.teacherName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.secondary.copyWith(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  EvaluationStatusBadge(status: task.status),
                  if (score != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${formatEvaluationScore(score!)} 分',
                      style: AppType.number.copyWith(
                        fontSize: 13,
                        color: accent,
                        height: 1.1,
                      ),
                    ),
                  ],
                  if (chosenTier != null) ...[
                    const SizedBox(height: 4),
                    _TierTag(tier: chosenTier!),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (!turnedIn) ...[
                Expanded(
                  child: EvaluationTierButtons(
                    keyPrefix: 'evaluation_task_tier_${task.id}',
                    onSelected: (tier) {
                      switch (tier) {
                        case EvaluationTier.high:
                          onHigh();
                          break;
                        case EvaluationTier.medium:
                          onMedium();
                          break;
                        case EvaluationTier.low:
                          onLow();
                          break;
                        case EvaluationTier.custom:
                          break;
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ] else
                const Spacer(),
              TextButton(
                onPressed: onViewAll,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: accent,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(actionLabel),
                    const SizedBox(width: 2),
                    const Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TierTag extends StatelessWidget {
  const _TierTag({required this.tier});

  final EvaluationTier tier;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        tier.label,
        style: AppType.caption.copyWith(
          color: AppColors.accentDeep(context),
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}
