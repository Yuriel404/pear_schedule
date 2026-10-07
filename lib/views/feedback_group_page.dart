import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/bottom_safe_area.dart';

/// 反馈交流群提示页：说明用途、给出群号，并提供一键加入的链接。
///
/// 入口放在「关于」里——反馈是低频动作，不需要占常驻入口。
/// 页面上所有跳转都是系统浏览器打开外部链接，应用本身不会读取任何群信息。
class FeedbackGroupPage extends StatelessWidget {
  const FeedbackGroupPage({super.key});

  /// 群名（与 QQ 群里显示的一致）。
  static const groupName = '3群梨课程反馈群';

  /// 群号：链接打不开时，可以在 QQ 里搜索群号加群。
  static const groupNumber = '1095467610';

  /// QQ 官方的加群链接。
  static const groupUrl = 'https://qm.qq.com/q/aCOP6u2Cd2';

  Future<void> _open(BuildContext context) async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('打开反馈群链接', detail: groupUrl);
    final ok = await dependencies.links.open(groupUrl);
    if (!context.mounted || ok) return;
    dependencies.diagnostics.addAction(
      '打开反馈群链接 · 失败',
      detail: groupUrl,
      isError: true,
    );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('链接打开失败，可复制群号在 QQ 里搜索加群')));
  }

  Future<void> _copyGroupNumber(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: groupNumber));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('群号已复制')));
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('反馈交流群'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + bottomSafePadding(context),
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.forum_outlined,
                      size: 20,
                      color: AppColors.primaryDeep,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      groupName,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '遇到登录或同步问题、有功能建议，或者只是想聊聊课表，'
                  '都可以加入反馈群。开发者也在群里，反馈会被看到。',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                _GroupNumberRow(onCopy: () => _copyGroupNumber(context)),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _open(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primaryDeep,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.group_add_rounded, size: 18),
                    label: const Text('点击加入群聊'),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '若链接打不开，可复制上方群号，在 QQ 里搜索群号加群。',
                  style: TextStyle(fontSize: 11.5, color: textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 群号行：群号 + 复制按钮（链接不可用时的兜底路径）。
class _GroupNumberRow extends StatelessWidget {
  const _GroupNumberRow({required this.onCopy});

  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Text(
            '群号',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              FeedbackGroupPage.groupNumber,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('复制'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }
}
