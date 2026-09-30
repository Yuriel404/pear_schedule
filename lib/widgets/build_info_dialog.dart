import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/build_info.dart';

/// 展示隐藏的构建信息面板（长按应用页「设置」卡片触发）。
///
/// 只读展示，值可长按选中复制，便于反馈问题时粘贴。
Future<void> showBuildInfoDialog(BuildContext context, BuildInfo info) {
  final textPrimary = AppColors.textPrimary(context);
  final textSecondary = AppColors.textSecondary(context);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.card(dialogContext),
      title: Text(
        '构建信息',
        style: TextStyle(color: textPrimary, fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BuildInfoRow(label: '版本号', value: info.version),
          const SizedBox(height: 12),
          _BuildInfoRow(
            label: '构建时间（UTC+8）',
            value: info.buildTime == null
                ? '开发构建（未注入）'
                : _formatDateTime(info.buildTime!),
          ),
          const SizedBox(height: 12),
          _BuildInfoRow(label: '应用包名', value: info.packageName),
          const SizedBox(height: 12),
          _BuildInfoRow(label: '运行平台', value: info.platform),
          const SizedBox(height: 6),
          Text(
            '用于排查问题时核对安装的到底是哪一次构建。',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}

class _BuildInfoRow extends StatelessWidget {
  const _BuildInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 2),
        SelectableText(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary(context),
          ),
        ),
      ],
    );
  }
}

String _formatDateTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
}
