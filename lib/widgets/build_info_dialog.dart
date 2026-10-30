import 'app_text.dart';
import 'app_selectable_text.dart';
import 'app_dialog.dart';
import 'package:flutter/widgets.dart';

import 'package:flutter_miuix/miuix.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/build_info.dart';

/// 展示隐藏的构建信息面板（长按应用页「设置」卡片触发）。
///
/// 值可长按选中复制，便于反馈问题时粘贴。底部另藏一个「接收测试版更新」开关，
/// 供内部测试用：刻意不放进常规设置页，避免普通用户误开。开启后，远端在版本
/// 指针里标注为测试版（`test: true`）的版本才会对本机提示更新。
Future<void> showBuildInfoDialog(BuildContext context, BuildInfo info) {
  final textSecondary = AppColors.textSecondary(context);
  return showAppDialog<void>(
    context: context,
    builder: (dialogContext) {
      final settings = AppScope.of(dialogContext).settings;
      return ListenableBuilder(
        listenable: settings,
        builder: (context, child) => AppDialog(
          title: '构建信息',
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
              AppText(
                '用于排查问题时核对安装的到底是哪一次构建。',
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              SizedBox(
                height: 26,
                child: Center(child: MiuixHorizontalDivider()),
              ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          '同时接收测试版更新',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        AppText(
                          '开启后，标注为测试版的版本也会提示更新',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  MiuixSwitch(
                    value: settings.receiveBetaUpdates,
                    onChanged: settings.setReceiveBetaUpdates,
                  ),
                ],
              ),
            ],
          ),
          actions: [
            MiuixButton(
              colors: MiuixButtonDefaults.buttonColorsPrimary(context),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const AppText('知道了'),
            ),
          ],
        ),
      );
    },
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
        AppText(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.normal,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 2),
        AppSelectableText(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w400,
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
