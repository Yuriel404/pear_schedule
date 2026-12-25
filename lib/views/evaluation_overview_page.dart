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
import '../widgets/app_page_body.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/evaluation_batch_progress_overlay.dart';
import '../widgets/evaluation_category_accordion.dart';
import '../widgets/evaluation_tier_buttons.dart';
import '../widgets/list_skeleton.dart';
import 'evaluation_detail_page.dart';
import 'evaluation_save_result_page.dart';

/// 评教总页面：状态汇总、分类批量操作与唯一课程列表入口。
class EvaluationOverviewPage extends StatefulWidget {
  const EvaluationOverviewPage({super.key});

  @override
  State<EvaluationOverviewPage> createState() => _EvaluationOverviewPageState();
}

class _EvaluationOverviewPageState extends State<EvaluationOverviewPage> {
  late final EvaluationViewModel viewModel = AppScope.of(context).evaluation;
  final Set<String> _expandedCategories = <String>{};
  bool _batchStarted = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await viewModel.load();
    if (!mounted) return;
    if (!_batchStarted && viewModel.evaluableTasksForCategory(null).isNotEmpty) {
      _batchStarted = true;
      await viewModel.beginBatchSelection();
      if (!mounted) return;
      setState(() {});
    }
  }

  Future<void> _refresh() async {
    await viewModel.load(force: true);
    if (!mounted) return;
    _reconcileBatchSelection();
    setState(() {});
  }

  /// 列表刷新后，把已不存在的选择和已变为已评的课程从批量选择里清掉。
  void _reconcileBatchSelection() {
    final eligibleIds = {
      for (final task in viewModel.evaluableTasksForCategory(null)) task.id,
    };
    for (final taskId in viewModel.selectedBatchTaskIds.toList()) {
      if (!eligibleIds.contains(taskId)) {
        viewModel.selectBatchTask(taskId, false);
      }
    }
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

  void _toggleCategory(String label) {
    setState(() {
      if (!_expandedCategories.remove(label)) {
        _expandedCategories.add(label);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: const Text('总评价', style: AppType.pageTitle),
        backgroundColor: Colors.transparent,
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: viewModel.isLoading ? null : () => unawaited(_refresh()),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: AppPageBody(
        maxWidth: 820,
        child: Column(
          children: [
            Expanded(
              child: ListenableBuilder(
                listenable: viewModel,
                builder: (context, _) => _buildBody(context),
              ),
            ),
            _BatchFooter(viewModel: viewModel, onSave: () => unawaited(_save())),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final allTasks = viewModel.tasksForCategory(null);
    if (viewModel.isLoading && allTasks.isEmpty) {
      return const ListSkeleton(itemCount: 4);
    }
    if (viewModel.loadError != null) {
      return AppRefreshView(
        onRefresh: _refresh,
        child: AppEmptyState(
          icon: Icons.cloud_off_rounded,
          title: '加载失败',
          message: viewModel.loadError,
          scrollable: true,
          actions: [
            FilledButton(
              onPressed: () => unawaited(_refresh()),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (allTasks.isEmpty) {
      return AppRefreshView(
        onRefresh: _refresh,
        child: const AppEmptyState(
          icon: Icons.rate_review_outlined,
          title: '暂无评价任务',
          scrollable: true,
        ),
      );
    }

    final visibleCategories = [
      for (final category in viewModel.categories)
        if (viewModel.tasksForCategory(category.label).isNotEmpty) category,
    ];
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: _OverviewSummary(
          tasks: allTasks,
          viewModel: viewModel,
          onTierSelected: (tier) => unawaited(_applyTier(null, tier)),
        ),
      ),
      if (visibleCategories.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
          child: Text(
            '评价分类',
            style: AppType.section.copyWith(
              color: AppColors.textPrimary(context),
            ),
          ),
        ),
      for (final category in visibleCategories)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _SelectableCategoryCard(
            key: ValueKey('evaluation_category_${category.label}'),
            viewModel: viewModel,
            category: category,
            expanded: _expandedCategories.contains(category.label),
            onToggle: () => _toggleCategory(category.label),
            onTierSelected: (tier) => unawaited(
              _applyTier(category.label, tier),
            ),
            onCustom: (task) => unawaited(_openCustom(task)),
          ),
        ),
      SizedBox(height: MediaQuery.viewPaddingOf(context).bottom + 24),
    ];
    return Stack(
      children: [
        AppRefreshView(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: children,
          ),
        ),
        const EvaluationBatchProgressOverlay(),
      ],
    );
  }
}

class _OverviewSummary extends StatelessWidget {
  const _OverviewSummary({
    required this.tasks,
    required this.viewModel,
    required this.onTierSelected,
  });

  final List<EvaluationTask> tasks;
  final EvaluationViewModel viewModel;
  final ValueChanged<EvaluationTier> onTierSelected;

  @override
  Widget build(BuildContext context) {
    final counts = _taskCounts(tasks);
    final eligible = viewModel.evaluableTasksForCategory(null);
    final allSelected = viewModel.allBatchScopeSelected(null);
    final someSelected = viewModel.someBatchScopeSelected(null);
    final selectedCount = viewModel.selectedBatchCountForScope(null);
    final uniform = viewModel.uniformBatchTierForScope(null);
    final mixed = viewModel.batchScopeTierIsMixed(null);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatusCount(
                label: '未评',
                count: counts.pending,
                color: AppColors.textSecondary(context),
              ),
              _StatusCount(
                label: '待提交',
                count: counts.saved,
                color: AppColors.warning(context),
              ),
              _StatusCount(
                label: '已评',
                count: counts.submitted,
                color: AppColors.success(context),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Checkbox(
                tristate: true,
                value: allSelected ? true : (someSelected ? null : false),
                onChanged: eligible.isEmpty
                    ? null
                    : (_) => viewModel.selectBatchAll(!allSelected),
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
                '${tasks.length} 门',
                style: AppType.secondary.copyWith(
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
          if (eligible.isNotEmpty) ...[
            SizedBox(
              height: 20,
              child: mixed || uniform == EvaluationTier.custom
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: _TierStateLabel(
                          text: uniform == EvaluationTier.custom
                              ? '自定义'
                              : '混合',
                        ),
                      ),
                    )
                  : null,
            ),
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

class _SelectableCategoryCard extends StatelessWidget {
  const _SelectableCategoryCard({
    super.key,
    required this.viewModel,
    required this.category,
    required this.expanded,
    required this.onToggle,
    required this.onTierSelected,
    required this.onCustom,
  });

  final EvaluationViewModel viewModel;
  final EvaluationCategory category;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<EvaluationTier> onTierSelected;
  final ValueChanged<EvaluationTask> onCustom;

  @override
  Widget build(BuildContext context) {
    // 展开后显示该分类的全部课程（含已评），已评课程仅展示与查看，不参与勾选。
    final tasks = viewModel.tasksForCategory(category.label);
    final allSelected = viewModel.allBatchScopeSelected(category.label);
    final someSelected = viewModel.someBatchScopeSelected(category.label);
    final selectedCount = viewModel.selectedBatchCountForScope(category.label);
    final uniform = viewModel.uniformBatchTierForScope(category.label);
    final mixed = viewModel.batchScopeTierIsMixed(category.label);
    final counts = _taskCounts(tasks);
    final leading = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        _categoryIcon(category.label),
        size: 22,
        color: AppColors.accentDeep(context),
      ),
    );
    return EvaluationCategoryAccordion(
      toggleKey: ValueKey('evaluation_category_open_${category.label}'),
      label: category.label,
      expanded: expanded,
      onToggle: onToggle,
      leading: leading,
      stats: [
        if (counts.pending > 0)
          _InlineCount(
            label: '未评',
            count: counts.pending,
            color: AppColors.textSecondary(context),
          ),
        if (counts.saved > 0)
          _InlineCount(
            label: '待提交',
            count: counts.saved,
            color: AppColors.warning(context),
          ),
        if (counts.submitted > 0)
          _InlineCount(
            label: '已评',
            count: counts.submitted,
            color: AppColors.success(context),
          ),
      ],
      trailing: Text(
        '${tasks.length} 门',
        style: AppType.caption.copyWith(
          color: AppColors.textSecondary(context),
        ),
      ),
      children: [
        if (tasks.isNotEmpty) ...[
          Row(
            children: [
              Checkbox(
                tristate: true,
                value: allSelected ? true : (someSelected ? null : false),
                onChanged: (_) =>
                    viewModel.selectBatchCategory(category.label, !allSelected),
              ),
              Expanded(
                child: Text(
                  '全选本分类',
                  style: AppType.bodyDense.copyWith(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 20,
                  child: mixed || uniform == EvaluationTier.custom
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: _TierStateLabel(
                            text: uniform == EvaluationTier.custom
                                ? '自定义'
                                : '混合',
                          ),
                        )
                      : null,
                ),
                EvaluationTierButtons(
                  keyPrefix: 'evaluation_one_${category.label}',
                  selectedTier: uniform,
                  enabled: selectedCount > 0 && !viewModel.isBatchRunning,
                  onSelected: onTierSelected,
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final task in tasks) _BatchCourseTile(
            viewModel: viewModel,
            task: task,
            onCustom: () => onCustom(task),
          ),
        ],
      ],
    );
  }
}

class _BatchCourseTile extends StatelessWidget {
  const _BatchCourseTile({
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
    final score = viewModel.scoreForTask(task);
    final submitted = task.status == EvaluationStatus.submitted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
      child: InkWell(
        onTap: onCustom,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!submitted)
                Checkbox(
                  key: ValueKey('evaluation_task_checkbox_${task.id}'),
                  value: selected,
                  onChanged: (value) =>
                      viewModel.selectBatchTask(task.id, value ?? false),
                )
              else
                const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            task.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.bodyDense.copyWith(
                              color: AppColors.textPrimary(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (submitted) ...[
                          const SizedBox(width: 6),
                          _SubmittedBadge(),
                        ],
                      ],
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
              const SizedBox(width: 2),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubmittedBadge extends StatelessWidget {
  const _SubmittedBadge();

  @override
  Widget build(BuildContext context) {
    final color = AppColors.success(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '已评',
        style: AppType.caption.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
          height: 1.1,
        ),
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

class _BatchFooter extends StatelessWidget {
  const _BatchFooter({required this.viewModel, required this.onSave});

  final EvaluationViewModel viewModel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final selected = viewModel.selectedBatchCount;
    final missing = viewModel.selectedBatchMissingTierCount;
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
                child: Text(
                  selected > 0 ? '保存到教务 $selected 门' : '请选择课程',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusCount extends StatelessWidget {
  const _StatusCount({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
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
        '$label $count',
        style: AppType.caption.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}

class _InlineCount extends StatelessWidget {
  const _InlineCount({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$label $count',
      style: AppType.caption.copyWith(
        color: color,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

({int pending, int saved, int submitted}) _taskCounts(
  List<EvaluationTask> tasks,
) {
  var pending = 0;
  var saved = 0;
  var submitted = 0;
  for (final task in tasks) {
    switch (task.status) {
      case EvaluationStatus.pending:
        pending++;
        break;
      case EvaluationStatus.saved:
        saved++;
        break;
      case EvaluationStatus.submitted:
        submitted++;
        break;
    }
  }
  return (pending: pending, saved: saved, submitted: submitted);
}

IconData _categoryIcon(String label) {
  if (label.contains('实验')) return Icons.science_outlined;
  if (label.contains('体育')) return Icons.sports_basketball_outlined;
  if (label.contains('评课')) return Icons.menu_book_outlined;
  return Icons.rate_review_outlined;
}
