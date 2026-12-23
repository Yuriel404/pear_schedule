import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../models/course_category_version.dart';
import '../models/course_selection_summary.dart';
import '../viewmodels/course_selection_view_model.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/list_skeleton.dart';
import '../widgets/app_section_card.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/course_code_link.dart';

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

  void _setManualVersion(CourseCategoryVersion? version) {
    viewModel.setManualVersion(version);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final summary = viewModel.buildSummary();
        return Scaffold(
          appBar: AppBar(
            title: const Text('选课情况汇总'),
            backgroundColor: Colors.transparent,
            actions: [
              if (AppRefreshView.showExplicitRefreshAction)
                IconButton(
                  tooltip: '刷新',
                  onPressed: viewModel.isRefreshing ? null : _refresh,
                  icon: viewModel.isRefreshing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          body: _buildBody(context, summary),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, CourseSelectionSummary summary) {
    if (!viewModel.isLoggedIn && viewModel.scores.isEmpty) {
      return const AppEmptyState(
        icon: Icons.checklist_rounded,
        title: '尚未登录',
        message: '先在登录页连接教务系统，再查看选课情况汇总。',
      );
    }

    if (viewModel.isLoading && viewModel.scores.isEmpty) {
      return const ListSkeleton(itemCount: 4);
    }

    if (viewModel.scores.isEmpty) {
      return const AppEmptyState(
        icon: Icons.checklist_rounded,
        title: '暂无成绩数据',
        message: '当前没有可汇总的成绩记录。',
      );
    }

    return AppRefreshView(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + bottomSafePadding(context),
        ),
        children: [
          if (!viewModel.isLoggedIn) const _CachedBanner(),
          if (viewModel.lastError != null)
            _ErrorBanner(message: viewModel.lastError!),
          if (viewModel.isGraduateAccount) const _GraduateBanner(),
          _OverviewCard(
            summary: summary,
            catalogLoading: viewModel.catalogLoading,
            catalogFailed: viewModel.catalogFailed,
            onRetry: _retryCatalog,
            effectiveVersion: viewModel.effectiveVersion,
            manualVersion: viewModel.manualVersion,
            enrollmentYear: viewModel.enrollmentYear,
            hasDetectedVersion: viewModel.detectedVersion != null,
            onVersionChanged: _setManualVersion,
          ),
          const SizedBox(height: 16),
          for (final group in summary.groups) ...[
            _NatureCard(group: group),
            const SizedBox(height: 12),
          ],
          _DataNotesCard(
            catalogLoaded: summary.catalogLoaded,
            catalogLoading: viewModel.catalogLoading,
          ),
        ],
      ),
    );
  }
}

/// 顶部总览：只讲通识教育选修课这一个口径。
class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.summary,
    required this.catalogLoading,
    required this.catalogFailed,
    required this.onRetry,
    required this.effectiveVersion,
    required this.manualVersion,
    required this.enrollmentYear,
    required this.hasDetectedVersion,
    required this.onVersionChanged,
  });

  final CourseSelectionSummary summary;
  final bool catalogLoading;
  final bool catalogFailed;
  final VoidCallback onRetry;
  final CourseCategoryVersion effectiveVersion;
  final CourseCategoryVersion? manualVersion;
  final int? enrollmentYear;
  final bool hasDetectedVersion;
  final ValueChanged<CourseCategoryVersion?> onVersionChanged;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return AppSectionCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.checklist_rounded,
                size: 20,
                color: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '通识选修汇总',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
              ),
              if (catalogLoading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _CategoryVersionControl(
            effectiveVersion: effectiveVersion,
            manualVersion: manualVersion,
            enrollmentYear: enrollmentYear,
            hasDetectedVersion: hasDetectedVersion,
            onChanged: onVersionChanged,
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Metric(
                  value: formatCredits(summary.generalElectiveEarnedCredits),
                  label: '已获学分',
                  emphasized: true,
                ),
              ),
              const _MetricDivider(),
              Expanded(
                child: _Metric(
                  value: '${summary.generalElectiveCount}',
                  label: '已修课程',
                ),
              ),
              const _MetricDivider(),
              Expanded(
                child: _Metric(
                  value: '${summary.generalElectivePassedCount}',
                  label: '已通过',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '课程学分合计 ${formatCredits(summary.generalElectiveTotalCredits)}（含未通过课程）',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.4),
          ),
          const SizedBox(height: 4),
          Text(
            '共 ${summary.electiveCategoryCount} 个类别  '
            '已分类 ${summary.classifiedElectiveCount} 门  '
            '未分类 ${summary.unclassifiedElectiveCount} 门',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.4),
          ),
          const SizedBox(height: 4),
          Text(
            '选修学分只统计通识教育选修课，专业选修课在下方单独成组、不并入。',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.4),
          ),
          if (catalogFailed) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary.catalogLoaded
                          ? '分类表本次刷新失败，仍在用上次加载的结果。'
                          : '分类表未加载成功，通识选修课暂时全部归入「未分类」。',
                      style: TextStyle(
                        fontSize: 12,
                        color: textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: catalogLoading ? null : onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accentDeep(context),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 分类口径选择：默认按学号自动识别，也可手动指定并覆盖。
class _CategoryVersionControl extends StatelessWidget {
  const _CategoryVersionControl({
    required this.effectiveVersion,
    required this.manualVersion,
    required this.enrollmentYear,
    required this.hasDetectedVersion,
    required this.onChanged,
  });

  final CourseCategoryVersion effectiveVersion;
  final CourseCategoryVersion? manualVersion;
  final int? enrollmentYear;
  final bool hasDetectedVersion;
  final ValueChanged<CourseCategoryVersion?> onChanged;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    final choice = switch (manualVersion) {
      null => _CategoryVersionChoice.auto,
      CourseCategoryVersion.v2022 => _CategoryVersionChoice.v2022,
      CourseCategoryVersion.v2026 => _CategoryVersionChoice.v2026,
    };
    final source = manualVersion != null
        ? '手动'
        : hasDetectedVersion
        ? '按学号 ${enrollmentYear! % 100} 级'
        : '默认';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '分类口径',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: textSecondary,
              ),
            ),
            const Spacer(),
            Text(
              '当前 ${effectiveVersion.label}（$source）',
              style: TextStyle(fontSize: 12, color: textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<_CategoryVersionChoice>(
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: WidgetStateProperty.all(
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
            segments: const [
              ButtonSegment(
                value: _CategoryVersionChoice.auto,
                label: Text('自动'),
              ),
              ButtonSegment(
                value: _CategoryVersionChoice.v2022,
                label: Text('2022版'),
              ),
              ButtonSegment(
                value: _CategoryVersionChoice.v2026,
                label: Text('2026版'),
              ),
            ],
            selected: {choice},
            onSelectionChanged: (values) {
              final next = values.first;
              if (next == choice) {
                return;
              }
              onChanged(switch (next) {
                _CategoryVersionChoice.auto => null,
                _CategoryVersionChoice.v2022 => CourseCategoryVersion.v2022,
                _CategoryVersionChoice.v2026 => CourseCategoryVersion.v2026,
              });
            },
          ),
        ),
      ],
    );
  }
}

