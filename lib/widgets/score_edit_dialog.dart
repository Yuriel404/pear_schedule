import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 编辑模拟成绩的结果；[clear] 表示撤销该门课的模拟，回到教务原值。
enum ScoreEditAction { apply, clear }

class ScoreEditResult {
  const ScoreEditResult(this.action, {this.value = ''});

  final ScoreEditAction action;
  final String value;
}

/// 模拟成绩输入弹窗。
///
/// 只负责收集一个分数文本（允许数字或「优 / 良」等等级），是否落盘由调用方
/// 决定——默认只改本次运行，用户另点「保存模拟」才写入本地存档。
Future<ScoreEditResult?> showScoreEditDialog({
  required BuildContext context,
  required String courseTitle,
  required String initialScore,
  required bool hasSimulation,
  required bool isPending,
}) {
  final controller = TextEditingController(text: initialScore);
  return showDialog<ScoreEditResult>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: AppColors.card(dialogContext),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          '模拟成绩',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary(dialogContext),
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                courseTitle,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(dialogContext),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isPending
                    ? '当前为模拟成绩（未保存，重启后失效）'
                    : hasSimulation
                    ? '当前为已保存的模拟成绩'
                    : '输入假设分数，看看对均分 / GPA 的影响',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary(dialogContext),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: '如 95、88.5 或 良',
                  filled: true,
                  fillColor: AppColors.cardSoft(dialogContext),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                onSubmitted: (_) => Navigator.of(dialogContext).pop(
                  ScoreEditResult(
                    ScoreEditAction.apply,
                    value: controller.text.trim(),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (hasSimulation)
            TextButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(const ScoreEditResult(ScoreEditAction.clear)),
              child: const Text('撤销模拟'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(
              ScoreEditResult(
                ScoreEditAction.apply,
                value: controller.text.trim(),
              ),
            ),
            child: const Text('应用'),
          ),
        ],
      );
    },
  );
}
