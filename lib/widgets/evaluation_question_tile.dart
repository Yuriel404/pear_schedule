import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';

/// 评价内容页的一道题：题号、题干、分值标签与五档选项。
class EvaluationQuestionTile extends StatelessWidget {
  const EvaluationQuestionTile({
    super.key,
    required this.index,
    required this.question,
    required this.selectedValue,
    required this.onSelected,
    required this.readOnly,
  });

  final int index;
  final EvaluationQuestion question;
  final String? selectedValue;
  final ValueChanged<String> onSelected;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final scoreLabel = question.maxScore <= 0
        ? '不计分'
        : '${formatEvaluationScore(question.maxScore)}分';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '${index + 1}',
                  style: AppType.secondary.copyWith(
                    color: AppColors.textSecondary(context),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  question.text,
                  style: AppType.bodyDense.copyWith(
                    color: AppColors.textPrimary(context),
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.cardSoft(context),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  scoreLabel,
                  style: AppType.caption.copyWith(
                    color: AppColors.textSecondary(context),
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in question.options)
                  _OptionButton(
                    label: option.label,
                    score: question.maxScore > 0 ? option.score : null,
                    selected: option.value == selectedValue,
                    readOnly: readOnly,
                    onTap: () => onSelected(option.value),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Divider(height: 1, color: AppColors.divider(context)),
        ],
      ),
    );
  }
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({
    required this.label,
    required this.score,
    required this.selected,
    required this.readOnly,
    required this.onTap,
  });

  final String label;
  final double? score;
  final bool selected;
  final bool readOnly;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? scheme.onPrimary
        : AppColors.textPrimary(context);
    final button = Material(
      color: selected ? scheme.primary : AppColors.cardSoft(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: selected
            ? BorderSide.none
            : BorderSide(color: AppColors.divider(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: readOnly ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: label,
                    style: AppType.secondary.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (score != null)
                    TextSpan(
                      text: ' ${formatEvaluationScore(score!)}分',
                      style: AppType.caption.copyWith(
                        color: selected
                            ? scheme.onPrimary.withValues(alpha: 0.9)
                            : AppColors.accentDeep(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!readOnly || selected) return button;
    return Opacity(opacity: 0.55, child: button);
  }
}
