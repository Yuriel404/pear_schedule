import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

import '../app/app_typography.dart';
import 'app_text.dart';

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon,
    this.action,
  });

  final String title;
  final String message;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 40, color: colors.onSurfaceVariantSummary),
                const SizedBox(height: 16),
              ],
              Semantics(
                header: true,
                child: AppText(
                  title,
                  textAlign: TextAlign.center,
                  style: AppTypography.headline.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              AppText(
                message,
                textAlign: TextAlign.center,
                style: AppTypography.subheadline.copyWith(
                  color: colors.onSurfaceVariantSummary,
                  height: 1.4,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}
