import 'app_text.dart';
import 'app_dialog.dart';
import 'package:flutter/widgets.dart';

import 'package:flutter_miuix/miuix.dart';

/// 确认操作通过 Navigator 返回选择结果。
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = '取消',
  MiuixActionRole confirmRole = MiuixActionRole.primary,
}) async {
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (dialogContext) => AppConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      confirmRole: confirmRole,
    ),
  );
  return confirmed ?? false;
}

class AppConfirmDialog extends StatelessWidget {
  const AppConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.cancelLabel = '取消',
    this.confirmRole = MiuixActionRole.primary,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final MiuixActionRole confirmRole;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    return AppDialog(
      sheet: false,
      title: title,
      content: AppText(
        message,
        style: theme.textStyles.body1.copyWith(
          color: theme.colors.onSurfaceSecondary,
        ),
      ),
      actions: [
        MiuixButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: AppText(cancelLabel),
        ),
        MiuixButton(
          role: confirmRole,
          onPressed: () => Navigator.of(context).pop(true),
          child: AppText(confirmLabel),
        ),
      ],
    );
  }
}
