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
      value: value,
      startAction: startAction,
      onClick: onClick,
      insideMargin: insideMargin,
      alignLeading: alignLeading,
      endActions: [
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
