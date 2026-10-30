import 'package:flutter/widgets.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import 'app_text.dart';

class DetailRow extends StatelessWidget {
  const DetailRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final labelText = AppText(
      label,
      style: AppTypography.callout.copyWith(
        color: AppColors.textSecondary(context),
        height: 21 / 16,
      ),
    );
    final valueText = AppText(
      value,
      style: AppTypography.callout.copyWith(
        color: AppColors.textPrimary(context),
        height: 21 / 16,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(16) > 22) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelText, const SizedBox(height: 4), valueText],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(48),
                child: labelText,
              ),
              const SizedBox(width: 12),
              Expanded(child: valueText),
            ],
          );
        },
      ),
    );
  }
}
