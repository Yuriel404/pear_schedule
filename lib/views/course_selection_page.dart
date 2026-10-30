import '../widgets/app_preference.dart';
import '../widgets/app_statistic.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_text.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_disclosure.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';
import '../models/course_selection_summary.dart';
import '../viewmodels/course_selection_view_model.dart';

/// 「选课情况汇总」：一级按教务「课程性质」分组，通识选修课内部再按
/// 选修分类表细分为人文素养类 / 艺术审美类 / 自然科技类等。
///
/// 顶部「选修学分」只统计通识教育选修课；专业选修课单独成组、不并入。
class CourseSelectionPage extends StatefulWidget {
  const CourseSelectionPage({super.key});

  @override
  State<CourseSelectionPage> createState() => _CourseSelectionPageState();
}

class _CourseSelectionPageState extends State<CourseSelectionPage> {
  late final CourseSelectionViewModel viewModel = AppScope.of(
    context,
  ).courseSelection;

  @override
  void initState() {
    super.initState();
    viewModel.ensureReady();
  }

  Future<void> _refresh() async {
    AppScope.of(context).diagnostics.addAction('刷新选课情况汇总');
    await viewModel.refreshAll();
  }

  void _retryCatalog() {
    AppScope.of(context).diagnostics.addAction('重试加载选修分类表');
    viewModel.loadCatalog(force: true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final summary = viewModel.buildSummary();
        return AppPage(
          title: '选课情况汇总',
          scrollable: true,
          actions: [
            Semantics(
              label: '刷新',
              child: MiuixIconButton(
                onPressed: viewModel.isRefreshing ? null : _refresh,
                child: viewModel.isRefreshing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: MiuixCircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            ),
          ],
          content: (contentPadding) =>
              _buildBody(context, summary, contentPadding),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    CourseSelectionSummary summary,
    EdgeInsets padding,
  ) {
    if (!viewModel.isLoggedIn && viewModel.scores.isEmpty) {
      return Padding(
        padding: padding,
        child: const AppEmptyState(
          icon: Icons.checklist_rounded,
          title: '尚未登录',
          message: '先在登录页连接教务系统，再查看选课情况汇总。',
        ),
      );
    }

    if (viewModel.isLoading && viewModel.scores.isEmpty) {
      return Padding(
        padding: padding,
        child: const Center(child: MiuixCircularProgressIndicator()),
      );
    }

    if (viewModel.scores.isEmpty) {
      return Padding(
        padding: padding,
        child: const AppEmptyState(
          icon: Icons.checklist_rounded,
          title: '暂无成绩数据',
          message: '当前没有可汇总的成绩记录。',
        ),
      );
    }

    return AppRefresh(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding + const EdgeInsets.only(top: 12, bottom: 16),
        children: [
          if (!viewModel.isLoggedIn) const _CachedBanner(),
          if (viewModel.lastError != null)
            _ErrorBanner(message: viewModel.lastError!),
          if (viewModel.isGraduateAccount) const _GraduateBanner(),
          _OverviewCard(
            summary: summary,
            catalogLoading: viewModel.catalogLoading,
          ),
          if (viewModel.catalogFailed)
            AppPreference(
              title: '选修分类表',
              summary: summary.catalogLoaded
                  ? '分类表本次刷新失败，沿用上次加载的结果。'
                  : '分类表加载失败，通识选修课归入「未分类」。',
              endActions: [
                MiuixTextButton(
                  '重试',
                  onPressed: viewModel.catalogLoading ? null : _retryCatalog,
                  minWidth: 0,
                  insideMargin: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ],
            ),
          const SizedBox(height: 16),
          for (final group in summary.groups) ...[
            _NatureCard(group: group),
            const SizedBox(height: 12),
          ],
          _DataNotesCard(catalogLoaded: summary.catalogLoaded),
        ],
      ),
    );
  }
}

/// 顶部总览：只讲通识教育选修课这一个口径。
class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.summary, required this.catalogLoading});

