import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../models/course_location_filter.dart';
import '../viewmodels/teacher_schedule_view_model.dart';
import '../widgets/detail_row.dart';

/// 查找教师课表（蹭课查询）。
///
/// 两个入口刻意放进同一页面的两个标签：它们问的是同一个问题
/// 「别人的课排在什么时候、在哪里」，只是起点不同（教师 vs 课程名）。
class TeacherSchedulePage extends StatefulWidget {
  const TeacherSchedulePage({super.key});

  @override
  State<TeacherSchedulePage> createState() => _TeacherSchedulePageState();
}

class _TeacherSchedulePageState extends State<TeacherSchedulePage> {
  late final TeacherScheduleViewModel viewModel = AppScope.of(
    context,
  ).teacherSchedule;

  @override
  void initState() {
    super.initState();
    viewModel.prepare();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final hint = viewModel.blockedHint;
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('查找教师课表'),
              bottom: const TabBar(
                tabs: [Tab(text: '按教师'), Tab(text: '按课程名')],
              ),
            ),
            body: SafeArea(
              child: Column(
                children: [
                  if (hint != null) _HintBanner(message: hint),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _TeacherTab(viewModel: viewModel),
                        _CourseNameTab(viewModel: viewModel),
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

/// 顶部提示条：未登录 / 研究生账号时说明「为什么查不了」。
class _HintBanner extends StatelessWidget {
  const _HintBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.textSecondary(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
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

/// 空态 / 错误态的统一面板。
class _PlaceholderPanel extends StatelessWidget {
  const _PlaceholderPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }
}

/// 按教师：本地检索名单 → 选中后一次 GET 拉该教师本学期全部课程。
class _TeacherTab extends StatelessWidget {
  const _TeacherTab({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _queryController(viewModel.teacherQuery),
            decoration: _searchDecoration(
              context,
              hintText: '搜索教师姓名或工号',
              hasValue: viewModel.teacherQuery.isNotEmpty,
              onClear: viewModel.clearTeacherQuery,
            ),
            onChanged: viewModel.updateTeacherQuery,
          ),
          const SizedBox(height: 10),
          _DirectorySyncRow(viewModel: viewModel),
          const SizedBox(height: 10),
          Expanded(
            child: viewModel.selectedTeacher == null
                ? _TeacherSearchResults(viewModel: viewModel)
                : _ResultPanel(
                    viewModel: viewModel,
                    title: '${viewModel.selectedTeacher!.name} 的课表',
                    isLoading: viewModel.isLoadingTeacherCourses,
                    errorMessage: viewModel.teacherCoursesError,
                    blocks: viewModel.blocksOfTeacherCourses(
                      viewModel.visibleTeacherCourses,
                    ),
                    emptyMessage: '该教师本学期没有查询到排课记录',
                    onBack: viewModel.clearSelection,
                    listBuilder: (context) =>
                        _TeacherCourseList(viewModel: viewModel),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 教师名单的同步状态与手动同步入口。
///
/// 主动同步必须回显结果（成功条数 / 失败原因），loading 态天然防重复提交。
class _DirectorySyncRow extends StatelessWidget {
  const _DirectorySyncRow({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final status = viewModel.hasDirectoryCache
        ? '教师名单已就绪，共 ${viewModel.totalTeacherCount} 名'
        : viewModel.directoryHint ?? '正在准备教师名单…';
    return Row(
      children: [
        Expanded(
          child: Text(
            status,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
        const SizedBox(width: 10),
        TextButton.icon(
          onPressed: viewModel.isSyncingDirectory
              ? null
              : () {
                  AppScope.of(context).diagnostics.addAction('同步教师名单');
                  unawaited(viewModel.syncDirectory());
                },
          icon: viewModel.isSyncingDirectory
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primaryDeep,
                  ),
                )
              : const Icon(Icons.sync_rounded, size: 18),
          label: Text(viewModel.isSyncingDirectory ? '同步中' : '同步名单'),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primaryDeep,
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }
}

/// 教师搜索结果：名单常驻内存，过滤全在本地，输入即时刷新。
class _TeacherSearchResults extends StatelessWidget {
  const _TeacherSearchResults({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final results = viewModel.teacherResults;
    if (viewModel.teacherQuery.trim().isEmpty) {
      return const _PlaceholderPanel(message: '输入教师姓名或工号开始搜索');
    }
    if (!viewModel.hasDirectoryCache) {
      return _PlaceholderPanel(
        message: viewModel.directoryHint ?? '教师名单尚未同步完成',
      );
    }
    if (results.isEmpty) {
      return const _PlaceholderPanel(message: '没有匹配的教师，换个关键词试试');
    }
    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (context, index) =>
          Divider(height: 1, color: AppColors.divider(context)),
      itemBuilder: (context, index) {
        final teacher = results[index];
        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.placeholderTint(context),
            child: Text(
              teacher.name.substring(0, 1),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryDeep,
              ),
            ),
          ),
          title: Text(
            teacher.name,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          subtitle: Text(
            '工号 ${teacher.id}',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded, size: 18),
          onTap: () {
            AppScope.of(context).diagnostics.addAction(
              '查询教师课表',
              detail: '${teacher.name}（${teacher.id}）',
            );
            unawaited(viewModel.loadTeacherCourses(teacher));
          },
        );
      },
    );
  }
}

/// 按课程名：输入关键词 → 一次 POST 拿到全部班次的上课位置 / 教师 / 周次。
///
/// 关键词之外还能到「高级搜索」里加院系 / 课程属性 / 周次 / 节次限定范围；
/// 两者至少要有一个，否则会退化成「把全校课程拉回来」。
class _CourseNameTab extends StatelessWidget {
  const _CourseNameTab({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final hasResult =
        viewModel.appliedCourseNameQuery.isNotEmpty ||
        !viewModel.appliedCourseFilters.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _queryController(viewModel.courseNameQuery),
                  decoration: _searchDecoration(
                    context,
                    hintText: '课程名关键词（可留空）',
                    hasValue: viewModel.courseNameQuery.isNotEmpty,
                    onClear: () => viewModel.updateCourseNameQuery(''),
                  ),
                  onChanged: viewModel.updateCourseNameQuery,
                  onSubmitted: (_) => _search(context),
                ),
              ),
              const SizedBox(width: 8),
              _AdvancedSearchButton(viewModel: viewModel),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: viewModel.isLoadingCourseLocations ||
                        !viewModel.canSearchCourseLocations
                    ? null
                    : () => _search(context),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryDeep,
                  disabledBackgroundColor: AppColors.divider(context),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('查询'),
              ),
            ],
          ),
          if (viewModel.courseFilterSummaries.isNotEmpty) ...[
            const SizedBox(height: 8),
            _FilterSummaryRow(viewModel: viewModel),
          ],
          const SizedBox(height: 8),
          Text(
            '可以只按课程名查，也可以到「高级搜索」里加院系 / 周次 / 节次'
            '缩小范围；两者至少要填一个。',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: hasResult
                ? _ResultPanel(
                    viewModel: viewModel,
                    title: viewModel.courseResultTitle,
                    isLoading: viewModel.isLoadingCourseLocations,
                    errorMessage: viewModel.courseLocationsError,
                    blocks: viewModel.blocksOfCourseLocations(
                      viewModel.visibleCourseLocations,
                    ),
                    emptyMessage: '没有符合条件的课程，换个关键词或放宽筛选试试',
                    onBack: viewModel.clearCourseLocations,
                    listBuilder: (context) =>
                        _CourseLocationList(viewModel: viewModel),
                  )
                : const _PlaceholderPanel(
                    message: '输入课程名关键词，例如「高等数学」',
                  ),
          ),
        ],
      ),
    );
  }

  void _search(BuildContext context) {
    AppScope.of(context).diagnostics.addAction(
      '查询课程上课位置',
      detail: [
        if (viewModel.courseNameQuery.trim().isNotEmpty)
          viewModel.courseNameQuery.trim(),
        ...viewModel.courseFilterSummaries.map((summary) => summary.label),
      ].join(' · '),
    );
    unawaited(viewModel.searchCourseLocations());
  }
}

/// 高级搜索的入口；右上角标出已启用的条件数，避免「筛了却看不见」。
class _AdvancedSearchButton extends StatelessWidget {
  const _AdvancedSearchButton({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final count = viewModel.activeCourseFilterCount;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          icon: Icon(
            Icons.tune_rounded,
            size: 20,
            color: AppColors.textPrimary(context),
          ),
          tooltip: '高级搜索',
          style: IconButton.styleFrom(
            backgroundColor: AppColors.cardSoft(context),
            minimumSize: const Size(44, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppColors.divider(context)),
            ),
          ),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (sheetContext) =>
                _AdvancedFilterSheet(viewModel: viewModel),
          ),
        ),
        if (count > 0)
          Positioned(
            right: 4,
            top: 4,
            child: IgnorePointer(
              child: Container(
                width: 16,
                height: 16,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primaryDeep,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 已启用条件的摘要：一条一个标签，点 ✕ 单独摘掉。
class _FilterSummaryRow extends StatelessWidget {
  const _FilterSummaryRow({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final summaries = viewModel.courseFilterSummaries;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final summary in summaries)
          _FilterChip(
            label: summary.label,
            onDeleted: () => viewModel.removeCourseFilter(summary.kind),
          ),
        TextButton(
          onPressed: viewModel.clearCourseFilters,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primaryDeep,
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text('清空筛选', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onDeleted});

  final String label;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        color: AppColors.placeholderTint(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryDeep,
              ),
            ),
          ),
          InkResponse(
            onTap: onDeleted,
            radius: 16,
            containedInkWell: true,
            customBorder: const CircleBorder(),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close_rounded, size: 14, color: AppColors.primaryDeep),
            ),
          ),
        ],
      ),
    );
  }
}

