import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';
import '../viewmodels/evaluation_view_model.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_toast.dart';
import '../widgets/evaluation_question_tile.dart';
import '../widgets/evaluation_status_badge.dart';
import '../widgets/evaluation_tier_buttons.dart';

/// 单个评教任务的评价内容页。
///
/// 顶部课程信息与总分固定，题目区滚动，底部固定保存 / 提交；已评任务强制只读。
class EvaluationDetailPage extends StatefulWidget {
  const EvaluationDetailPage({super.key, required this.task, this.initialTier});

  final EvaluationTask task;
  final EvaluationTier? initialTier;

  @override
  State<EvaluationDetailPage> createState() => _EvaluationDetailPageState();
}

class _EvaluationDetailPageState extends State<EvaluationDetailPage> {
  late final EvaluationViewModel viewModel = AppScope.of(context).evaluation;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tier = widget.initialTier;
      if (tier != null &&
          tier != EvaluationTier.custom &&
          widget.task.status != EvaluationStatus.submitted) {
        unawaited(_openWithTier(tier));
      } else {
        unawaited(viewModel.openForDetail(widget.task));
      }
    });
  }

  Future<void> _openWithTier(EvaluationTier tier) async {
    final opened = await viewModel.openForTier(widget.task, tier);
    if (!opened && mounted) {
      await viewModel.openForDetail(widget.task);
    }
  }

  Future<void> _save() async {
    final error = await viewModel.saveActive();
    if (!mounted) return;
    if (error != null) {
      AppToast.show(
        context,
        error,
        error: true,
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> _submit() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: '提交评价',
      content: const Text('提交后锁定'),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '提交',
          variant: AppDialogActionVariant.primary,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    final error = await viewModel.submitActive();
    if (!mounted) return;
    if (error != null) {
      AppToast.show(
        context,
        error,
        error: true,
        duration: const Duration(seconds: 4),
      );
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final task = viewModel.activeTask;
        final title = task?.categoryLabel ?? widget.task.categoryLabel;
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 48,
            title: Text(title, style: AppType.pageTitle),
            backgroundColor: Colors.transparent,
          ),
          body: AppPageBody(
            maxWidth: 820,
            child: SafeArea(top: false, child: _buildBody(context, task)),
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, EvaluationTask? task) {
    if (viewModel.formError != null && viewModel.activeForm == null) {
      return Center(
        child: AppEmptyState(
          icon: Icons.rate_review_outlined,
          title: '加载失败',
          message: viewModel.formError,
          actions: [
            FilledButton(
              onPressed: () => unawaited(viewModel.retryActiveForm()),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    final form = viewModel.activeForm;
    if (task == null || form == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      style: AppType.section.copyWith(
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    if (task.teacherName.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        task.teacherName,
                        style: AppType.secondary.copyWith(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              EvaluationStatusBadge(status: task.status),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _ScoreBar(
            score: viewModel.totalScore,
            maxScore: viewModel.maxScore,
            answered: viewModel.answeredCount,
            total: viewModel.questionCount,
          ),
        ),
        if (!viewModel.isActiveSubmitted)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: EvaluationTierButtons(
              keyPrefix: 'evaluation_detail_${task.id}',
              selectedTier: viewModel.selectedTier,
              enabled: !viewModel.isBusy,
              onSelected: (tier) => unawaited(
                viewModel.openForTier(task, tier),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: form.questions.length,
            itemBuilder: (context, index) {
              final question = form.questions[index];
              return EvaluationQuestionTile(
                key: ValueKey('evaluation_question_${question.key}'),
                index: index,
                question: question,
                selectedValue: viewModel.answers[question.key],
                readOnly: viewModel.isActiveSubmitted || viewModel.isBusy,
                onSelected: (value) {
                  viewModel.updateAnswer(question.key, value);
                },
              );
            },
          ),
        ),
        if (!viewModel.isActiveSubmitted)
          _BottomActions(
            validationMessage: viewModel.validationMessage,
            enabled: viewModel.canSaveOrSubmit,
            isSaving: viewModel.isSaving,
            isSubmitting: viewModel.isSubmitting,
            onSave: _save,
            onSubmit: _submit,
          ),
      ],
    );
  }
}

class _ScoreBar extends StatelessWidget {
  const _ScoreBar({
    required this.score,
    required this.maxScore,
    required this.answered,
    required this.total,
  });

  final double score;
  final double maxScore;
  final int answered;
  final int total;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '评价总分',
                  style: AppType.caption.copyWith(color: textSecondary),
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      formatEvaluationScore(score),
                      style: AppType.number.copyWith(
                        fontSize: 28,
                        color: AppColors.accentDeep(context),
                        height: 1.1,
                      ),
                    ),
                    Text(
                      ' / ${formatEvaluationScore(maxScore)}',
                      style: AppType.secondary.copyWith(color: textSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Text(
            '已选 $answered / $total',
            style: AppType.secondary.copyWith(color: textSecondary),
          ),
        ],
      ),
    );
  }
}

class _BottomActions extends StatelessWidget {
  const _BottomActions({
    required this.validationMessage,
    required this.enabled,
    required this.isSaving,
    required this.isSubmitting,
    required this.onSave,
    required this.onSubmit,
  });

  final String? validationMessage;
  final bool enabled;
  final bool isSaving;
  final bool isSubmitting;
  final VoidCallback onSave;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        border: Border(top: BorderSide(color: AppColors.divider(context))),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (validationMessage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  validationMessage!,
                  textAlign: TextAlign.center,
                  style: AppType.caption.copyWith(
                    color: AppColors.danger(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: enabled && !isSaving && !isSubmitting
                        ? onSave
                        : null,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: buttonShape,
                    ),
                    child: isSaving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.primary,
                            ),
                          )
                        : const Text('保存'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: enabled && !isSaving && !isSubmitting
                        ? onSubmit
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: buttonShape,
                    ),
                    child: isSubmitting
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : const Text('提交'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