  final CourseSelectionSummary summary;
  final bool catalogLoading;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return MiuixCard(
      insideMargin: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AppText(
                  '通识选修汇总',
                  style: AppTypography.sectionHeader.copyWith(
                    color: textPrimary,
                  ),
                ),
              ),
              if (catalogLoading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: MiuixCircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 14),
          AppStatistics(
            items: [
              AppStatistic(
                label: '已获学分',
                value: formatCredits(summary.generalElectiveEarnedCredits),
              ),
              AppStatistic(
                label: '已修课程',
                value: '${summary.generalElectiveCount}',
              ),
              AppStatistic(
                label: '已通过',
                value: '${summary.generalElectivePassedCount}',
              ),
            ],
          ),
          const SizedBox(height: 10),
          AppText(
            '课程学分合计 ${formatCredits(summary.generalElectiveTotalCredits)}（含未通过课程）',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.4),
          ),
          const SizedBox(height: 4),
          AppText(
            '共 ${summary.electiveCategoryCount} 个类别 · '
            '已分类 ${summary.classifiedElectiveCount} 门 · '
            '未分类 ${summary.unclassifiedElectiveCount} 门',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.4),
          ),
        ],
      ),
    );
  }
}

/// 一级分组卡片：按课程性质归类；通识选修组内再按分类表细分。
class _NatureCard extends StatelessWidget {
  const _NatureCard({required this.group});

  final CourseSelectionNatureGroup group;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final isElective = group.isGeneralElective;
    final passedText = group.failedCount > 0
        ? '${group.passedCount} 门通过 · ${group.failedCount} 门未通过'
        : '${group.passedCount} 门通过';

    return MiuixCard(
      child: AppDisclosure(
        initiallyExpanded: isElective,
        headerPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
        contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        minHeight: 52,
        leading: Icon(
          isElective ? Icons.checklist_rounded : Icons.menu_book_outlined,
          size: 18,
          color: isElective ? AppColors.accent(context) : textSecondary,
        ),
        title: Row(
          children: [
            Expanded(
              child: AppText(
                group.nature,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            AppText(
              '${group.courseCount} 门',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.normal,
                color: textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            AppText(
              '${formatCredits(group.earnedCredits)} 学分',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: isElective ? AppColors.accent(context) : textSecondary,
              ),
            ),
          ],
        ),
        subtitle: AppText(
          passedText,
          style: TextStyle(fontSize: 12, color: textSecondary),
        ),
        children: [
          if (group.categories.isNotEmpty)
            for (var index = 0; index < group.categories.length; index++) ...[
              if (index > 0) const SizedBox(height: 8),
              _CategoryBlock(category: group.categories[index]),
            ]
          else
            _CourseList(courses: group.courses),
        ],
      ),
    );
  }
}

/// 通识选修内部的二级分类块（人文素养类等）。
class _CategoryBlock extends StatelessWidget {
  const _CategoryBlock({required this.category});

  final CourseSelectionCategory category;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: AppText(
                category.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  height: 20 / 15,
                  fontWeight: FontWeight.w600,
                  color: category.isUnclassified ? textSecondary : textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            AppText(
              '${category.courseCount} 门 · '
              '${formatCredits(category.earnedCredits)} 学分',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.normal,
                color: textSecondary,
              ),
            ),
          ],
        ),
        if (category.isUnclassified)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 11),
            child: AppText(
              '分类表里没有匹配到这些课程的课程号或名称。',
              style: TextStyle(fontSize: 12, color: textSecondary, height: 1.4),
            ),
          ),
        const SizedBox(height: 6),
        _CourseList(courses: category.courses),
      ],
    );
  }
}

class _CourseList extends StatelessWidget {
  const _CourseList({required this.courses});

