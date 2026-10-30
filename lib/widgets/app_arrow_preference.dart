import 'app_preference.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

class AppArrowPreference extends StatelessWidget {
  const AppArrowPreference({
    super.key,
    required this.title,
    this.summary,
    this.value,
    this.startAction,
    this.onClick,
    this.alignLeading = false,
    this.insideMargin = MiuixBasicComponentDefaults.insideMargin,
  });

  final bool alignLeading;
  final String title;
  final String? summary;
  final String? value;
  final Widget? startAction;
  final VoidCallback? onClick;
  final EdgeInsetsGeometry insideMargin;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    return AppPreference(
      title: title,
      summary: summary,
      startAction: startAction,
      onClick: onClick,
      insideMargin: insideMargin,
      alignLeading: alignLeading,
      endActions: [
        if (value != null)
          Flexible(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: MiuixText(
                value!,
                style: theme.textStyles.body1,
                color: theme.colors.onSurfaceVariantSummary,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        Transform.flip(
          flipX: Directionality.of(context) == TextDirection.rtl,
          child: MiuixIcon(
            vector: MiuixIcons.basic.arrowRight,
            size: 16,
            tint: theme.colors.onSurfaceVariantActions,
          ),
        ),
      ],
    );
  }
}
