import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 开学日期的取值规则。
///
/// 校历每年都在变，小学期等特殊情况还会让日期偏离常规，因此凡是"查询或
/// 推算开学日期"的入口都要先把这段话摆出来：应用只负责按学生填写的日期
/// 计算周次，不替学生保证日期本身的正确性。
const String semesterStartRuleReminder =
    '请去校历查看开学日期。具体规则如下：\n'
    '· 第1学期：开始日期为暑假后的第一个星期一；\n'
    '· 第2学期：开始日期为寒假后的第一个星期一。\n'
    '如有小学期，日期可能有所变动，请用户自行测试确认。';

/// 单行简版，用于空间有限的场合（例如云端同步弹窗底部）。
const String semesterStartRuleBrief =
    '开学日期以校历为准：第1学期为暑假后的第一个星期一，'
    '第2学期为寒假后的第一个星期一。';

/// 自动提醒在同一会话内是否已经展示过：每条路径都问一次会变成打扰。
bool _autoRemindedThisSession = false;

/// 弹出「如何确定开学日期」的完整规则。
Future<void> showSemesterStartRuleDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => const SemesterStartRuleDialog(),
  );
}

/// 自动触发时的入口：同一会话只弹一次，返回是否真的弹了。
///
/// 挂在所有"查询或计算相关日期"的入口上——打开日期选择器、点击课表页
/// 的「设置开学日期」等；之后任意时刻仍可通过设置页的常驻入口再看一次。
Future<bool> remindSemesterStartRule(BuildContext context) async {
  if (_autoRemindedThisSession) return false;
  _autoRemindedThisSession = true;
  await showSemesterStartRuleDialog(context);
  return true;
}

class SemesterStartRuleDialog extends StatelessWidget {
  const SemesterStartRuleDialog({super.key});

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
      title: Row(
        children: [
          Icon(
            Icons.calendar_month_outlined,
            size: 18,
            color: AppColors.primaryDeep,
          ),
          const SizedBox(width: 8),
          Text(
            '如何确定开学日期',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '请去校历查看开学日期。具体规则如下：',
            style: TextStyle(fontSize: 14, height: 1.45, color: textSecondary),
          ),
          const SizedBox(height: 12),
          _buildRuleRow(
            context,
            term: '第1学期',
            rule: '开始日期为暑假后的第一个星期一',
          ),
          const SizedBox(height: 8),
          _buildRuleRow(
            context,
            term: '第2学期',
            rule: '开始日期为寒假后的第一个星期一',
          ),
          const SizedBox(height: 14),
          Text(
            '如有小学期，日期可能有所变动，请用户自行测试确认。',
            style: TextStyle(fontSize: 13, height: 1.45, color: textSecondary),
          ),
        ],
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primaryDeep,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('我知道了'),
        ),
      ],
    );
  }

  Widget _buildRuleRow(
    BuildContext context, {
    required String term,
    required String rule,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          term,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.primaryDeep,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            rule,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
      ],
    );
  }
}
