import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_page_route.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';
import '../viewmodels/evaluation_view_model.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/evaluation_batch_progress_overlay.dart';
import '../widgets/evaluation_category_accordion.dart';
import 'evaluation_detail_page.dart';

/// 提交后重新核对教务列表的结果页。
class EvaluationSubmitResultPage extends StatefulWidget {
  const EvaluationSubmitResultPage({super.key});

  @override
  State<EvaluationSubmitResultPage> createState() =>
      _EvaluationSubmitResultPageState();
}

class _EvaluationSubmitResultPageState
    extends State<EvaluationSubmitResultPage> {
  late final EvaluationViewModel viewModel = AppScope.of(context).evaluation;
  String? _expandedCategory;
  bool _didInitExpansion = false;

  Future<void> _retryFailed() async {
    if (viewModel.isBatchRunning) return;
    await viewModel.retryFailedSubmits();
  }

  Future<void> _openDetail(String taskId) async {
    EvaluationTask? task;
    for (final candidate in viewModel.tasksForCategory(null)) {
      if (candidate.id == taskId) {
        task = candidate;
        break;
      }
    }
    if (task == null) return;
    await Navigator.of(context).push<bool>(
      appPageRoute<bool>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/detail'),
        builder: (_) => EvaluationDetailPage(task: task!),
      ),
    );
    if (mounted) viewModel.discardActive();
  }

  void _ensureInitialExpansion(List<String> categories) {
    if (_didInitExpansion || categories.isEmpty) return;
    _didInitExpansion = true;
    if (categories.length == 1) {
      _expandedCategory = categories.first;
      return;
    }
    for (final category in categories) {
      final hasFailure = viewModel.batchSubmitResults.any(
        (item) =>
            item.categoryLabel == category &&
            item.status != EvaluationBatchResultStatus.verified,
      );
      if (hasFailure) {
        _expandedCategory = category;
        return;
      }
    }
  }

  void _toggleCategory(String label) {
    setState(() {
      _expandedCategory = _expandedCategory == label ? null : label;
    });
  }

  void _returnToOverview() {
    Navigator.of(context).popUntil(
      (route) => route.settings.name == '/evaluation' || route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => PopScope(
        canPop: !viewModel.isBatchRunning,
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 48,
            title: const Text('提交结果', style: AppType.pageTitle),
            backgroundColor: Colors.transparent,
          ),
          body: Stack(
            children: [
              ListenableBuilder(
                listenable: viewModel,
                builder: (context, _) => _buildBody(context),
              ),
              const EvaluationBatchProgressOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final results = viewModel.batchSubmitResults;
    if (results.isEmpty) {
      return const AppEmptyState(icon: Icons.task_alt_rounded, title: '暂无提交结果');
    }
    final verified = results
        .where((item) => item.status == EvaluationBatchResultStatus.verified)
        .length;
    final failed = results.length - verified;
    final categories = <String>[];
    for (final category in viewModel.categories) {
      if (results.any((item) => item.categoryLabel == category.label)) {
        categories.add(category.label);
      }
    }
    for (final item in results) {
      if (!categories.contains(item.categoryLabel)) {
        categories.add(item.categoryLabel);
      }
    }
    _ensureInitialExpansion(categories);
    final expandedCategory = categories.contains(_expandedCategory)
        ? _expandedCategory
        : null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _SubmitPill(
                    label: '已完成 $verified 门',
                    color: AppColors.success(context),
                  ),
                  if (failed > 0)
                    _SubmitPill(
                      label: '未生效 $failed 门',
                      color: AppColors.danger(context),
                    ),
                ],
              ),
              if (categories.length > 1) ...[
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    '评价分类',
                    style: AppType.secondary.copyWith(
                      color: AppColors.textSecondary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ] else
                const SizedBox(height: 12),
              for (final category in categories)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SubmitCategoryCard(
                    key: ValueKey('evaluation_submit_card_$category'),
                    toggleKey: ValueKey('evaluation_submit_category_$category'),
                    label: category,
                    results: [
                      for (final item in results)
                        if (item.categoryLabel == category) item,
                    ],
                    expanded: expandedCategory == category,
                    onToggle: () => _toggleCategory(category),
                    onOpenDetail: (taskId) => unawaited(_openDetail(taskId)),
                  ),
                ),
            ],
          ),
        ),
        _SubmitFooter(
          failedCount: failed,
          running: viewModel.isBatchRunning,
          onRetry: () => unawaited(_retryFailed()),
          onReturn: _returnToOverview,
        ),
      ],
    );
  }
}

