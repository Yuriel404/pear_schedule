import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_sheet.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/course_location_filter.dart';
import '../models/course_location_search_guard.dart';
import '../viewmodels/course_location_view_model.dart';
import '../widgets/app_empty_state.dart';
import '../app/app_dimens.dart';
import '../widgets/app_field.dart';
import '../widgets/app_soft_panel.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/course_query_widgets.dart';
import 'course_outline_page.dart';

/// 课程查询（蹭课查询）：**按课程名 / 院系**。
///
/// 与「教师课表查询」是两个独立入口、两个独立页面：起点不同——这里你知道的
/// 是课程名（或只知道院系 / 课程属性），输入与追问都不一样。
///
/// 关键词与高级搜索的筛选至少要有一个，否则会退化成「把全校课程拉回来」。
/// 共用展示件见 [course_query_widgets.dart]。
class CourseLocationPage extends StatefulWidget {
  const CourseLocationPage({super.key});

  @override
  State<CourseLocationPage> createState() => _CourseLocationPageState();
}

class _CourseLocationPageState extends State<CourseLocationPage> {
  late final CourseLocationViewModel viewModel = AppScope.of(
    context,
  ).courseLocation;

  @override
  void initState() {
    super.initState();
    viewModel.prepare();
  }

  Future<void> _openArbitraryCourseOutline() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('任意课程大纲'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: '课程编号',
            hintText: '例如 10063001',
            helperText: '从 kcdg.njust.store 查询课程大纲',
          ),
          onSubmitted: (value) {
            final code = value.trim();
            if (code.isNotEmpty) Navigator.of(dialogContext).pop(code);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final code = controller.text.trim();
              if (code.isNotEmpty) Navigator.of(dialogContext).pop(code);
            },
            child: const Text('查看'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || code.isEmpty || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CourseOutlinePage(courseCode: code),
        settings: const RouteSettings(name: '/course-outline/arbitrary'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final hint = viewModel.blockedHint;
        return Scaffold(
          appBar: AppBar(
            title: const Text('课程查询'),
            backgroundColor: Colors.transparent,
            actions: [
              IconButton(
                tooltip: '任意课程大纲',
                onPressed: _openArbitraryCourseOutline,
                icon: const Icon(Icons.menu_book_outlined),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (hint != null) QueryHintBanner(message: hint),
                Expanded(child: _CourseSearchPane(viewModel: viewModel)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 输入关键词 → 一次 POST 拿到全部班次的上课位置 / 教师 / 周次。
///
/// 关键词之外还能到「高级搜索」里加院系 / 课程属性 / 周次 / 节次限定范围；
/// 两者至少要有一个。
class _CourseSearchPane extends StatefulWidget {
  const _CourseSearchPane({required this.viewModel});

  final CourseLocationViewModel viewModel;

  @override
  State<_CourseSearchPane> createState() => _CourseSearchPaneState();
}

class _CourseSearchPaneState extends State<_CourseSearchPane> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.viewModel.courseNameQuery,
  );

  @override
  void didUpdateWidget(covariant _CourseSearchPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.viewModel.courseNameQuery;
    if (_controller.text == query) return;
    _controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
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
                  controller: _controller,
                  style: AppFieldMetrics.textStyle(context),
                  decoration: querySearchDecoration(
                    context,
                    hintText: '课程名关键词',
                    hasValue: viewModel.courseNameQuery.isNotEmpty,
                    onClear: () => viewModel.updateCourseNameQuery(''),
                  ),
                  onChanged: viewModel.updateCourseNameQuery,
                  onSubmitted: (_) => _search(context),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                ),
              ),
              const SizedBox(width: 8),
              _AdvancedSearchButton(viewModel: viewModel),
              const SizedBox(width: 8),
              FilledButton(
                onPressed:
                    viewModel.isLoadingCourseLocations ||
                        !viewModel.canSearchCourseLocations
                    ? null
                    : () => _search(context),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accentButtonSurface(context),
                  foregroundColor: Colors.white,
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
            CourseLocationSearchGuard.conditionHint,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AppRefreshView(
              onRefresh: _refresh,
              child: hasResult
                  ? CourseQueryResultPanel(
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
                  : SingleChildScrollView(
                      // 提示卡比原来的一行字高得多：屏幕矮（横屏手机）或字体放大时
                      // 允许滚动，避免 RenderFlex 溢出。
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(top: 10),
                      child: AppSoftPanel(
                        child: AppEmptyState(
                          icon: Icons.place_outlined,
                          title: '查询某课程的上课地点',
                          message: '输入课程名关键词，或到高级搜索里按院系、周次、节次筛选',
                          variant: AppEmptyStateVariant.plain,
                          // 未登录 / 研究生账号时点了也发不出请求，只留说明。
                          suggestions: viewModel.blockedHint == null
                              ? const ['高等数学', '大学物理', '数据结构']
                              : const [],
                          onSuggestionTap: (keyword) {
                            viewModel.updateCourseNameQuery(keyword);
                            _search(context);
                          },
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _refresh() async {
    final viewModel = widget.viewModel;
    final hasResult =
        viewModel.appliedCourseNameQuery.isNotEmpty ||
        !viewModel.appliedCourseFilters.isEmpty;
    if (hasResult && viewModel.canSearchCourseLocations) {
      await viewModel.searchCourseLocations();
    } else {
      await viewModel.loadCourseFilterOptions(forceRefresh: true);
    }
  }

  void _search(BuildContext context) {
    final viewModel = widget.viewModel;
    AppScope.of(context).diagnostics.addAction(
      '查询课程上课位置',
      detail: [
        if (viewModel.courseNameQuery.trim().isNotEmpty)
          viewModel.courseNameQuery.trim(),
        ...viewModel.courseFilterSummaries.map((summary) => summary.label),
      ].join('  '),
    );
    unawaited(viewModel.searchCourseLocations());
  }
}

/// 高级搜索的入口；右上角标出已启用的条件数，避免「筛了却看不见」。
class _AdvancedSearchButton extends StatelessWidget {
  const _AdvancedSearchButton({required this.viewModel});

  final CourseLocationViewModel viewModel;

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
          onPressed: () => showAppSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: false,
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
                  color: AppColors.accentDeep(context),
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

  final CourseLocationViewModel viewModel;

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
            foregroundColor: AppColors.accentDeep(context),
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
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.accentDeep(context),
              ),
            ),
          ),
          InkResponse(
            onTap: onDeleted,
            radius: 16,
            containedInkWell: true,
            customBorder: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: AppColors.accentDeep(context),
              ),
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

  final CourseLocationViewModel viewModel;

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
                        onPressed: () => setState(
                          () => _draft = CourseLocationFilters.empty,
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.accentDeep(context),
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
                    onChanged: (value) => setState(
                      () => _draft = _draft.withCourseProperty(value),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _RangeRow(
                    label: '周次范围',
                    start: _draft.weekStart,
                    end: _draft.weekEnd,
                    options: [
                      for (
                        var week = CourseLocationFilters.minWeek;
                        week <= CourseLocationFilters.maxWeek;
                        week++
                      )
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
                      for (
                        var group = CourseLocationFilters.minSectionGroup;
                        group <= CourseLocationFilters.maxSectionGroup;
                        group++
                      )
                        _RangeChoice(
                          value: group,
                          label: CourseLocationFilters.sectionGroupLabel(group),
                        ),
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
                    '第 13、14 节与「网课」不属于这五个大节，'
                    '只筛节次时它们不会出现在结果里。',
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
                            backgroundColor: AppColors.accentButtonSurface(
                              context,
                            ),
                            foregroundColor: Colors.white,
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
    CourseLocationViewModel viewModel,
  ) {
    if (viewModel.isLoadingCourseFilterOptions) {
      return Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accentDeep(context),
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
              foregroundColor: AppColors.accentDeep(context),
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
                options: [for (final option in options) option.value],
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
        InputDecorator(
          decoration: appFieldDecoration(
            context,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 4,
            ),
            enabled: enabled,
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String?>(
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: AppColors.dropdownSurface(context),
              borderRadius: BorderRadius.circular(AppRadius.field),
              hint: Text('不限', style: AppFieldMetrics.hintStyle(context)),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text('不限', style: AppFieldMetrics.hintStyle(context)),
                ),
                for (final item in items)
                  DropdownMenuItem<String?>(
                    value: item.value,
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFieldMetrics.textStyle(context),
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
    return InputDecorator(
      decoration: appFieldDecoration(
        context,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          value: value,
          isExpanded: true,
          isDense: true,
          dropdownColor: AppColors.dropdownSurface(context),
          borderRadius: BorderRadius.circular(AppRadius.field),
          hint: Text(emptyLabel, style: AppFieldMetrics.textStyle(context)),
          items: [
            DropdownMenuItem<T?>(
              value: null,
              child: Text(
                emptyLabel,
                style: AppFieldMetrics.hintStyle(context),
              ),
            ),
            for (final option in options)
              DropdownMenuItem<T?>(
                value: option,
                child: Text(
                  labelOf(option),
                  style: AppFieldMetrics.textStyle(context),
                ),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// 课程名结果的列表视图。
class _CourseLocationList extends StatelessWidget {
  const _CourseLocationList({required this.viewModel});

  final CourseLocationViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final entries = viewModel.visibleCourseLocations;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      // 水平方向不额外内缩：条目左右边界与页面其余内容对齐（结果区已不再
      // 套外层卡片，多出来的 10px 会让条目比头部缩进一截）。
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final block = viewModel.blocksOfCourseLocations([entry]).first;
        return CourseQueryLessonTile(
          title: entry.courseName,
          location: entry.hasLocation ? entry.location : '地点未知',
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
          onTap: () => showCourseQueryDetails(
            context,
            viewModel: viewModel,
            block: block,
          ),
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
