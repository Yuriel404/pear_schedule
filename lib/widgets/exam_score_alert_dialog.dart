import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import 'course_code_link.dart';

/// 一次提醒最多列出多少条。
///
/// 新生 / 清过数据的设备上第一批成绩可能十几二十门，全列出来弹窗会很长。
/// 这里只列前 [_maxVisibleItems] 条，剩下的给出总数提示——条目本身一条不落
/// 地记为"已提醒"（见调用方），不会下次换个顺序再弹一遍。
const int _maxVisibleItems = 8;

/// 考试安排提醒弹窗：展示本次同步里新增的、还没考的考试。
Future<void> showExamAlertDialog(
  BuildContext context,
  List<ExamEntry> exams, {
  String? Function(ExamEntry exam)? teacherOf,
}) async {
  if (exams.isEmpty) {
    return;
  }
  final visible = exams.take(_maxVisibleItems).toList();
  final hidden = exams.length - visible.length;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _AlertDialog(
      title: exams.length == 1 ? '梨课程-考试通知' : '梨课程-考试通知（${exams.length} 门）',
      icon: Icons.event_note_rounded,
      subtitle: '教务系统更新了考试安排，以下考试尚未开始：',
      children: [
        for (final exam in visible)
          _AlertItem(
            title: exam.title,
            courseCode: exam.courseCode,
            courseName: exam.title,
            lines: _examAlertLines(exam, teacherOf),
          ),
        if (hidden > 0) _MoreHint(text: '其余 $hidden 门考试可在「考试安排」页查看'),
      ],
    ),
  );
}

/// 考试提醒条目里的明细行：时间、地点、座位号与任课教师。
///
/// 时间行会附上星期（由考试开始时间解析，解析不出时省略），方便快速确认。
/// 任课教师来自课表对照表，查不到时不再多写一行「任课教师」占位。
List<String> _examAlertLines(
  ExamEntry exam,
  String? Function(ExamEntry exam)? teacherOf,
) {
  final teacher = (teacherOf?.call(exam) ?? '').trim();
  final weekday = exam.weekdayLabel;
  return [
    if (exam.examTime.isNotEmpty)
      '时间 ${exam.examTime}${weekday.isEmpty ? '' : '（$weekday）'}',
    if (exam.examRoom.isNotEmpty) '地点 ${exam.examRoom}',
    if (exam.seatNumber.isNotEmpty) '座位 ${exam.seatNumber}',
    if (teacher.isNotEmpty) '任课教师 $teacher',
  ];
}

/// 成绩提醒弹窗：展示本次拉取相对上次的变动。
///
/// 不再按学期过滤，也不区分正考 / 补考 / 重修：新增记录、分数变化、
/// 记录消失都按“成绩有变动”呈现。
Future<bool> showScoreAlertDialog(
  BuildContext context,
  List<ScoreChange> changes,
) async {
  if (changes.isEmpty) {
    return false;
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
  final openEvaluation = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _AlertDialog(
      title: changes.length == 1
          ? '梨课程-成绩有变动'
          : '梨课程-成绩有变动（${changes.length} 门）',
      icon: Icons.school_rounded,
      subtitle: subtitle,
      offerEvaluation: scoreChangesHaveEvaluationPrompt(changes),
      children: [
        for (final change in visible)
          _AlertItem(
            title: change.title,
            courseCode: change.courseCode,
            courseName: change.title,
            lines: [
              if (change.added.isNotEmpty) _scoreEntriesLabel(change.added),
              if (change.removed.isNotEmpty)
                '已移除 ${change.removed.length} 条记录'
                    '${_removedScoresOf(change)}',
              if (change.semester.isNotEmpty) '学期 ${change.semester}',
            ],
            highlight: _scoreHighlight(change),
          ),
        if (hidden > 0) _MoreHint(text: '其余 $hidden 门变动可在「成绩」页查看'),
      ],
    ),
  );
  return openEvaluation ?? false;
}

/// 新增成绩行的文案。
///
/// “成绩请评教”本身已经是完整状态，不能再拼成“成绩 成绩请评教”。
String _scoreEntriesLabel(List<ScoreEntry> entries) {
  return entries
      .map((entry) {
        final score = entry.score.trim();
        if (score.isEmpty) return '成绩 —';
        if (hasEvaluationMarker(score)) return score;
        return '成绩 $score';
      })
      .join(' / ');
}

String? _scoreHighlight(ScoreChange change) {
  for (final entry in change.added.reversed) {
    final score = entry.score.trim();
    if (score.isEmpty) continue;
    return hasEvaluationMarker(score) ? null : score;
  }
  return null;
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
    this.offerEvaluation = false,
  });

  final String title;
  final IconData icon;
  final String subtitle;
  final List<Widget> children;
  final bool offerEvaluation;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.accentDeep(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              subtitle,
              style: TextStyle(fontSize: 13, height: 1.5, color: textSecondary),
            ),
            const SizedBox(height: 12),
            for (var index = 0; index < children.length; index++) ...[
              if (index > 0) const Divider(height: 24),
              children[index],
            ],
          ],
        ),
      ),
      actions: [
        if (offerEvaluation) ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('去评教'),
          ),
        ] else
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('知道了'),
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
      child: Text(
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
  const _AlertItem({
    required this.title,
    required this.lines,
    this.courseCode = '',
    this.courseName = '',
    this.highlight,
  });

  final String title;
  final List<String> lines;
  final String courseCode;
  final String courseName;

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
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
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
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  highlight!.trim(),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentDeep(context),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (courseCode.isNotEmpty || courseName.isNotEmpty) ...[
          const SizedBox(height: 4),
          CourseCodeLink(
            courseCode: courseCode,
            courseName: courseName,
            compact: true,
          ),
        ],
        if (lines.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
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
