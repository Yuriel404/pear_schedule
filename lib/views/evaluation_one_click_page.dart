import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_page_route.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';
import '../viewmodels/evaluation_view_model.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/evaluation_batch_progress_overlay.dart';
import '../widgets/evaluation_tier_buttons.dart';
import 'evaluation_detail_page.dart';
import 'evaluation_save_result_page.dart';

/// 一键评教：选择范围与档位，然后批量保存到教务。
class EvaluationOneClickPage extends StatefulWidget {
  const EvaluationOneClickPage({
    super.key,
    this.initialCategoryLabel,
    this.initialTier,
  });

  final String? initialCategoryLabel;
  final EvaluationTier? initialTier;

  @override
  State<EvaluationOneClickPage> createState() => _EvaluationOneClickPageState();
}

class _EvaluationOneClickPageState extends State<EvaluationOneClickPage> {
  late final EvaluationViewModel viewModel = AppScope.of(context).evaluation;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initialize());
    });
  }

  Future<void> _initialize() async {
    await viewModel.load();
    if (!mounted) return;
    if (viewModel.loadError != null &&
        viewModel.tasksForCategory(null).isEmpty) {
      setState(() => _ready = true);
      return;
    }
    await viewModel.beginBatchSelection(
      categoryLabel: widget.initialCategoryLabel,
      initialTier: widget.initialTier,
    );
    if (!mounted) return;
    setState(() => _ready = true);
  }

  Future<void> _applyTier(String? categoryLabel, EvaluationTier tier) async {
    final overwrite = viewModel.customDraftCountInScope(categoryLabel);
    if (overwrite > 0) {
      final confirmed = await showAppDialog<bool>(
        context: context,
        title: '覆盖自定义',
        content: Text('覆盖自定义 $overwrite 门'),
        actions: [
          AppDialogAction(
            label: '取消',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          AppDialogAction(
            label: '覆盖',
            variant: AppDialogActionVariant.destructive,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
      if (confirmed != true || !mounted) return;
    }
    viewModel.setBatchTierForScope(categoryLabel, tier);
  }

  Future<void> _openCustom(EvaluationTask task) async {
    await Navigator.of(context).push<bool>(
      appPageRoute<bool>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/detail'),
        builder: (_) => EvaluationDetailPage(task: task),
      ),
    );
    if (mounted) viewModel.discardActive();
  }

  Future<void> _save() async {
    if (!viewModel.canSaveSelectedBatch || viewModel.isBatchRunning) return;
    await viewModel.saveSelectedBatch();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      appPageRoute<void>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/save-result'),
        builder: (_) => const EvaluationSaveResultPage(),
      ),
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
            title: const Text('一键评教', style: AppType.pageTitle),
            backgroundColor: Colors.transparent,
          ),
          body: Stack(
            children: [
              ListenableBuilder(
                listenable: viewModel,
                builder: (context, _) {
                  if (!_ready) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (viewModel.loadError != null &&
                      viewModel.tasksForCategory(null).isEmpty) {
                    return AppEmptyState(
                      icon: Icons.cloud_off_rounded,
                      title: '加载失败',
                      message: viewModel.loadError,
                      actions: [
                        FilledButton(
                          onPressed: () => unawaited(_initialize()),
                          child: const Text('重试'),
                        ),
                      ],
                    );
                  }
                  final eligible = viewModel.evaluableTasksForCategory(null);
                  if (eligible.isEmpty) {
                    return const AppEmptyState(
                      icon: Icons.rate_review_outlined,
                      title: '暂无评价任务',
                    );
                  }
                  final visibleCategories = [
                    for (final category in viewModel.categories)
                      if (viewModel
                          .evaluableTasksForCategory(category.label)
                          .isNotEmpty)
                        category,
                  ];
                  return Column(
                    children: [
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            _SelectAllCard(
                              viewModel: viewModel,
                              onTierSelected: (tier) =>
                                  unawaited(_applyTier(null, tier)),
                            ),
                            if (visibleCategories.isNotEmpty) ...[
                              const SizedBox(height: 18),
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 4,
                                  bottom: 8,
                                ),
                                child: Text(
                                  '评价分类',
                                  style: AppType.secondary.copyWith(
                                    color: AppColors.textSecondary(context),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ] else
                              const SizedBox(height: 12),
                            for (final category in visibleCategories)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: _SelectionCategorySection(
                                  key: ValueKey(
                                    'evaluation_one_category_${category.label}',
                                  ),
                                  viewModel: viewModel,
                                  category: category,
                                  initiallyExpanded:
                                      widget.initialCategoryLabel ==
                                      category.label,
                                  onTierSelected: (tier) => unawaited(
                                    _applyTier(category.label, tier),
                                  ),
                                  onCustom: (task) =>
                                      unawaited(_openCustom(task)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      _SaveBar(
                        viewModel: viewModel,
                        onSave: () => unawaited(_save()),
                      ),
                    ],
                  );
                },
              ),
              const EvaluationBatchProgressOverlay(),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectAllCard extends StatelessWidget {
  const _SelectAllCard({required this.viewModel, required this.onTierSelected});

  final EvaluationViewModel viewModel;
  final ValueChanged<EvaluationTier> onTierSelected;

  @override
  Widget build(BuildContext context) {
    final eligible = viewModel.evaluableTasksForCategory(null);
    final allSelected = viewModel.allBatchScopeSelected(null);
    final someSelected = viewModel.someBatchScopeSelected(null);
    final selectedCount = viewModel.selectedBatchCountForScope(null);
    final uniform = viewModel.uniformBatchTierForScope(null);
    final mixed = viewModel.batchScopeTierIsMixed(null);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          scheme.primary.withValues(alpha: 0.08),
          AppColors.card(context),
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Color.alphaBlend(
            scheme.primary.withValues(alpha: 0.28),
            AppColors.divider(context),
          ),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Checkbox(
                tristate: true,
                value: allSelected ? true : (someSelected ? null : false),
                onChanged: (_) => viewModel.selectBatchAll(!allSelected),
              ),
              Expanded(
                child: Text(
                  '全部课程',
                  style: AppType.section.copyWith(
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              Text(
                '${eligible.length} 门',
                style: AppType.secondary.copyWith(
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
          if (someSelected) ...[
            if (mixed || uniform == EvaluationTier.custom) ...[
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _TierStateLabel(
                  text: uniform == EvaluationTier.custom ? '自定义' : '混合',
                ),
              ),
            ],
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: EvaluationTierButtons(
                keyPrefix: 'evaluation_one_all',
                selectedTier: uniform,
                enabled: selectedCount > 0 && !viewModel.isBatchRunning,
                onSelected: onTierSelected,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SelectionCategorySection extends StatefulWidget {
  const _SelectionCategorySection({
    super.key,
    required this.viewModel,
    required this.category,
    required this.initiallyExpanded,
    required this.onTierSelected,
    required this.onCustom,
  });

  final EvaluationViewModel viewModel;
  final EvaluationCategory category;
  final bool initiallyExpanded;
  final ValueChanged<EvaluationTier> onTierSelected;
  final ValueChanged<EvaluationTask> onCustom;

  @override
  State<_SelectionCategorySection> createState() =>
      _SelectionCategorySectionState();
}

class _SelectionCategorySectionState extends State<_SelectionCategorySection> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final category = widget.category;
    final tasks = viewModel.evaluableTasksForCategory(category.label);
    final allSelected = viewModel.allBatchScopeSelected(category.label);
    final someSelected = viewModel.someBatchScopeSelected(category.label);
    final selectedCount = viewModel.selectedBatchCountForScope(category.label);
    final uniform = viewModel.uniformBatchTierForScope(category.label);
    final mixed = viewModel.batchScopeTierIsMixed(category.label);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Row(
            children: [
              Checkbox(
                tristate: true,
                value: allSelected ? true : (someSelected ? null : false),
                onChanged: (_) =>
                    viewModel.selectBatchCategory(category.label, !allSelected),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.label,
                      style: AppType.section.copyWith(
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tasks.length} 门',
                      style: AppType.caption.copyWith(
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: _expanded ? '收起' : '展开',
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                ),
              ),
            ],
          ),
          if (someSelected)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (mixed || uniform == EvaluationTier.custom) ...[
                    _TierStateLabel(
                      text: uniform == EvaluationTier.custom ? '自定义' : '混合',
                    ),
                    const SizedBox(height: 8),
                  ],
                  EvaluationTierButtons(
                    keyPrefix: 'evaluation_one_${category.label}',
                    selectedTier: uniform,
                    enabled: selectedCount > 0 && !viewModel.isBatchRunning,
                    onSelected: widget.onTierSelected,
                  ),
                ],
              ),
            ),
          if (_expanded) ...[
            Divider(height: 1, color: AppColors.divider(context)),
            for (var i = 0; i < tasks.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 16,
                  color: AppColors.divider(context),
                ),
              _SelectionCourseTile(
                viewModel: viewModel,
                task: tasks[i],
                onCustom: () => widget.onCustom(tasks[i]),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SelectionCourseTile extends StatelessWidget {
  const _SelectionCourseTile({
    required this.viewModel,
    required this.task,
    required this.onCustom,
  });

  final EvaluationViewModel viewModel;
  final EvaluationTask task;
  final VoidCallback onCustom;

  @override
  Widget build(BuildContext context) {
    final selected = viewModel.isBatchTaskSelected(task.id);
    final tier = viewModel.batchTierForTask(task.id);
    final score = viewModel.scoreForTask(task);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: selected,
                onChanged: (value) =>
                    viewModel.selectBatchTask(task.id, value ?? false),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.bodyDense.copyWith(
                        color: AppColors.textPrimary(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (task.teacherName.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        task.teacherName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption.copyWith(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (score != null) ...[
                const SizedBox(width: 8),
                Text(
                  '${formatEvaluationScore(score)} 分',
                  style: AppType.number.copyWith(
                    fontSize: 13,
                    color: AppColors.accentDeep(context),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 34),
            child: Row(
              children: [
                Expanded(
                  child: EvaluationTierButtons(
                    keyPrefix: 'evaluation_one_task_${task.id}',
                    selectedTier: tier,
                    enabled: !viewModel.isBatchRunning,
                    onSelected: (value) =>
                        viewModel.setBatchTierForTask(task.id, value),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: viewModel.isBatchRunning ? null : onCustom,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: tier == EvaluationTier.custom
                        ? Theme.of(context).colorScheme.primary
                        : AppColors.accentDeep(context),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('自定义'),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 18),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TierStateLabel extends StatelessWidget {
  const _TierStateLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: AppType.caption.copyWith(
          color: AppColors.textSecondary(context),
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.viewModel, required this.onSave});

  final EvaluationViewModel viewModel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final missing = viewModel.selectedBatchMissingTierCount;
    final selected = viewModel.selectedBatchCount;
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '已选 $selected 门',
                      style: AppType.bodyDense.copyWith(
                        color: AppColors.textPrimary(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (selected > 0 && missing > 0)
                    Text(
                      '待选档位 $missing 门',
                      style: AppType.caption.copyWith(
                        color: AppColors.warning(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed:
                    viewModel.canSaveSelectedBatch && !viewModel.isBatchRunning
                    ? onSave
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text('保存到教务 $selected 门'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
