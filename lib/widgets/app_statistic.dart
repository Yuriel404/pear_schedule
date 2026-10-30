import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

import '../app/app_typography.dart';
import 'app_text.dart';

class AppStatistic extends StatelessWidget {
  const AppStatistic({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              value,
              style: AppTypography.title2.copyWith(
                fontWeight: FontWeight.w400,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            AppText(
              label,
              style: AppTypography.footnote.copyWith(
                color: colors.onSurfaceVariantSummary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AppStatistics extends StatelessWidget {
  const AppStatistics({super.key, required this.items});

  final List<AppStatistic> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(22) / 22;
      if (constraints.maxWidth < items.length * 96 * scale) {
        return Column(
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: AppText(item.label, style: AppTypography.body),
                    ),
                    const SizedBox(width: 12),
                    AppText(item.value, style: AppTypography.body),
                  ],
                ),
              ),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final item in items) Expanded(child: item)],
      );
    },
  );
}
