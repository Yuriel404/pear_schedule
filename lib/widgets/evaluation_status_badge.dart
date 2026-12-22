import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';

/// 评价任务状态标签：未评 / 待提交 / 已评。
class EvaluationStatusBadge extends StatelessWidget {
  const EvaluationStatusBadge({super.key, required this.status});

  final EvaluationStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      EvaluationStatus.pending => AppColors.textSecondary(context),
      EvaluationStatus.saved => AppColors.warning(context),
      EvaluationStatus.submitted => AppColors.success(context),
    };
    final label = switch (status) {
      EvaluationStatus.pending => '未评',
      EvaluationStatus.saved => '待提交',
      EvaluationStatus.submitted => '已评',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: AppType.caption.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}
