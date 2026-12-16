import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../data/exam_score_disclaimer.dart';
import '../viewmodels/exams_view_model.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/course_code_link.dart';
import '../models/exam_entry.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/data_disclaimer_gate.dart';
import '../widgets/exam_editor_dialog.dart';
import '../widgets/list_skeleton.dart';

class ExamsPage extends StatefulWidget {
  const ExamsPage({super.key});
  @override
  State<ExamsPage> createState() => _ExamsPageState();
}

class _ExamsPageState extends State<ExamsPage> {
  late final ExamsViewModel viewModel = AppScope.of(context).exams;

  /// 「考试信息」免责声明是否已不再提示。
  static const _disclaimerKey = 'exams_disclaimer_accepted_v1';

  @override
  void initState() {
    super.initState();
    // 首帧之后再推路由：initState 期间 Navigator 还没就绪。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        maybeShowDataDisclaimer(
          context,
          storageKey: _disclaimerKey,
          title: examsDisclaimerTitle,
          content: examsDisclaimerText,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final now = DateTime.now();
        final exams = viewModel.sortedExamsAt(now);
        final hasCachedExams = !viewModel.isLoggedIn && viewModel.hasExamsCache;

        return Scaffold(
          appBar: AppBar(
            title: Text(hasCachedExams ? '考试安排（缓存）' : '考试安排'),
            backgroundColor: Colors.transparent,
          ),
          body: AppPageBody(
            maxWidth: 820,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                16 + bottomSafePadding(context),
              ),
              child: _buildBody(context, exams: exams, now: now),
            ),
          ),
          // 自建考试不依赖教务登录：没连教务也能记补考、竞赛。
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add_rounded),
            label: const Text('新增考试'),
          ),
        );
      },
    );
  }

  Future<void> _openEditor([ExamEntry? initial]) async {
    final result = await ExamEditorDialog.show(context, initial: initial);
    if (result == null) return;
    await viewModel.saveCustomExam(result);
  }

  Future<void> _confirmDelete(ExamEntry exam) async {
    final ok = await showAppDialog<bool>(
      context: context,
      icon: Icons.delete_outline_rounded,
      iconColor: Theme.of(context).colorScheme.error,
      title: '删除这场考试？',
      content: Text('「${exam.title}」只会从你的本机删除，不影响教务数据。'),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '删除',
          variant: AppDialogActionVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (ok == true) {
      await viewModel.deleteCustomExam(exam.id);
    }
  }

  Widget _buildBody(
    BuildContext context, {
    required List<ExamEntry> exams,
    required DateTime now,
  }) {
    if (!viewModel.isLoggedIn && exams.isEmpty) {
      return const AppEmptyState(
        icon: Icons.fact_check_outlined,
        title: '尚未登录',
        message: '先在个人页连接教务系统，再进入考试安排。',
      );
    }

    if (viewModel.isLoading && exams.isEmpty) {
      return const ListSkeleton(itemCount: 4);
    }

    if (exams.isEmpty) {
      return AppEmptyState(
        icon: Icons.fact_check_outlined,
        title: '暂无考试安排',
        message: '${viewModel.semesterName ?? '当前学期'} 暂时没有可展示的考试记录。',
      );
    }

    return ListView(
      // 底部多留一截：右下角的「新增考试」是悬浮按钮，不留白时最后一张卡
      // 会被它压住——用户能滚动，但滚到底也看不全，等于永远少一条。
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        if (!viewModel.isLoggedIn)
          Container(
            margin: const EdgeInsets.only(bottom: 18),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '当前展示的为本地缓存考试安排',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(AppRadius.card),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow(context),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.fact_check_outlined,
                  color: AppColors.accentDeep(context),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      viewModel.semesterName ?? '当前学期',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '共 ${exams.length} 场考试',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        for (final exam in exams)
          Padding(
            // 间距要压过卡片阴影（下移 10 + 模糊 18）：14 时阴影会盖到下一张
            // 卡片顶边，看起来像两张卡叠在一起。
            padding: const EdgeInsets.only(bottom: 20),
            child: _ExamCard(
              exam: exam,
              isPast: exam.isPast(now),
              onEdit: exam.isCustom ? () => _openEditor(exam) : null,
              onDelete: exam.isCustom ? () => _confirmDelete(exam) : null,
            ),
          ),
      ],
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({
    required this.exam,
    this.isPast = false,
    this.onEdit,
    this.onDelete,
  });

  final ExamEntry exam;

  /// 已经考完的历史考试：标题改用次要色并划线，保持可读但降低视觉权重。
  final bool isPast;

  /// 只有自建考试才给编辑/删除；教务来的改不了也删不掉。
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final titleColor = isPast
        ? AppColors.textSecondary(context)
        : AppColors.textPrimary(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exam.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                        decoration: isPast ? TextDecoration.lineThrough : null,
                        decorationColor: titleColor,
                      ),
                    ),
                    if (exam.courseCode.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      CourseCodeLink(
                        courseCode: exam.courseCode,
                        courseName: exam.title,
                        color: isPast ? titleColor : null,
                      ),
                    ],
                  ],
                ),
              ),
              if (onEdit != null || onDelete != null)
                PopupMenuButton<String>(
                  tooltip: '更多',
                  onSelected: (v) {
                    if (v == 'edit') onEdit?.call();
                    if (v == 'delete') onDelete?.call();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑')),
                    PopupMenuItem(value: 'delete', child: Text('删除')),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),
          // 时间、地点、座位一律走 Wrap 换行：之前座位号挤在标题行末尾，
          // 标题稍长就会被压成一条缝，窄屏上还会和「更多」按钮贴在一起。
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (exam.displayExamTime.isNotEmpty)
                _ExamChip(
                  icon: Icons.schedule_rounded,
                  label: exam.displayExamTime,
                  muted: isPast,
                ),
              if (exam.displayExamRoom.isNotEmpty)
                _ExamChip(
                  icon: Icons.location_on_outlined,
                  label: exam.displayExamRoom,
                  muted: isPast,
                ),
              if (exam.displaySeatNumber.isNotEmpty)
                _ExamChip(
                  icon: Icons.event_seat_outlined,
                  label: '座位 ${exam.displaySeatNumber}',
                  muted: isPast,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExamChip extends StatelessWidget {
  const _ExamChip({
    required this.icon,
    required this.label,
    this.muted = false,
  });

  final IconData icon;
  final String label;

  /// 已结束的考试：图标同步改用次要色，和标题的弱化保持一致。
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 16,
            color: muted
                ? AppColors.textSecondary(context)
                : AppColors.accentDeep(context),
          ),
          const SizedBox(width: 6),
          // 教务的时间/地点偶尔会很长：给一个省略号上限，避免芯片把整行
          // 撑出屏幕（Wrap 只换行，不负责收窄单个子项）。
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
