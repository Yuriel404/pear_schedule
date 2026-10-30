import 'app_text.dart';
import 'app_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_miuix/miuix.dart';

import '../app/app_colors.dart';
import '../models/exam_entry.dart';
import '../models/score_entry.dart';

/// 一次提醒最多列出多少条。
///
/// 新生 / 清过数据的设备上第一批成绩可能十几二十门，全列出来弹窗会很长。
/// 这里只列前 [_maxVisibleItems] 条，剩下的给出总数提示——条目本身一条不落
/// 地记为"已提醒"（见调用方），不会下次换个顺序再弹一遍。
const int _maxVisibleItems = 8;

/// 考试安排提醒弹窗：展示本次同步里新增的、还没考的考试。
Future<void> showExamAlertDialog(
  BuildContext context,
  List<ExamEntry> exams,
) async {
  if (exams.isEmpty) {
    return;
  }
  final visible = exams.take(_maxVisibleItems).toList();
  final hidden = exams.length - visible.length;
  await showAppDialog<void>(
    context: context,
    builder: (dialogContext) => _AlertDialog(
      title: exams.length == 1 ? '梨课程-考试通知' : '梨课程-考试通知（${exams.length} 门）',
      icon: Icons.event_note_rounded,
      subtitle: '教务系统更新了考试安排，以下考试尚未开始：',
      children: [
        for (final exam in visible)
          _AlertItem(
            title: exam.title,
            lines: [
              if (exam.courseCode.isNotEmpty) '课程号 ${exam.courseCode}',
              if (exam.examTime.isNotEmpty) '时间 ${exam.examTime}',
              if (exam.examRoom.isNotEmpty) '地点 ${exam.examRoom}',
              if (exam.seatNumber.isNotEmpty) '座位 ${exam.seatNumber}',
            ],
          ),
        if (hidden > 0) _MoreHint(text: '其余 $hidden 门考试可在「考试安排」页查看'),
      ],
    ),
  );
}

/// 成绩提醒弹窗：展示本次拉取相对上次的变动。
///
/// 不再按学期过滤，也不区分正考 / 补考 / 重修：新增记录、分数变化、
/// 记录消失都按“成绩有变动”呈现。
Future<void> showScoreAlertDialog(
  BuildContext context,
  List<ScoreChange> changes,
) async {
  if (changes.isEmpty) {
    return;
  }
  final visible = changes.take(_maxVisibleItems).toList();
  final hidden = changes.length - visible.length;
  final addedCount = changes.fold<int>(
    0,
    (sum, change) => sum + change.added.length,
  );
  final removedCount = changes.fold<int>(
    0,
    (sum, change) => sum + change.removed.length,
  );
  final subtitle = addedCount > 0 && removedCount > 0
      ? '教务成绩有新增或变更，也有记录不再返回：'
      : addedCount > 0
      ? '教务成绩有以下变动：'
      : '以下成绩记录不再返回：';
  await showAppDialog<void>(
    context: context,
    builder: (dialogContext) => _AlertDialog(
      title: changes.length == 1
          ? '梨课程-成绩有变动'
          : '梨课程-成绩有变动（${changes.length} 门）',
      icon: Icons.school_rounded,
      subtitle: subtitle,
      children: [
        for (final change in visible)
          _AlertItem(
            title: change.title,
            lines: [
              if (change.added.isNotEmpty)
                '成绩 ${change.added.map((entry) => entry.score.isEmpty ? '—' : entry.score).join(' / ')}',
              if (change.removed.isNotEmpty)
                '已移除 ${change.removed.length} 条记录'
                    '${_removedScoresOf(change)}',
              if (change.courseCode.isNotEmpty) '课程号 ${change.courseCode}',
              if (change.semester.isNotEmpty) '学期 ${change.semester}',
            ],
            highlight: change.added.isEmpty ? null : change.added.last.score,
          ),
        if (hidden > 0) _MoreHint(text: '其余 $hidden 门变动可在「成绩」页查看'),
      ],
    ),
  );
}

String _removedScoresOf(ScoreChange change) {
  final scores = [
    for (final entry in change.removed)
      if (entry.score.trim().isNotEmpty) entry.score.trim(),
  ];
  return scores.isEmpty ? '' : '（${scores.join(' / ')}）';
}

class _AlertDialog extends StatelessWidget {
  const _AlertDialog({
    required this.title,
    required this.icon,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final IconData icon;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    return AppDialog(
      icon: Icon(icon, color: MiuixTheme.of(context).colors.primary),
      title: title,
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AppText(
              subtitle,
              style: TextStyle(fontSize: 13, height: 1.5, color: textSecondary),
            ),
            const SizedBox(height: 12),
            for (var index = 0; index < children.length; index++) ...[
              if (index > 0)
                SizedBox(
                  height: 24,
                  child: Center(child: MiuixHorizontalDivider()),
                ),
              children[index],
            ],
          ],
        ),
      ),
      actions: [
        MiuixButton(
          colors: MiuixButtonDefaults.buttonColorsPrimary(context),
          onPressed: () => Navigator.of(context).pop(),
          child: const AppText('知道了'),
        ),
      ],
    );
  }
}

/// 「其余 N 门…」的收尾提示：只说明去哪儿看，不重复列条目。
class _MoreHint extends StatelessWidget {
  const _MoreHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: AppText(
        text,
        style: TextStyle(
          fontSize: 13,
          height: 1.5,
          color: AppColors.textSecondary(context),
        ),
      ),
    );
  }
}

class _AlertItem extends StatelessWidget {
  const _AlertItem({required this.title, required this.lines, this.highlight});

  final String title;
  final List<String> lines;

  /// 需要突出的值（成绩分数）。
  final String? highlight;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: AppText(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  height: 1.4,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
            if (highlight != null && highlight!.trim().isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentContainer(context),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: AppText(
                  highlight!.trim(),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: MiuixTheme.of(context).colors.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (lines.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: AppText(
                line,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: textSecondary,
                ),
              ),
            ),
        ],
      ],
    );
  }
}