enum _CategoryVersionChoice { auto, v2022, v2026 }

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
        ? '${group.passedCount} 门通过  ${group.failedCount} 门未通过'
        : '${group.passedCount} 门通过';

    return AppSectionCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          // 通识选修是本页重点，默认展开；其它性质默认收起。
          initiallyExpanded: isElective,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          minTileHeight: 52,
          shape: const RoundedRectangleBorder(),
          collapsedShape: const RoundedRectangleBorder(),
          leading: Icon(
            isElective ? Icons.checklist_rounded : Icons.menu_book_outlined,
            size: 18,
            color: isElective ? AppColors.accentDeep(context) : textSecondary,
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  group.nature,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${group.courseCount} 门',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${formatCredits(group.earnedCredits)} 学分',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isElective
                      ? AppColors.accentDeep(context)
                      : textSecondary,
                ),
              ),
            ],
          ),
          subtitle: Text(
            passedText,
            style: TextStyle(fontSize: 11, color: textSecondary),
          ),
          children: [
            if (group.categories.isNotEmpty)
              for (var index = 0; index < group.categories.length; index++) ...[
                if (index > 0) const SizedBox(height: 8),
                _CategoryBlock(category: group.categories[index]),
              ]
            else
              // 没有二级分类的性质也套一层同样的浅色块：否则同一页里通识选修
              // 的课程被包住、其它性质的课程裸露，看着像两套样式。
              _SectionShell(child: _CourseList(courses: group.courses)),
          ],
        ),
      ),
    );
  }
}

