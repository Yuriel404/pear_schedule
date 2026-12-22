import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_page_route.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../models/evaluation.dart';
import '../viewmodels/evaluation_view_model.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/evaluation_tier_buttons.dart';
import '../widgets/list_skeleton.dart';
import 'evaluation_category_page.dart';
import 'evaluation_one_click_page.dart';

/// 评教总页面：全局批量预填、状态汇总与分类主入口。
class EvaluationOverviewPage extends StatefulWidget {
  const EvaluationOverviewPage({super.key});

  @override
  State<EvaluationOverviewPage> createState() => _EvaluationOverviewPageState();
}

class _EvaluationOverviewPageState extends State<EvaluationOverviewPage> {
  late final EvaluationViewModel viewModel = AppScope.of(context).evaluation;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(viewModel.load());
    });
  }

  Future<void> _refresh() => viewModel.load(force: true);

  Future<void> _openCategory(String categoryLabel) async {
    await Navigator.of(context).push<void>(
      appPageRoute<void>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/category'),
        builder: (_) => EvaluationCategoryPage(categoryLabel: categoryLabel),
      ),
    );
  }

  Future<void> _openAllTasks() async {
    await Navigator.of(context).push<void>(
      appPageRoute<void>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/all'),
        builder: (_) => const EvaluationCategoryPage(),
      ),
    );
  }

  Future<void> _openOneClick({
    String? categoryLabel,
    EvaluationTier? tier,
  }) async {
    await Navigator.of(context).push<void>(
      appPageRoute<void>(
        context: context,
        settings: const RouteSettings(name: '/evaluation/one-click'),
        builder: (_) => EvaluationOneClickPage(
          initialCategoryLabel: categoryLabel,
          initialTier: tier,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: const Text('总评价', style: AppType.pageTitle),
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

    final evaluable = viewModel.evaluableTasksForCategory(null);
    final visibleCategories = [
      for (final category in viewModel.categories)
        if (viewModel.tasksForCategory(category.label).isNotEmpty) category,
    ];
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: evaluable.isEmpty
              ? null
              : () => unawaited(_openOneClick()),
          icon: const Icon(Icons.rate_review_rounded),
          label: Text(
            evaluable.isEmpty ? '一键评教' : '一键评教 ${evaluable.length} 门',
          ),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: AppType.bodyDense.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: _OverviewSummary(
          tasks: allTasks,
          onViewAll: () => unawaited(_openAllTasks()),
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
          child: _CategoryCard(
            key: ValueKey('evaluation_category_${category.label}'),
            category: category,
            tasks: viewModel.tasksForCategory(category.label),
            onOpen: () => unawaited(_openCategory(category.label)),
            onTierSelected: (tier) => unawaited(
              _openOneClick(categoryLabel: category.label, tier: tier),
            ),
          ),
        ),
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
}

class _OverviewSummary extends StatelessWidget {
  const _OverviewSummary({required this.tasks, required this.onViewAll});

  final List<EvaluationTask> tasks;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final counts = _taskCounts(tasks);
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
              const SizedBox(width: 4),
              TextButton(
                key: const ValueKey('evaluation_all_open'),
                onPressed: onViewAll,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: AppColors.accentDeep(context),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('查看全部'),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    super.key,
    required this.category,
    required this.tasks,
    required this.onOpen,
    required this.onTierSelected,
  });

  final EvaluationCategory category;
  final List<EvaluationTask> tasks;
  final VoidCallback onOpen;
  final ValueChanged<EvaluationTier> onTierSelected;

  @override
  Widget build(BuildContext context) {
    final counts = _taskCounts(tasks);
    final evaluable = tasks
        .where((task) => task.status != EvaluationStatus.submitted)
        .length;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            key: ValueKey('evaluation_category_open_${category.label}'),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
              child: Row(
                children: [
                  Container(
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
                  ),
                  const SizedBox(width: 12),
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
                        if (tasks.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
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
                          ),
                        ],
                      ],
                    ),
                  ),
                  Text(
                    '${tasks.length} 门',
                    style: AppType.caption.copyWith(
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.textSecondary(context),
                  ),
                ],
              ),
            ),
          ),
          if (evaluable > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: EvaluationTierButtons(
                keyPrefix: 'evaluation_category_${category.label}',
                onSelected: onTierSelected,
              ),
            ),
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
