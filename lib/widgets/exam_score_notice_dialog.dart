import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/exam_entry.dart';
import '../models/exam_score_carousel_item.dart';
import '../models/score_entry.dart';
import 'app_dialog.dart';

/// 轮播条目 / 提醒列表点开后的完整信息。
///
/// 轮播条本身只放得下类型、课程名和一行明细；点开这里能看到考试的时间、
/// 地点、座位号，或成绩的分数、学分、学时、考核方式等全部字段。
Future<void> showExamScoreNoticeDetail(
  BuildContext context,
  ExamScoreCarouselItem item, {
  String? teacher,
  VoidCallback? onOpenTarget,
  String? targetLabel,
}) async {
  await showAppDialog<void>(
    context: context,
    icon: item.isExam ? Icons.event_note_rounded : Icons.school_rounded,
    title: item.isExam ? '考试通知' : '成绩提醒',
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final exam in item.exams)
          _DetailSection(
            title: exam.title,
            rows: [
              if (exam.courseCode.trim().isNotEmpty) ('课程号', exam.courseCode.trim()),
              if (exam.displayExamTime.trim().isNotEmpty)
                (
                  '时间',
                  '${exam.displayExamTime.trim()}'
                      '${exam.weekdayLabel.isEmpty ? '' : '（${exam.weekdayLabel}）'}',
                ),
              if (exam.displayExamRoom.trim().isNotEmpty)
                ('地点', exam.displayExamRoom.trim()),
              if (exam.displaySeatNumber.trim().isNotEmpty)
                ('座位', exam.displaySeatNumber.trim()),
              if ((teacher ?? '').trim().isNotEmpty) ('任课教师', teacher!.trim()),
              if (exam.semester.trim().isNotEmpty) ('学期', exam.semester.trim()),
              if (exam.note.trim().isNotEmpty) ('备注', exam.note.trim()),
            ],
          ),
        for (final score in item.scores)
          _DetailSection(
            title: score.title,
            rows: [
              if (score.courseCode.trim().isNotEmpty) ('课程号', score.courseCode.trim()),
              ('成绩', score.displayScore.trim().isEmpty ? '—' : score.displayScore.trim()),
              if (score.scoreFlag.trim().isNotEmpty) ('成绩标记', score.scoreFlag.trim()),
              if (score.credit.trim().isNotEmpty) ('学分', score.credit.trim()),
              if (score.totalHours.trim().isNotEmpty) ('总学时', score.totalHours.trim()),
              if (score.assessmentMethod.trim().isNotEmpty)
                ('考核方式', score.assessmentMethod.trim()),
              if (score.courseAttribute.trim().isNotEmpty)
                ('课程属性', score.courseAttribute.trim()),
              if (score.courseNature.trim().isNotEmpty)
                ('课程性质', score.courseNature.trim()),
              if (score.teacher.trim().isNotEmpty) ('任课教师', score.teacher.trim()),
              if (score.semester.trim().isNotEmpty) ('学期', score.semester.trim()),
            ],
          ),
      ],
    ),
    actions: [
      AppDialogAction(
        label: '关闭',
        onPressed: () => Navigator.of(context).pop(),
      ),
      if (onOpenTarget != null)
        AppDialogAction(
          label: targetLabel ?? (item.isExam ? '查看考试安排' : '查看成绩'),
          variant: AppDialogActionVariant.primary,
          onPressed: () {
            Navigator.of(context).pop();
            onOpenTarget();
          },
        ),
    ],
  );
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.rows});

  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              height: 1.4,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 4),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 68,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 2),
        ],
      ),
    );
  }
}

/// 把一条轮播条目里的考试 / 成绩展开成完整文本，供提醒面板与详情共用。
List<String> examDetailLines(ExamEntry exam, {String? teacher}) {
  return [
    if (exam.courseCode.trim().isNotEmpty) '课程号 ${exam.courseCode.trim()}',
    if (exam.displayExamTime.trim().isNotEmpty)
      '时间 ${exam.displayExamTime.trim()}'
          '${exam.weekdayLabel.isEmpty ? '' : '（${exam.weekdayLabel}）'}',
    if (exam.displayExamRoom.trim().isNotEmpty) '地点 ${exam.displayExamRoom.trim()}',
    if (exam.displaySeatNumber.trim().isNotEmpty)
      '座位 ${exam.displaySeatNumber.trim()}',
    if ((teacher ?? '').trim().isNotEmpty) '任课教师 ${teacher!.trim()}',
    if (exam.semester.trim().isNotEmpty) '学期 ${exam.semester.trim()}',
  ];
}