/// 高级搜索：院系 / 课程属性 / 周次 / 节次，全部可选。
///
/// 院系与课程属性的选项运行时从教务查询页抓取（写死会过期），第一次打开时
/// 才请求；抓不到时不阻塞，周次 / 节次仍然能用。这里编辑的是草稿，
/// 点「确定」才写回 ViewModel。
class _AdvancedFilterSheet extends StatefulWidget {
  const _AdvancedFilterSheet({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  State<_AdvancedFilterSheet> createState() => _AdvancedFilterSheetState();
}

class _AdvancedFilterSheetState extends State<_AdvancedFilterSheet> {
  late CourseLocationFilters _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.viewModel.courseFilters;
    // 只在首次展开时请求；服务层有缓存，再打开就是直接命中。
    unawaited(widget.viewModel.loadCourseFilterOptions());
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        return Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(26),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppColors.divider(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        '高级搜索',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () =>
                            setState(() => _draft = CourseLocationFilters.empty),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primaryDeep,
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('重置'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _buildOptionsState(context, viewModel),
                  const SizedBox(height: 6),
                  _FilterDropdown(
                    label: '上课院系',
                    value: _draft.teachingDepartment,
                    items: viewModel.teachingDepartments,
                    enabled: viewModel.hasCourseFilterOptions,
                    onChanged: (value) => setState(
                      () => _draft = _draft.withTeachingDepartment(value),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _FilterDropdown(
                    label: '开课院系',
                    value: _draft.offeringDepartment,
                    items: viewModel.offeringDepartments,
                    enabled: viewModel.hasCourseFilterOptions,
                    onChanged: (value) => setState(
                      () => _draft = _draft.withOfferingDepartment(value),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _FilterDropdown(
                    label: '课程属性',
                    value: _draft.courseProperty,
                    items: viewModel.courseProperties,
                    enabled: viewModel.hasCourseFilterOptions,
                    onChanged: (value) =>
                        setState(() => _draft = _draft.withCourseProperty(value)),
                  ),
                  const SizedBox(height: 10),
                  _RangeRow(
                    label: '周次范围',
                    start: _draft.weekStart,
                    end: _draft.weekEnd,
                    options: [
                      for (var week = CourseLocationFilters.minWeek;
                          week <= CourseLocationFilters.maxWeek;
                          week++)
                        _RangeChoice(value: week, label: '第 $week 周'),
                    ],
                    onStartChanged: (value) => setState(
                      () => _draft = _draft.withWeekRange(
                        start: value,
                        end: _maxAllowed(_draft.weekEnd, value),
                      ),
                    ),
                    onEndChanged: (value) => setState(
                      () => _draft = _draft.withWeekRange(
                        start: _minAllowed(_draft.weekStart, value),
                        end: value,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _RangeRow(
                    label: '节次范围',
                    start: _draft.sectionStart,
                    end: _draft.sectionEnd,
                    options: [
                      for (var section = CourseLocationFilters.minSection;
                          section <= CourseLocationFilters.maxSection;
                          section++)
                        _RangeChoice(value: section, label: '第 $section 节'),
                    ],
                    onStartChanged: (value) => setState(
                      () => _draft = _draft.withSectionRange(
                        start: value,
                        end: _maxAllowed(_draft.sectionEnd, value),
                      ),
                    ),
                    onEndChanged: (value) => setState(
                      () => _draft = _draft.withSectionRange(
                        start: _minAllowed(_draft.sectionStart, value),
                        end: value,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '周次 1–30、节次 1–12 是教务给出的范围：第 13、14 节与'
                    '「网课」不在教务的节次筛选里，只填节次时它们可能不出现。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textSecondary(context),
                            side: BorderSide(color: AppColors.divider(context)),
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () {
                            viewModel.updateCourseFilters(_draft);
                            Navigator.of(context).pop();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primaryDeep,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            _draft.isEmpty
                                ? '确定'
                                : '应用 ${_draft.activeCount} 项条件',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 选项的加载 / 失败态。失败不阻塞：周次与节次依然是本地已知的取值。
  Widget _buildOptionsState(
    BuildContext context,
    TeacherScheduleViewModel viewModel,
  ) {
    if (viewModel.isLoadingCourseFilterOptions) {
      return Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primaryDeep,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '正在获取院系列表…',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      );
    }
    final error = viewModel.courseFilterOptionsError;
    if (error != null && !viewModel.hasCourseFilterOptions) {
      return Row(
        children: [
          Expanded(
            child: Text(
              '院系列表获取失败，可先用课程名与周次 / 节次筛选',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () => unawaited(
              viewModel.loadCourseFilterOptions(forceRefresh: true),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('重试'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryDeep,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  /// 用户把起点改到终点之后时，把终点一起推走，避免出现倒过来的范围。
  int? _maxAllowed(int? end, int? start) {
    if (start == null || end == null || end >= start) return end;
    return start;
  }

  int? _minAllowed(int? start, int? end) {
    if (start == null || end == null || start <= end) return start;
    return end;
  }
}

class _RangeChoice {
  const _RangeChoice({required this.value, required this.label});

  final int value;
  final String label;
}

/// 「第 1 周 至 第 10 周」这样的成对选择器；两端都可以留空表示不限。
class _RangeRow extends StatelessWidget {
  const _RangeRow({
    required this.label,
    required this.start,
    required this.end,
    required this.options,
    required this.onStartChanged,
    required this.onEndChanged,
  });

  final String label;
  final int? start;
  final int? end;
  final List<_RangeChoice> options;
  final ValueChanged<int?> onStartChanged;
  final ValueChanged<int?> onEndChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: _ChoiceDropdown<int>(
                value: start,
                emptyLabel: '不限起',
                options: [
                  for (final option in options) option.value,
                ],
                labelOf: (value) {
                  for (final item in options) {
                    if (item.value == value) return item.label;
                  }
                  return '$value';
                },
                onChanged: onStartChanged,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '至',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            Expanded(
              child: _ChoiceDropdown<int>(
                value: end,
                emptyLabel: '不限止',
                options: [for (final option in options) option.value],
                labelOf: (value) {
                  for (final item in options) {
                    if (item.value == value) return item.label;
                  }
                  return '$value';
                },
                onChanged: onEndChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 高级搜索里的下拉：院系 / 课程属性 / 周次 / 节次都走这一个外观。
class _FilterDropdown extends StatelessWidget {
  const _FilterDropdown({
    required this.label,
    required this.items,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final List<CourseFilterOption> items;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          enabled ? label : '$label（列表暂不可用）',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.cardSoft(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider(context)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String?>(
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: AppColors.dropdownSurface(context),
              borderRadius: BorderRadius.circular(14),
              hint: Text(
                '不限',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary(context),
                ),
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                    '不限',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
                for (final item in items)
                  DropdownMenuItem<String?>(
                    value: item.value,
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
              ],
              onChanged: enabled ? onChanged : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// 数值型下拉（周次 / 节次），首项是「不限」。
class _ChoiceDropdown<T extends Object> extends StatelessWidget {
  const _ChoiceDropdown({
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    required this.emptyLabel,
  });

  final T? value;
  final List<T> options;
  final String Function(T value) labelOf;
  final ValueChanged<T?> onChanged;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          value: value,
          isExpanded: true,
          isDense: true,
          dropdownColor: AppColors.dropdownSurface(context),
          borderRadius: BorderRadius.circular(14),
          hint: Text(emptyLabel),
          items: [
            DropdownMenuItem<T?>(
              value: null,
              child: Text(
                emptyLabel,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            for (final option in options)
              DropdownMenuItem<T?>(
                value: option,
                child: Text(
                  labelOf(option),
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// 搜索框的通用外观。
InputDecoration _searchDecoration(
  BuildContext context, {
  required String hintText,
  required bool hasValue,
  VoidCallback? onClear,
}) {
  return InputDecoration(
    prefixIcon: const Icon(Icons.search_rounded),
    hintText: hintText,
    hintStyle: TextStyle(
      fontSize: 14,
      color: AppColors.textSecondary(context),
    ),
    suffixIcon: hasValue && onClear != null
        ? IconButton(icon: const Icon(Icons.close_rounded), onPressed: onClear)
        : null,
    isDense: true,
    filled: true,
    fillColor: AppColors.cardSoft(context),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
  );
}

/// 把当前关键词塞进输入框时保留光标位置，避免每次重建跳到行首。
TextEditingController _queryController(String text) {
  return TextEditingController(text: text)
    ..selection = TextSelection.collapsed(offset: text.length);
}

/// 结果区：列表 / 课表两种视图，外加本地周次筛选。
///
/// 两个入口共用：要展示的都是「别人的课落在哪一周哪一节」。
class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.viewModel,
    required this.title,
    required this.isLoading,
    required this.errorMessage,
    required this.blocks,
    required this.emptyMessage,
    required this.onBack,
    required this.listBuilder,
  });

  final TeacherScheduleViewModel viewModel;
  final String title;
  final bool isLoading;
  final String? errorMessage;
  final List<CourseBlockData> blocks;
  final String emptyMessage;
  final VoidCallback onBack;
  final WidgetBuilder listBuilder;

  @override
  Widget build(BuildContext context) {
    final week = viewModel.selectedWeek;
    final subtitle =
        '${week == null ? '全部周次' : '第 $week 周'} · '
        '${viewModel.semesterName ?? '学期未知'}';
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  tooltip: '返回搜索',
                  onPressed: onBack,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                _WeekFilter(viewModel: viewModel),
                IconButton(
                  icon: Icon(
                    viewModel.showScheduleGrid
                        ? Icons.view_list_rounded
                        : Icons.grid_on_rounded,
                    size: 20,
                  ),
                  tooltip: viewModel.showScheduleGrid ? '列表视图' : '课表视图',
                  onPressed: viewModel.toggleResultView,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.divider(context)),
          Expanded(child: _buildBody(context)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (isLoading) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.primaryDeep),
      );
    }
    final error = errorMessage;
    if (error != null && error.isNotEmpty) {
      return _PlaceholderPanel(message: error);
    }
    if (blocks.isEmpty) {
      return _PlaceholderPanel(message: emptyMessage);
    }
    if (!viewModel.showScheduleGrid) {
      return listBuilder(context);
    }
    return Padding(
      padding: const EdgeInsets.all(6),
      child: _ReadOnlyScheduleGrid(
        blocks: blocks,
        highlightedDayIndex: _todayIndex(viewModel),
        onTap: (block) => _showDetails(context, block),
      ),
    );
  }

  /// 只在「正在看当前周」时高亮今天那一列，避免跨周查看时误导。
  int? _todayIndex(TeacherScheduleViewModel viewModel) {
    final week = viewModel.selectedWeek;
    final current = viewModel.currentWeek;
    if (week == null || current == null || week != current) return null;
    // DateTime.weekday 是 1=周一…7=周日，比 dayIndex 大 1。
    return DateTime.now().weekday - 1;
  }

  /// 课程详情 + 蹭课比对结论（与学生本人课表本地比对，零额外请求）。
  void _showDetails(BuildContext context, CourseBlockData block) {
    final conflict = viewModel.conflictingOwnCourse(
      dayIndex: block.dayIndex,
      startSection: block.startSection,
      sectionCount: block.sectionCount,
      weeks: block.activeWeeks,
    );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          decoration: BoxDecoration(
            color: AppColors.card(sheetContext),
            borderRadius: BorderRadius.circular(26),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppColors.divider(sheetContext),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    block.title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(sheetContext),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DetailRow(
                    label: '上课时间',
                    value:
                        '${scheduleDays[block.dayIndex]}  '
                        '${_sectionText(block.startSection, block.sectionCount)}',
                  ),
                  DetailRow(label: '上课地点', value: block.location),
                  DetailRow(label: '授课教师', value: block.teacher),
                  DetailRow(
                    label: '上课周次',
                    value: formatWeeksLabel(block.activeWeeks),
                  ),
                  if (block.courseCode.isNotEmpty)
                    DetailRow(label: '课程编号', value: block.courseCode),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.cardSoft(sheetContext),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      conflict == null
                          ? '与你本人的课表不冲突，可以去蹭'
                          : '与你的「${conflict.title}」时间冲突',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(sheetContext),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 周次筛选：默认定位到当前周，也可以看整个学期。
class _WeekFilter extends StatelessWidget {
  const _WeekFilter({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int?>(
      tooltip: '周次筛选',
      icon: const Icon(Icons.filter_alt_outlined, size: 20),
      onSelected: viewModel.selectWeek,
      itemBuilder: (context) => [
        const PopupMenuItem<int?>(value: null, child: Text('全部周次')),
        for (var week = 1; week <= 25; week++)
          PopupMenuItem<int?>(value: week, child: Text('第 $week 周')),
      ],
    );
  }
}

/// 教师课表的列表视图。
class _TeacherCourseList extends StatelessWidget {
  const _TeacherCourseList({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final entries = viewModel.visibleTeacherCourses;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final slots = entry.slots;
        final first = slots.isEmpty ? null : slots.first;
        ConflictLookup lookup;
        if (first == null) {
          lookup = (dayIndex, startSection, sectionCount) => null;
        } else {
          lookup = (dayIndex, startSection, sectionCount) =>
              viewModel.conflictingOwnCourse(
                dayIndex: dayIndex,
                startSection: startSection,
                sectionCount: sectionCount,
                weeks: entry.activeWeeks,
              );
        }
        return _LessonTile(
          title: entry.displayName,
          location: entry.displayLocation,
          teacher: entry.teacher,
          timeText: first == null
              ? '时间待定'
              : '${scheduleDays[first.dayIndex]}  '
                    '${_sectionText(first.startSection, first.sectionCount)}',
          weeksText: entry.hasKnownWeeks
              ? formatWeeksLabel(entry.activeWeeks)
              : '周次未知',
          extraText: entry.classNames.isEmpty
              ? null
              : '上课班级 ${entry.classNames.join('、')}',
          hasSlot: first != null,
          dayIndex: first?.dayIndex ?? 0,
          startSection: first?.startSection ?? 0,
          sectionCount: first?.sectionCount ?? 1,
          conflictLookup: lookup,
        );
      },
    );
  }
}

/// 课程名结果的列表视图。
class _CourseLocationList extends StatelessWidget {
  const _CourseLocationList({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final entries = viewModel.visibleCourseLocations;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return _LessonTile(
          title: entry.courseName,
          location: entry.hasLocation ? entry.location : '地点未安排',
          teacher: entry.teacher,
          timeText: entry.timeText(scheduleDays),
          weeksText: entry.displayWeeks,
          extraText: entry.classNames.isEmpty
              ? null
              : '上课班级 ${entry.classNames.join('、')}',
          hasSlot: true,
          dayIndex: entry.dayIndex,
          startSection: entry.startSection,
          sectionCount: entry.sectionCount,
          conflictLookup: (dayIndex, startSection, sectionCount) =>
              viewModel.conflictingOwnCourse(
                dayIndex: dayIndex,
                startSection: startSection,
                sectionCount: sectionCount,
                weeks: entry.activeWeeks,
              ),
        );
      },
    );
  }
}

/// 判定某个格子是否与学生本人课表冲突的函数签名。
typedef ConflictLookup =
    CourseBlockData? Function(
      int dayIndex,
      int startSection,
      int sectionCount,
    );

/// 一门课（一个格子）的列表条目，带「可蹭 / 冲突」标记。
class _LessonTile extends StatelessWidget {
  const _LessonTile({
    required this.title,
    required this.location,
    required this.teacher,
    required this.timeText,
    required this.weeksText,
    required this.extraText,
    required this.hasSlot,
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.conflictLookup,
  });

  final String title;
  final String location;
  final String teacher;
  final String timeText;
  final String weeksText;
  final String? extraText;
  final bool hasSlot;
  final int dayIndex;
  final int startSection;
  final int sectionCount;
  final ConflictLookup conflictLookup;

  @override
  Widget build(BuildContext context) {
    final conflict = hasSlot
        ? conflictLookup(dayIndex, startSection, sectionCount)
        : null;
    // 连时间都解析不出来时不下「可蹭」的结论，宁可不给结论。
    final canAudit = hasSlot && conflict == null;
    // 与结果面板的边框叠在一起会变成"框中框"：这里只留底色，不描边。
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              if (hasSlot)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: canAudit
                        ? AppColors.placeholderTint(context)
                        : AppColors.divider(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    canAudit ? '可蹭' : '冲突',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDeep,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$timeText · $location',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '教师 ${teacher.isEmpty ? '未知' : teacher} · $weeksText',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          if (extraText != null) ...[
            const SizedBox(height: 2),
            Text(
              extraText!,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          if (conflict != null) ...[
            const SizedBox(height: 4),
            Text(
              '与你的「${conflict.title}」时间冲突',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 只读的课表格子视图。
///
/// 刻意不复用主界面的 `ScheduleGrid`：那个组件把课程详情里的「编辑 / 删除 /
/// 本地调整」直接接到学生自己的课表仓库上，用在别人的课上会误改自己的课表。
class _ReadOnlyScheduleGrid extends StatelessWidget {
  const _ReadOnlyScheduleGrid({
    required this.blocks,
    required this.onTap,
    this.highlightedDayIndex,
  });

  final List<CourseBlockData> blocks;
  final ValueChanged<CourseBlockData> onTap;
  final int? highlightedDayIndex;

  static const double _headerHeight = 32.0;

  /// 手机上要把 14 行挤进一屏会看不清字，给一个最小行高让它纵向滚动。
  static const double _minRowHeight = 44.0;

  @override
  Widget build(BuildContext context) {
    final dayCount = scheduleDays.length;
    final rowCount = scheduleTimes.length;
    final dividerColor = AppColors.divider(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final timeColumnWidth = math.min(
          width,
          (width * 0.09).clamp(30.0, 38.0),
        );
        final columnWidth = (width - timeColumnWidth) / dayCount;
        final rowHeight = math.max(
          _minRowHeight,
          (constraints.maxHeight - _headerHeight) / rowCount,
        );
        final totalHeight = _headerHeight + rowHeight * rowCount;
        final sectionUnits = <double>[
          for (final time in scheduleTimes) time == '网课' ? 1.6 : 1.0,
        ];
        final totalUnits = sectionUnits.fold<double>(
          0.0,
          (sum, value) => sum + value,
        );
        final unitHeight = (totalHeight - _headerHeight) / totalUnits;

        double topOf(int section) {
          var units = 0.0;
          for (var index = 0; index < section && index < rowCount; index++) {
            units += sectionUnits[index];
          }
          return _headerHeight + units * unitHeight;
        }

        double heightOf(int section, int count) {
          var units = 0.0;
          final end = (section + count).clamp(0, rowCount);
          for (var index = section; index < end; index++) {
            units += sectionUnits[index];
          }
          return units * unitHeight;
        }

        return Container(
          decoration: BoxDecoration(
            color: AppColors.scheduleGridBackground(context),
            borderRadius: BorderRadius.circular(14),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: SizedBox(
              width: width,
              height: totalHeight,
              child: Stack(
                children: [
                  for (var index = 0; index <= dayCount; index++)
                    Positioned(
                      left: timeColumnWidth + index * columnWidth,
                      top: 0,
                      bottom: 0,
                      child: Container(width: 0.5, color: dividerColor),
                    ),
                  for (var index = 0; index <= rowCount; index++)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: index == rowCount ? totalHeight : topOf(index),
                      child: Container(height: 0.5, color: dividerColor),
                    ),
                  if (highlightedDayIndex != null)
                    Positioned(
                      left:
                          timeColumnWidth + highlightedDayIndex! * columnWidth,
                      top: 0,
                      width: columnWidth,
                      height: totalHeight,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.isDark(context)
                                ? const Color(0x223E8ED0)
                                : const Color(0x509A8AE6),
                          ),
                        ),
                      ),
                    ),
                  for (var index = 0; index < dayCount; index++)
                    Positioned(
                      left: timeColumnWidth + index * columnWidth,
                      top: 0,
                      width: columnWidth,
                      height: _headerHeight,
                      child: Center(
                        child: Text(
                          scheduleDays[index],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: highlightedDayIndex == index
                                ? AppColors.primaryDeep
                                : AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                    ),
                  for (var index = 0; index < rowCount; index++)
                    Positioned(
                      left: 0,
                      top: topOf(index),
                      width: timeColumnWidth,
                      height: heightOf(index, 1),
                      child: Center(
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                    ),
                  for (final block in blocks)
                    Positioned(
                      left: timeColumnWidth + block.dayIndex * columnWidth + 2.5,
                      top: topOf(block.startSection) + 2.5,
                      width: columnWidth - 5,
                      height:
                          heightOf(block.startSection, block.sectionCount) - 5,
                      child: _ReadOnlyCourseCard(
                        block: block,
                        onTap: () => onTap(block),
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

class _ReadOnlyCourseCard extends StatelessWidget {
  const _ReadOnlyCourseCard({required this.block, required this.onTap});

  final CourseBlockData block;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        // 只用一层色块 + 圆角，不再给卡片描边：卡片外面已经有一层结果面板
        // 的边框，两层描边叠在一起会看成"框中框"。
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.courseCardColor(context, block.color),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  block.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              Text(
                block.location,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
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

/// 节次文案：`_sectionText(7, 3)` → `第 8-10 节`。
String _sectionText(int startSection, int sectionCount) {
  final start = startSection + 1;
  final end = startSection + sectionCount;
  return start == end ? '第 $start 节' : '第 $start-$end 节';
}

/// 周次文案：`[4,5,7,8]` → `第 4-5、7-8 周`。
String formatWeeksLabel(List<int> weeks) {
  if (weeks.isEmpty) return '教务未提供周次信息';
  final sorted = [...weeks]..sort();
  final parts = <String>[];
  var start = sorted.first;
  var previous = sorted.first;
  for (final week in sorted.skip(1)) {
    if (week == previous + 1) {
      previous = week;
      continue;
    }
    parts.add(start == previous ? '$start' : '$start-$previous');
    start = week;
    previous = week;
  }
  parts.add(start == previous ? '$start' : '$start-$previous');
  return '第 ${parts.join('、')} 周';
}
