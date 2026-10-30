import 'app_text.dart';
import 'package:flutter/widgets.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';

class DetailRow extends StatelessWidget {
  const DetailRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: AppText(
              label,
              softWrap: false,
              maxLines: 1,
              overflow: TextOverflow.visible,
              style: AppTypography.subheadline.copyWith(
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          Expanded(
            child: AppText(
              value,
              style: AppTypography.body.copyWith(
                color: AppColors.textPrimary(context),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
