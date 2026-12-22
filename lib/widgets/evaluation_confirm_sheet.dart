import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_page_route.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/motion_spec.dart';
import '../models/evaluation.dart';
import '../viewmodels/evaluation_view_model.dart';
import '../views/evaluation_detail_page.dart';
import 'app_dialog.dart';
import 'app_toast.dart';
import 'evaluation_status_badge.dart';

/// 高 / 中 / 低预填后的“评价确认”底部弹层。
Future<void> showEvaluationConfirmSheet({required BuildContext context}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: AppColors.card(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: AnimationStyle(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 240),
      reverseDuration: reduceMotion ? Duration.zero : MotionSpec.short,
    ),
    builder: (_) => const EvaluationConfirmSheet(),
  );
}

class EvaluationConfirmSheet extends StatelessWidget {
  const EvaluationConfirmSheet({super.key});

  Future<void> _save(BuildContext context) async {
    final viewModel = AppScope.of(context).evaluation;
    final error = await viewModel.saveActive();
    if (!context.mounted) return;
    if (error != null) {
      if (!context.mounted) return;
      AppToast.show(
        context,
        error,
        error: true,
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> _submit(BuildContext context) async {
    final viewModel = AppScope.of(context).evaluation;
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
    if (confirmed != true || !context.mounted) return;
    final error = await viewModel.submitActive();
    if (!context.mounted) return;
    if (error != null) {
      AppToast.show(
        context,
        error,
        error: true,
        duration: const Duration(seconds: 4),
      );
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _openDetail(BuildContext context, EvaluationTask task) async {
    final submitted = await Navigator.of(context).push<bool>(
      appPageRoute<bool>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/detail'),
        builder: (_) => EvaluationDetailPage(task: task),
      ),
    );
    if (submitted == true && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).evaluation,
      builder: (context, _) {
        final viewModel = AppScope.of(context).evaluation;
        final task = viewModel.activeTask;
        final form = viewModel.activeForm;
        final busy = viewModel.isBusy;
        final scheme = Theme.of(context).colorScheme;
        return PopScope(
          canPop: !busy,
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.9,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.divider(context),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '评价确认',
                            style: AppType.section.copyWith(
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: busy
                              ? null
                              : () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  if (task == null || form == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: CircularProgressIndicator(),
                    )
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accentTint(context),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                task.categoryLabel,
                                style: AppType.caption.copyWith(
                                  color: AppColors.accentDeep(context),
                                  fontWeight: FontWeight.w600,
                                  height: 1.1,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    task.title,
                                    style: AppType.section.copyWith(
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                EvaluationStatusBadge(status: task.status),
                              ],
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
                            const SizedBox(height: 16),
                            _ScorePanel(viewModel: viewModel),
                            const SizedBox(height: 2),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _openDetail(context, task),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                foregroundColor: AppColors.accentDeep(context),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('查看全部内容'),
                                  SizedBox(width: 2),
                                  Icon(Icons.chevron_right_rounded, size: 18),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: viewModel.canSaveOrSubmit && !busy
                                ? () => _save(context)
                                : null,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: viewModel.isSaving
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
                            onPressed: viewModel.canSaveOrSubmit && !busy
                                ? () => _submit(context)
                                : null,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: viewModel.isSubmitting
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
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScorePanel extends StatelessWidget {
  const _ScorePanel({required this.viewModel});

  final EvaluationViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    final tier = viewModel.selectedTier;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '评价总分',
                style: AppType.secondary.copyWith(color: textSecondary),
              ),
              if (tier != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentTint(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    tier.label,
                    style: AppType.caption.copyWith(
                      color: AppColors.accentDeep(context),
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                formatEvaluationScore(viewModel.totalScore),
                style: AppType.number.copyWith(
                  fontSize: 52,
                  height: 1.05,
                  color: AppColors.accentDeep(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '/ ${formatEvaluationScore(viewModel.maxScore)}',
                  style: AppType.secondary.copyWith(color: textSecondary),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${viewModel.answeredCount} / ${viewModel.questionCount} 题',
                  style: AppType.secondary.copyWith(color: textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final bucket in viewModel.distribution)
                Text(
                  '${bucket.label} ${bucket.count}',
                  style: AppType.caption.copyWith(color: textSecondary),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