/// 分组内的浅色圆角容器。
///
/// 通识选修的二级分类块和「没有二级分类」的课程列表都套这一层，保证两种
/// 分组在页面上是同一套包裹样式。
class _SectionShell extends StatelessWidget {
  const _SectionShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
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
    // 二级类别做成内嵌浅色块：只靠一行加粗标题时，几个类别滚在一起几乎
    // 看不出分组边界；浅紫底 + 左侧色条能让每个类别的起止一眼可辨，
    // 又不需要引入新的色系。
    final accent = category.isUnclassified
        ? textSecondary
        : AppColors.accentDeep(context);
    return _SectionShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  category.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: category.isUnclassified
                        ? textSecondary
                        : textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${category.courseCount} 门  '
                '${formatCredits(category.earnedCredits)} 学分',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                ),
              ),
            ],
          ),
          if (category.isUnclassified)
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 11),
              child: Text(
                '分类表里没有匹配到这些课程的课程号或名称。',
                style: TextStyle(
                  fontSize: 11,
                  color: textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          const SizedBox(height: 6),
          _CourseList(courses: category.courses),
        ],
      ),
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
              child: Divider(
                height: 1,
                thickness: 0.6,
                color: AppColors.divider(context),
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
    final errorColor = Theme.of(context).colorScheme.error;
    final scoreBackground = passed
        ? AppColors.accentTint(context)
        : Theme.of(context).colorScheme.errorContainer;
    final scoreForeground = passed
        ? AppColors.accentDeep(context)
        : Theme.of(context).colorScheme.onErrorContainer;
    final meta = <String>[if (entry.semester.isNotEmpty) entry.semester];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              CourseCodeLink(
                courseCode: entry.courseCode,
                courseName: entry.title,
                compact: true,
              ),
              const SizedBox(height: 3),
              Text(
                [
                  if (meta.isNotEmpty) meta.join(' | '),
                  '学分 ${formatCredits(course.credit)}',
                  if (!passed) '未通过',
                ].join(' | '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: passed ? textSecondary : errorColor,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (entry.score.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: scoreBackground,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              entry.score,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: scoreForeground,
                height: 1.0,
              ),
            ),
          ),
      ],
    );
  }
}

class _DataNotesCard extends StatelessWidget {
  const _DataNotesCard({
    required this.catalogLoaded,
    required this.catalogLoading,
  });

  final bool catalogLoaded;
  final bool catalogLoading;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final notes = <String>[
      '课程名称、学分、成绩与「课程性质」来自教务系统「学生成绩」页；一级分组以课程性质为准，所有已修课程都会出现在这里。',
      '「通识教育选修课」内部再按当前口径版本的公开选修分类表细分：人文素养类、艺术审美类、自然科技类、经济社会类、经济社会类（四史）。',
      '匹配规则：先按课程号精确匹配，再按课程名称匹配；名称比较忽略全半角括号、空白、罗马数字与大小写。',
      '如果学校调整了公选课的课程性质名称，只要课程号或名称能在分类表里查到，仍会归入「通识教育选修课」并参与细分。',
      '「已获学分」只累加已通过课程（成绩 ≥ 60，或 优 / 良 / 中 / 及格 等合格等级）；未通过课程只计入课程门数与课程学分合计。',
      '同一门课的多次记录（正考 / 补考 / 重修）只算一门：跨学期重修通过后，教务会把及格那条登记到重修所在学期，这里按课程号合并、取折算分最高的一条，不重复累加学分，也不会再算成一门未通过的课。',
      '分类表覆盖不到的通识选修课归入该组的「未分类」，不丢弃；分类表加载失败时全部归入未分类，一级分组不受影响。',
      '专业选修课单独成组，不计入顶部「通识选修汇总」的学分。',
      '分类表由第三方维护，可能滞后于教务系统的最新开课数据。',
      if (!catalogLoaded && !catalogLoading) '本次分类表未加载成功，通识选修课暂时全部归入「未分类」。',
    ];
    return AppSectionCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '数据说明',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 10),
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
                        color: AppColors.accentDeep(context),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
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

class _Metric extends StatelessWidget {
  const _Metric({
    required this.value,
    required this.label,
    this.emphasized = false,
  });

  final String value;
  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: emphasized ? 24 : 20,
            fontWeight: FontWeight.w700,
            color: emphasized
                ? AppColors.accentDeep(context)
                : AppColors.textPrimary(context),
            height: 1.1,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: AppColors.divider(context),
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
            child: Text(
              message,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.w600,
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
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: Theme.of(context).colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '成绩刷新失败：$message',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.4,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 页面内统一的卡片壳：与成绩页保持同一套圆角、底色与阴影。
