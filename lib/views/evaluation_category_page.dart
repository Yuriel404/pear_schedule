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
import '../widgets/app_toast.dart';
import '../widgets/evaluation_confirm_sheet.dart';
import '../widgets/evaluation_task_card.dart';
import '../widgets/evaluation_tier_buttons.dart';
import '../widgets/list_skeleton.dart';
import 'evaluation_detail_page.dart';
import 'evaluation_save_result_page.dart';

/// 评价课程列表：指定分类时只显示该分类；不指定分类时显示全部课程并按分类分组。
class EvaluationCategoryPage extends StatefulWidget {
  const EvaluationCategoryPage({super.key, this.categoryLabel});

  final String? categoryLabel;

  @override
  State<EvaluationCategoryPage> createState() => _EvaluationCategoryPageState();
}

class _EvaluationCategoryPageState extends State<EvaluationCategoryPage> {
  late final EvaluationViewModel viewModel = AppScope.of(context).evaluation;

  String get _pageTitle => widget.categoryLabel ?? '全部课程';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(viewModel.load());
    });
  }

  Future<void> _refresh() => viewModel.load(force: true);

  Future<void> _openTier(EvaluationTask task, EvaluationTier tier) async {
    final opened = await viewModel.openForTier(task, tier);
    if (!mounted) return;
    if (!opened) {
      AppToast.show(
        context,
        viewModel.formError ?? '加载失败',
        error: true,
        duration: const Duration(seconds: 4),
      );
      return;
    }
    await showEvaluationConfirmSheet(context: context);
    if (mounted) viewModel.discardActive();
  }

  Future<void> _openDetail(EvaluationTask task) async {
    await Navigator.of(context).push<bool>(
      appPageRoute<bool>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/detail'),
        builder: (_) => EvaluationDetailPage(task: task),
      ),
    );
    if (mounted) viewModel.discardActive();
  }

  /// 在列表页内完成一次批量定档并保存，保存成功后再进入确认提交页。
  ///
  /// 以前这里只改档位就跳到保存结果页，`batchSaveResults` 仍为空，结果页
  /// 只能显示「暂无保存结果」。现在必须真正保存后才跳转。
  Future<void> _openOneClick(EvaluationTier tier) async {
    if (viewModel.isBatchRunning) return;
    final scope = widget.categoryLabel;
    if (!viewModel.isBatchSelectionActive) {
      await viewModel.beginBatchSelection(categoryLabel: scope);
    }
    if (!mounted) return;
    final overwrite = viewModel.customDraftCountInScope(scope);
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
    // 列表页的三档按钮作用于当前列表范围：先选中本范围，再统一设档。
    // 否则此前在其他页面留下的局部选择会让本范围的课程没被选中或档位不变。
    if (scope == null) {
      viewModel.selectBatchAll(true);
    } else {
      viewModel.selectBatchCategory(scope, true);
    }
    if (!mounted) return;
    viewModel.setBatchTierForScope(scope, tier);
    if (!mounted) return;
    await viewModel.saveSelectedBatch();
    if (!mounted) return;
    if (viewModel.batchSaveResults.isEmpty) return;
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
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: Text(_pageTitle, style: AppType.pageTitle),
        backgroundColor: Colors.transparent,
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            ListenableBuilder(
              listenable: viewModel,
              builder: (context, _) => IconButton(
                tooltip: '刷新',
                onPressed: viewModel.isLoading
                    ? null
                    : () => unawaited(_refresh()),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
        ],
      ),
      body: AppPageBody(
        maxWidth: 820,
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) => _buildBody(context),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final tasks = viewModel.tasksForCategory(widget.categoryLabel);
    if (viewModel.isLoading && tasks.isEmpty) {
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
    if (tasks.isEmpty) {
      return AppRefreshView(
        onRefresh: _refresh,
        child: const AppEmptyState(
          icon: Icons.rate_review_outlined,
          title: '暂无评价任务',
          scrollable: true,
        ),
      );
    }

    final evaluable = viewModel.evaluableTasksForCategory(widget.categoryLabel);
    final counts = _taskCounts(tasks);
    final taskWidgets = <Widget>[];
    if (widget.categoryLabel == null) {
      for (final category in viewModel.categories) {
        final categoryTasks = viewModel.tasksForCategory(category.label);
        if (categoryTasks.isEmpty) continue;
        taskWidgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              '${category.label} ${categoryTasks.length}',
              style: AppType.section.copyWith(
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        );
        for (final task in categoryTasks) {
          taskWidgets.add(_buildTaskCard(task));
        }
      }
    } else {
      for (final task in tasks) {
        taskWidgets.add(_buildTaskCard(task));
      }
    }
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: _CategoryHeader(
          keyPrefix: widget.categoryLabel == null
              ? 'evaluation_all_tier'
              : 'evaluation_category_tier',
          counts: counts,
          canBatch: evaluable.isNotEmpty,
          onTierSelected: (tier) => unawaited(_openOneClick(tier)),
        ),
      ),
      ...taskWidgets,
      SizedBox(height: MediaQuery.viewPaddingOf(context).bottom + 24),
    ];
    return AppRefreshView(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: children,
      ),
    );
  }

  Widget _buildTaskCard(EvaluationTask task) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: EvaluationTaskCard(
        key: ValueKey('evaluation_task_${task.id}'),
        task: task,
        score: viewModel.scoreForTask(task),
        chosenTier: viewModel.tierForTask(task),
        actionLabel: task.status == EvaluationStatus.submitted ? '查看' : '自定义',
        onHigh: () => unawaited(_openTier(task, EvaluationTier.high)),
        onMedium: () => unawaited(_openTier(task, EvaluationTier.medium)),
        onLow: () => unawaited(_openTier(task, EvaluationTier.low)),
        onViewAll: task.editUri == null
            ? null
            : () => unawaited(_openDetail(task)),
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

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({
    required this.keyPrefix,
    required this.counts,
    required this.canBatch,
    required this.onTierSelected,
  });

  final String keyPrefix;
  final ({int pending, int saved, int submitted}) counts;
  final bool canBatch;
  final ValueChanged<EvaluationTier> onTierSelected;

  @override
  Widget build(BuildContext context) {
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
          if (canBatch) ...[
            const SizedBox(height: 12),
            EvaluationTierButtons(
              keyPrefix: keyPrefix,
              onSelected: onTierSelected,
            ),
          ],
        ],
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
