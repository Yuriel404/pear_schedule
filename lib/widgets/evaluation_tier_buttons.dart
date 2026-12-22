import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';

/// 高 / 中 / 低三档按钮，供全部课程、分类和单门课程共用。
///
/// [selectedTier] 为空时三枚按钮都是动作按钮；非空时用于批量预填弹层里的
/// 档位选择，当前档位用主题主色实底显示。
class EvaluationTierButtons extends StatelessWidget {
  const EvaluationTierButtons({
    super.key,
    required this.onSelected,
    this.selectedTier,
    this.enabled = true,
    this.height = 44,
    this.keyPrefix,
  });

  final ValueChanged<EvaluationTier> onSelected;
  final EvaluationTier? selectedTier;
  final bool enabled;
  final double height;
  final String? keyPrefix;

  static const _tiers = [
    EvaluationTier.high,
    EvaluationTier.medium,
    EvaluationTier.low,
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < _tiers.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: _TierButton(
              key: keyPrefix == null
                  ? null
                  : ValueKey('${keyPrefix}_${_tiers[i].name}'),
              label: _tiers[i].label,
              selected: selectedTier == _tiers[i],
              enabled: enabled,
              height: height,
              onTap: () => onSelected(_tiers[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _TierButton extends StatelessWidget {
  const _TierButton({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.height,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = AppColors.accentDeep(context);
    final background = selected
        ? scheme.primary
        : AppColors.accentTint(context);
    final foreground = selected ? scheme.onPrimary : accent;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Center(
              child: Text(
                label,
                style: AppType.bodyDense.copyWith(
                  color: enabled
                      ? foreground
                      : foreground.withValues(alpha: 0.45),
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  height: 1.1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
