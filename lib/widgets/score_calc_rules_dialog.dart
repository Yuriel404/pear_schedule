import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../data/score_calc_rules.dart';
import 'app_dialog.dart';

/// 打开「统计与综测规则」说明。
///
/// 入口是成绩统计面板标题旁的问号：规则本身不占主界面，但用户对「为什么
/// 这门课没算进去」有疑问时能立刻查到。
Future<void> showScoreCalcRulesDialog(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    icon: Icons.help_outline_rounded,
    title: scoreCalcRulesTitle,
    showCloseButton: true,
    barrierDismissible: true,
    content: const _ScoreCalcRulesContent(),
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

class _ScoreCalcRulesContent extends StatelessWidget {
  const _ScoreCalcRulesContent();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _RuleBlock(icon: Icons.checklist_rounded, text: scoreCalcRuleSelection),
        SizedBox(height: 14),
        _RuleBlock(
          icon: Icons.info_outline_rounded,
          text: scoreCalcRuleAssessment,
        ),
        SizedBox(height: 14),
        _RuleBlock(
          icon: Icons.tune_rounded,
          text: scoreCalcRuleDefaultSelection,
        ),
      ],
    );
  }
}

class _RuleBlock extends StatelessWidget {
  const _RuleBlock({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // 图标与首行文字视觉对齐，而不是顶着行顶。
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 17, color: AppColors.accentDeep(context)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
      ],
    );
  }
}