class _SubmitCategoryCard extends StatelessWidget {
  const _SubmitCategoryCard({
    super.key,
    required this.toggleKey,
    required this.label,
    required this.results,
    required this.expanded,
    required this.onToggle,
    required this.onOpenDetail,
  });

  final Key toggleKey;
  final String label;
  final List<EvaluationBatchResultItem> results;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final verified = results
        .where((item) => item.status == EvaluationBatchResultStatus.verified)
        .toList();
    final failed = results.length - verified.length;
    final scores = [
      for (final item in verified)
        if (item.score != null) item.score!,
    ];
    String? range;
    if (scores.isNotEmpty) {
      scores.sort();
      range = scores.first == scores.last
          ? '${formatEvaluationScore(scores.first)} 分'
          : '${formatEvaluationScore(scores.first)} - ${formatEvaluationScore(scores.last)} 分';
    }
    return EvaluationCategoryAccordion(
      toggleKey: toggleKey,
      label: label,
      expanded: expanded,
      onToggle: onToggle,
      scoreRange: range,
      stats: [
        if (verified.isNotEmpty)
          Text(
            '已完成 ${verified.length} 门',
            style: AppType.caption.copyWith(
              color: AppColors.success(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        if (failed > 0)
          Text(
            '未生效 $failed 门',
            style: AppType.caption.copyWith(
              color: AppColors.danger(context),
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
      children: [
        for (final item in results)
          _SubmitResultRow(item: item, onTap: () => onOpenDetail(item.taskId)),
      ],
    );
  }
}

class _SubmitResultRow extends StatelessWidget {
  const _SubmitResultRow({required this.item, required this.onTap});

  final EvaluationBatchResultItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final verified = item.status == EvaluationBatchResultStatus.verified;
    final label = switch (item.status) {
      EvaluationBatchResultStatus.verified => '已完成',
      EvaluationBatchResultStatus.unverified => '未生效',
      EvaluationBatchResultStatus.submitFailed => '提交失败',
      _ => '未生效',
    };
    final color = verified
        ? AppColors.success(context)
        : AppColors.danger(context);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider(context)),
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
                          item.title,
                          style: AppType.bodyDense.copyWith(
                            color: AppColors.textPrimary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (item.teacherName.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            item.teacherName,
                            style: AppType.caption.copyWith(
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _SubmitPill(label: label, color: color),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _SubmitTierPill(tier: item.tier),
                  if (item.score != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${formatEvaluationScore(item.score!)} 分',
                      style: AppType.number.copyWith(
                        fontSize: 14,
                        color: AppColors.accentDeep(context),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    verified ? '查看' : '自定义',
                    style: AppType.caption.copyWith(
                      color: AppColors.accentDeep(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary(context),
                  ),
                ],
              ),
              if (!verified && item.message != null) ...[
                const SizedBox(height: 6),
                Text(
                  item.message!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.caption.copyWith(
                    color: AppColors.danger(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SubmitFooter extends StatelessWidget {
  const _SubmitFooter({
    required this.failedCount,
    required this.running,
    required this.onRetry,
    required this.onReturn,
  });

  final int failedCount;
  final bool running;
  final VoidCallback onRetry;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        border: Border(top: BorderSide(color: AppColors.divider(context))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (failedCount > 0) ...[
                OutlinedButton(
                  onPressed: running ? null : onRetry,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text('重试未生效 $failedCount 门'),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: running ? null : onReturn,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('返回总评价'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubmitPill extends StatelessWidget {
  const _SubmitPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: AppType.caption.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}

class _SubmitTierPill extends StatelessWidget {
  const _SubmitTierPill({required this.tier});

  final EvaluationTier tier;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
    );
  }
}