  final List<CourseSelectionCourse> courses;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < courses.length; index++) ...[
          if (index > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SizedBox(
                height: 1,
                child: Center(
                  child: MiuixHorizontalDivider(
                    thickness: 0.6,
                    color: AppColors.divider(context),
                  ),
                ),
              ),
            ),
          _CourseRow(course: courses[index]),
        ],
      ],
    );
  }
}

class _CourseRow extends StatelessWidget {
  const _CourseRow({required this.course});

  final CourseSelectionCourse course;

  @override
  Widget build(BuildContext context) {
    final entry = course.entry;
    final passed = course.isPassed;
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final errorColor = MiuixTheme.of(context).colors.error;
    final meta = <String>[
      if (entry.semester.isNotEmpty) entry.semester,
      if (entry.courseCode.isNotEmpty) entry.courseCode,
      '学分 ${formatCredits(course.credit)}',
      if (!passed) '未通过',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AppText(
                  entry.title,
                  style: AppTypography.body.copyWith(color: textPrimary),
                ),
              ),
              if (entry.score.isNotEmpty) ...[
                const SizedBox(width: 12),
                AppText(
                  entry.score,
                  style: AppTypography.body.copyWith(
                    color: passed ? textPrimary : errorColor,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final item in meta)
                AppText(
                  item,
                  style: AppTypography.footnote.copyWith(color: textSecondary),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DataNotesCard extends StatelessWidget {
  const _DataNotesCard({required this.catalogLoaded});

  final bool catalogLoaded;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final notes = <String>[
      '课程名称、学分、成绩与「课程性质」来自教务系统「学生成绩」页；一级分组以课程性质为准，所有已修课程都会出现在这里。',
      '「通识教育选修课」内部再按公开选修分类表（xxk.json）细分：人文素养类、艺术审美类、自然科技类、经济社会类、经济社会类（四史）。',
      '匹配规则：先按课程号精确匹配，再按课程名称匹配；名称比较忽略全半角括号、空白、罗马数字与大小写。',
      '如果学校调整了公选课的课程性质名称，只要课程号或名称能在分类表里查到，仍会归入「通识教育选修课」并参与细分。',
      '「已获学分」只累加已通过课程（成绩 ≥ 60，或 优 / 良 / 中 / 及格 等合格等级）；未通过课程只计入课程门数与课程学分合计。',
      '分类表覆盖不到的通识选修课归入该组的「未分类」，不丢弃；分类表加载失败时全部归入未分类，一级分组不受影响。',
      '专业选修课单独成组，不计入顶部「通识选修汇总」的学分。',
      '分类表由第三方维护，可能滞后于教务系统的最新开课数据。',
      if (!catalogLoaded) '本次分类表未加载成功，通识选修课暂时全部归入「未分类」。',
    ];
    return MiuixCard(
      child: AppDisclosure(
        title: AppText(
          '数据说明',
          style: AppTypography.body.copyWith(color: textPrimary),
        ),
        children: [
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.accent(context),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppText(
                      note,
                      style: TextStyle(
                        fontSize: 12,
                        color: textSecondary,
                        height: 1.5,
                      ),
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

class _CachedBanner extends StatelessWidget {
  const _CachedBanner();

  @override
  Widget build(BuildContext context) {
    return const _Banner(
      icon: Icons.cloud_off_rounded,
      message: '当前展示的为本地缓存成绩数据',
    );
  }
}

class _GraduateBanner extends StatelessWidget {
  const _GraduateBanner();

  @override
  Widget build(BuildContext context) {
    return const _Banner(
      icon: Icons.school_outlined,
      message: '研究生成绩不含课程号，分类表只能按课程名称匹配，未匹配的课程会归入「未分类」。',
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.textSecondary(context)),
          const SizedBox(width: 8),
          Expanded(
            child: AppText(
              message,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.normal,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: MiuixTheme.of(context).colors.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: MiuixTheme.of(context).colors.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AppText(
              '成绩刷新失败：$message',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                height: 1.4,
                color: MiuixTheme.of(context).colors.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