List<String> scoreDetailLines(ScoreEntry score) {
  return [
    if (score.courseCode.trim().isNotEmpty) '课程号 ${score.courseCode.trim()}',
    '成绩 ${score.displayScore.trim().isEmpty ? '—' : score.displayScore.trim()}',
    if (score.credit.trim().isNotEmpty) '学分 ${score.credit.trim()}',
    if (score.totalHours.trim().isNotEmpty) '总学时 ${score.totalHours.trim()}',
    if (score.assessmentMethod.trim().isNotEmpty) '考核方式 ${score.assessmentMethod.trim()}',
    if (score.courseAttribute.trim().isNotEmpty)
      '课程属性 ${score.courseAttribute.trim()}',
    if (score.courseNature.trim().isNotEmpty) '课程性质 ${score.courseNature.trim()}',
    if (score.teacher.trim().isNotEmpty) '任课教师 ${score.teacher.trim()}',
    if (score.semester.trim().isNotEmpty) '学期 ${score.semester.trim()}',
  ];
}

/// 应用中心「提醒」面板：主动查看全部考试通知与成绩提醒。
///
/// 轮播条只在有新内容时出现，关闭或翻过之后就没有入口；这里把未读与已读
/// 的提醒都列出来，点条目可看完整详情，并可手动刷新（重新拉取考试与成绩）。
Future<void> showExamScoreNoticePanel(
  BuildContext context, {
  required List<ExamScoreCarouselItem> unread,
  required List<ExamScoreCarouselItem> reviewed,
  required Future<void> Function() onRefresh,
  required void Function(ExamScoreCarouselItem item) onOpenItem,
  bool carouselDismissed = false,
  VoidCallback? onShowCarousel,
}) async {
  await showAppDialogBuilder<void>(
    context: context,
    builder: (dialogContext) => _NoticePanelDialog(
      unread: unread,
      reviewed: reviewed,
      onRefresh: onRefresh,
      onOpenItem: onOpenItem,
      carouselDismissed: carouselDismissed,
      onShowCarousel: onShowCarousel,
    ),
  );
}

class _NoticePanelDialog extends StatefulWidget {
  const _NoticePanelDialog({
    required this.unread,
    required this.reviewed,
    required this.onRefresh,
    required this.onOpenItem,
    required this.carouselDismissed,
    required this.onShowCarousel,
  });

  final List<ExamScoreCarouselItem> unread;
  final List<ExamScoreCarouselItem> reviewed;
  final Future<void> Function() onRefresh;
  final void Function(ExamScoreCarouselItem item) onOpenItem;
  final bool carouselDismissed;
  final VoidCallback? onShowCarousel;

  @override
  State<_NoticePanelDialog> createState() => _NoticePanelDialogState();
}

class _NoticePanelDialogState extends State<_NoticePanelDialog> {
  bool _busy = false;

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final hasAny = widget.unread.isNotEmpty || widget.reviewed.isNotEmpty;
    return AppDialog(
      title: '考试与成绩提醒',
      icon: Icons.notifications_active_outlined,
      actions: [
        if (widget.onShowCarousel != null)
          AppDialogAction(
            label: '显示提醒条',
            onPressed: () {
              widget.onShowCarousel!();
              Navigator.of(context).pop();
            },
          ),
        AppDialogAction(
          label: _busy ? '刷新中…' : '刷新',
          onPressed: _busy ? null : _refresh,
        ),
        AppDialogAction(
          label: '关闭',
          variant: AppDialogActionVariant.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: !hasAny
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    '暂无考试通知或成绩提醒',
                    style: TextStyle(fontSize: 13.5, color: secondary),
                  ),
                ),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.unread.isNotEmpty) ...[
                      Text(
                        '未读',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final item in widget.unread)
                        _NoticeRow(
                          item: item,
                          visited: false,
                          onTap: () => _open(item),
                        ),
                    ],
                    if (widget.reviewed.isNotEmpty) ...[
                      if (widget.unread.isNotEmpty) const SizedBox(height: 10),
                      Text(
                        '已读',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: secondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final item in widget.reviewed)
                        _NoticeRow(
                          item: item,
                          visited: true,
                          onTap: () => _open(item),
                        ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      '点条目查看完整内容',
                      style: TextStyle(fontSize: 11.5, color: secondary),
                    ),
                    Text('', style: TextStyle(color: primary)),
                  ],
                ),
              ),
      ),
    );
  }

  void _open(ExamScoreCarouselItem item) {
    Navigator.of(context).pop();
    widget.onOpenItem(item);
  }
}

class _NoticeRow extends StatelessWidget {
  const _NoticeRow({
    required this.item,
    required this.visited,
    required this.onTap,
  });

  final ExamScoreCarouselItem item;
  final bool visited;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final dim = visited ? secondary.withValues(alpha: 0.6) : null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          children: [
            Icon(
              item.isExam ? Icons.event_note_rounded : Icons.school_rounded,
              size: 18,
              color: dim ?? accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.typeLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: dim ?? accent,
                    ),
                  ),
                  Text(
                    item.courseName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: dim ?? primary,
                    ),
                  ),
                  if (item.hasDetail)
                    Text(
                      item.detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: visited ? dim : secondary,
                      ),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: dim ?? accent),
          ],
        ),
      ),
    );
  }
}
