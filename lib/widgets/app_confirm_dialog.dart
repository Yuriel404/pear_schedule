import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 全站统一的确认弹窗。
///
/// 之前每个页面各自写一份 `AlertDialog`：`backgroundColor`、正文颜色、
/// 圆角、padding 都随缘，同一个「删除课程」在课表详情和自定义课程页
/// 长成两个样子。这里把这些基线收敛成一处：
///
/// - 卡片底色 / 28 圆角 / 去掉 Material3 自带的紫色蒙层（surfaceTint）；
/// - 标题用 `textPrimary`，正文用 `textSecondary` 并统一行高；
/// - 「取消」是次要操作（灰色文字按钮），「确认」是唯一的实心紫色按钮。
///
/// 破坏性操作（删除、清空）也用同一个实心紫，不引入红色等其他色系：
/// 危险性由图标和「不可恢复」这类文案表达，不靠颜色。
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = '取消',
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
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
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 12, 24, 16),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
      ),
      content: Text(
        message,
        style: TextStyle(fontSize: 14, height: 1.45, color: textSecondary),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: textSecondary),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentButtonSurface(context),
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
