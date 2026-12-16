import 'package:flutter/material.dart';

import '../../app/app_colors.dart';
import '../../app/app_typography.dart';
import '../app_dialog.dart';

/// 桌面端「键盘快捷键」帮助。
///
/// 做成由命令面板或应用中心引导卡主动打开的弹窗，而不是首次启动强行弹一场
/// 新手教程：用户已经知道触发入口，说明才真正有用。内容只列已经实现的快捷键，
/// 不写「计划中」的组合。
Future<void> showDesktopShortcutsDialog(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    icon: Icons.keyboard_alt_outlined,
    title: '键盘快捷键',
    barrierDismissible: true,
    showCloseButton: true,
    content: const _ShortcutHelpBody(),
    actions: [
      AppDialogAction(
        label: '知道了',
        variant: AppDialogActionVariant.primary,
        autofocus: true,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

class _ShortcutHelpBody extends StatelessWidget {
  const _ShortcutHelpBody();

  static const _rows = <(String, String)>[
    ('Ctrl / Cmd + K', '打开命令面板，搜索页面、课程、周次与操作'),
    ('1 / 2 / 3 / 4', '桌面切到课表、空教室、大纲/实验、工具箱'),
    ('Ctrl / Cmd + 1 / 2 / 3', '窄窗口切到应用、课表、个人'),
    ('← / →', '课表内上一周 / 下一周'),
    ('T', '回到本周与今天'),
    ('Esc', '关闭弹窗、命令面板、课程面板与专注模式'),
    ('双击课程卡片', '打开完整详情、颜色与周次备注'),
    ('右键课程卡片', '打开课程菜单：详情、编辑等'),
  ];

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    // 大字号下「键帽 + 说明」并排会把键帽撑出弹窗：改为上下排列，
    // 行高随内容自然生长，弹窗内部仍可滚动。
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < _rows.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          if (stacked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _KeyCap(text: _rows[i].$1),
                const SizedBox(height: 5),
                Text(
                  _rows[i].$2,
                  style: AppType.secondary.copyWith(color: secondary),
                ),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _KeyCap(text: _rows[i].$1),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _rows[i].$2,
                      style: AppType.secondary.copyWith(color: secondary),
                    ),
                  ),
                ),
              ],
            ),
        ],
        const SizedBox(height: 14),
        Text(
          '快捷键只在应用窗口获得焦点时生效。命令面板里也能找到「查看键盘快捷键」。',
          style: AppType.caption.copyWith(color: secondary, height: 1.5),
        ),
      ],
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 128),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.9),
          width: 0.8,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.textPrimary(context),
          fontSize: 12,
          fontWeight: FontWeight.w600,
          height: 1.25,
        ),
      ),
    );
  }
}
