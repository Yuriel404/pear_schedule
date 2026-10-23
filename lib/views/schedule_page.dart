import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/deferred_navigation.dart';
import '../viewmodels/schedule_view_model.dart';
import '../data/schedule_data.dart';
// 设置页与自定义课程编辑器都只在用户点开时才用得到，改成 deferred 导入：
// Web 端会被切到独立 chunk，首屏少下一块（自定义课程编辑器同时被课表网格引用，
// 见 lib/widgets/schedule_grid.dart）。
import 'custom_courses_page.dart' deferred as custom_courses_page;
import 'settings_page.dart' deferred as settings_page;
import '../widgets/day_schedule_view.dart';
import '../widgets/course_details_sheet.dart';
import '../widgets/schedule_grid.dart';
import '../widgets/semester_start_date_hint.dart';
import '../widgets/week_selector.dart';

enum _ScheduleViewMode { day, week, semester }

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  late final ScheduleViewModel viewModel = AppScope.of(context).schedule;
  _ScheduleViewMode _viewMode = _ScheduleViewMode.week;
  int _selectedDayIndex = 0;

  void _changeWeek(int delta) {
    if (delta == 0) {
      return;
    }
    final nextWeek = (viewModel.selectedWeek + delta)
        .clamp(ScheduleViewModel.minWeek, ScheduleViewModel.maxWeek)
        .toInt();
    if (nextWeek == viewModel.selectedWeek) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              viewModel.selectedWeek == ScheduleViewModel.minWeek
                  ? '已经是第 1 周'
                  : '已经是第 25 周',
            ),
            duration: const Duration(milliseconds: 900),
          ),
        );
      return;
    }
    viewModel.changeWeek(delta);
    AppScope.of(
      context,
    ).diagnostics.addAction('切换周次', detail: '第 ${viewModel.selectedWeek} 周');
  }

  void _changeViewMode(_ScheduleViewMode mode) {
    if (_viewMode == mode) return;
    viewModel.showWholeSemester = mode == _ScheduleViewMode.semester;
    setState(() {
      _viewMode = mode;
      if (mode == _ScheduleViewMode.day) {
        _selectedDayIndex = viewModel.highlightedDayIndex() ?? 0;
      }
    });
    final label = switch (mode) {
      _ScheduleViewMode.day => '日视图',
      _ScheduleViewMode.week => '周视图',
      _ScheduleViewMode.semester => '整学期视图',
    };
    AppScope.of(context).diagnostics.addAction('切换为$label');
  }

  void _moveDay(int delta) {
    if (delta == 0) return;
    final currentWeek = viewModel.selectedWeek;
    var nextDay = _selectedDayIndex + delta;
    if (nextDay < 0) {
      _changeWeek(-1);
      if (viewModel.selectedWeek == currentWeek) return;
      nextDay = scheduleDays.length - 1;
    } else if (nextDay >= scheduleDays.length) {
      _changeWeek(1);
      if (viewModel.selectedWeek == currentWeek) return;
      nextDay = 0;
    }
    setState(() => _selectedDayIndex = nextDay);
    AppScope.of(context).diagnostics.addAction(
      '切换日视图日期',
      detail: '第 ${viewModel.selectedWeek} 周 ${scheduleDays[nextDay]}',
    );
  }

  void _jumpDayToToday() {
    if (!viewModel.hasSemesterStartDate) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('请先设置开学日期')));
      return;
    }
    viewModel.jumpToCurrentWeek();
    final todayIndex = viewModel.highlightedDayIndex();
    if (!mounted) return;
    if (todayIndex == null) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('今天不在当前学期周次范围内')));
      return;
    }
    setState(() => _selectedDayIndex = todayIndex);
    AppScope.of(context).diagnostics.addAction('日视图回到今天');
  }

  Future<void> _openCustomCourseEditorAtSlot(
    int dayIndex,
    int startSection,
  ) async {
    AppScope.of(context).diagnostics.addAction(
      '长按课表空白处',
      detail: '添加自定义课程（星期${dayIndex + 1} · 第${startSection + 1}节起）',
    );
    // 编辑器所在的库是延迟加载的（Web 端独立 chunk）：先把 chunk 拉下来再打开。
    // Android 上没有 chunk 概念，这一步立即完成，行为与原来一致。
    await custom_courses_page.loadLibrary();
    if (!mounted) return;
    await custom_courses_page.openCustomCourseEditor(
      context,
      initialDayIndex: dayIndex,
      initialStartSection: startSection,
      initialWeeks: [viewModel.selectedWeek],
      useDialog: true,
    );
  }

  /// 下拉刷新：与个人页「重新同步课表与成绩」按钮走同一条通路
  /// （`LoginViewModel.resync`），即「用户主动发起」级别——不加随机前导延时，
  /// 课表、考试、成绩一起重新拉取一遍。
  ///
  /// 结果无论成败都给一句提示：下拉手势没有别的反馈渠道，而同步失败时界面
  /// 仍会继续展示本地缓存，不说的话看起来跟刷新成功一模一样。
  Future<void> _handleRefresh() async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('下拉刷新课表');
    void show(String message) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 2),
          ),
        );
    }

    // 已经有一轮同步在跑（冷启动自动同步、上一次下拉）时 resync 会直接返回，
    // 既没有新的成功也没有新的失败，不能当成「已更新」来提示。
    if (dependencies.login.isLoading) {
      show('正在同步中，请稍候');
      return;
    }
    // 本地没有账号密码（未登录 / 已退出）时无从同步，提示去登录页。
    if (!dependencies.login.hasSavedCredentials) {
      show('请先登录教务系统');
      return;
    }
    await dependencies.login.resync();
    if (!mounted) return;
    final error = dependencies.login.lastError;
    show(error == null ? '课表已同步' : '同步失败：$error');
  }

  Future<void> _openSemesterStartDateSettings() async {
    AppScope.of(context).diagnostics.addAction('打开设置', detail: '设置学期开始日期');
    // 周次推算全靠这个日期，进设置前先把取值规则说清楚（每学期提醒一次）。
    await remindSemesterStartRule(context, semester: viewModel.semesterName);
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: settings_page.loadLibrary,
      path: '/settings',
      builder: () => settings_page.SettingsPage(),
    );
  }

  Widget _buildViewModeSelector({double? width}) {
    return SizedBox(
      width: width ?? double.infinity,
      child: SegmentedButton<_ScheduleViewMode>(
        segments: const [
          ButtonSegment(
            value: _ScheduleViewMode.day,
            label: Text('日'),
            tooltip: '日视图',
          ),
          ButtonSegment(
            value: _ScheduleViewMode.week,
            label: Text('周'),
            tooltip: '周视图',
          ),
          ButtonSegment(
            value: _ScheduleViewMode.semester,
            label: Text('期'),
            tooltip: '整学期视图',
          ),
        ],
        expandedInsets: EdgeInsets.zero,
        selected: {_viewMode},
        showSelectedIcon: false,
        onSelectionChanged: (selection) {
          if (selection.isNotEmpty) {
            _changeViewMode(selection.first);
          }
        },
      ),
    );
  }

  Widget _buildStepButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    required bool compact,
  }) {
    // 与中间的「第 X 周」选择器同一套语言：无描边、同一层 state layer，
    // 颜色走 onPrimary 语义角色，不再各自硬编码白色。
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        foregroundColor: colorScheme.onPrimaryContainer,
        backgroundColor: colorScheme.onPrimaryContainer.withValues(alpha: 0.14),
        disabledForegroundColor: colorScheme.onPrimaryContainer.withValues(
          alpha: 0.38,
        ),
        disabledBackgroundColor: colorScheme.onPrimaryContainer.withValues(
          alpha: 0.06,
        ),
        minimumSize: Size(compact ? 38 : 42, compact ? 38 : 42),
        padding: EdgeInsets.zero,
      ),
      icon: Icon(icon, size: compact ? 20 : 22),
    );
  }

  Widget _buildWeekControls({
    required bool compact,
    required bool showLoginHint,
  }) {
    return Row(
      children: [
        _buildStepButton(
          icon: Icons.chevron_left_rounded,
          tooltip: '上一周',
          onPressed: showLoginHint ? null : () => _changeWeek(-1),
          compact: compact,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: WeekSelector(
            compact: compact,
            value: viewModel.selectedWeek,
            minWeek: ScheduleViewModel.minWeek,
            maxWeek: ScheduleViewModel.maxWeek,
            onChanged: showLoginHint
                ? null
                : (week) => _changeWeek(week - viewModel.selectedWeek),
          ),
        ),
        const SizedBox(width: 6),
        _buildStepButton(
          icon: Icons.chevron_right_rounded,
          tooltip: '下一周',
          onPressed: showLoginHint ? null : () => _changeWeek(1),
          compact: compact,
        ),
      ],
    );
  }

  Widget _buildDayControls(bool compact) {
    final date = viewModel.dateForDayIndex(_selectedDayIndex);
    final weekday = scheduleDays[_selectedDayIndex];
    final dateLabel = date == null
        ? weekday
        : '${date.month} 月 ${date.day} 日 · $weekday';

    return Row(
      children: [
        _buildStepButton(
          icon: Icons.chevron_left_rounded,
          tooltip: '前一天',
          onPressed: () => _moveDay(-1),
          compact: compact,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Container(
            height: compact ? 42 : 46,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.onPrimaryContainer.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(compact ? 12 : 14),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.onPrimaryContainer.withValues(alpha: 0.22),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  dateLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                    fontSize: compact ? 12 : 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '第 ${viewModel.selectedWeek} 周',
                  maxLines: 1,
                  style: TextStyle(
                    color: Theme.of(
                      context,
                    ).colorScheme.onPrimaryContainer.withValues(alpha: 0.78),
                    fontSize: compact ? 9 : 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        _buildStepButton(
          icon: Icons.chevron_right_rounded,
          tooltip: '后一天',
          onPressed: () => _moveDay(1),
          compact: compact,
        ),
        const SizedBox(width: 6),
        TextButton(
          onPressed: _jumpDayToToday,
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
            backgroundColor: Theme.of(
              context,
            ).colorScheme.onPrimaryContainer.withValues(alpha: 0.12),
            minimumSize: Size(compact ? 50 : 58, compact ? 38 : 42),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(compact ? 12 : 14),
            ),
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text('今天'),
        ),
      ],
    );
  }

  Widget _buildSemesterSummary(bool compact) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: compact ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.onPrimaryContainer.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(compact ? 12 : 14),
        border: Border.all(
          color: Theme.of(
            context,
          ).colorScheme.onPrimaryContainer.withValues(alpha: 0.22),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.calendar_view_month_rounded,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
            size: compact ? 17 : 18,
          ),
          const SizedBox(width: 8),
          Text(
            '全学期总览',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onPrimaryContainer,
              fontSize: compact ? 12 : 13,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '第 ${ScheduleViewModel.minWeek}-${ScheduleViewModel.maxWeek} 周',
            style: TextStyle(
              color: Theme.of(
                context,
              ).colorScheme.onPrimaryContainer.withValues(alpha: 0.76),
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final allCourses = [
          ...viewModel.scheduleCourses,
          ...viewModel.examCourses(),
        ];
        final visibleCourses = viewModel.visibleCourses(allCourses);
        final scheduleBackgroundBytes = viewModel.scheduleBackgroundBytes;
        final scheduleBackgroundOpacity = viewModel.scheduleBackgroundOpacity;
        final hasCachedOnlineSchedule =
            !viewModel.isLoggedIn && viewModel.hasLiveData;
        final showLoginHint = !viewModel.isLoggedIn && allCourses.isEmpty;
        final showEmptyHint = allCourses.isEmpty && !showLoginHint;
        final headerDates = _viewMode == _ScheduleViewMode.week
            ? viewModel.headerDates()
            : null;
        final highlightedDayIndex = _viewMode == _ScheduleViewMode.week
            ? viewModel.highlightedDayIndex()
            : null;
        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 420;
            final pagePadding = compact ? 4.0 : 6.0;
            final sectionGap = compact ? 10.0 : 12.0;
            final heroPadding = compact ? 12.0 : 16.0;
            final cardRadius = compact ? 22.0 : 28.0;
            final semesterLabel = viewModel.semesterName ?? '未知学期';
            final cardColor = AppColors.card(context);

            // 顶部信息区是页面 header，不是悬浮卡片：左右到屏幕边缘、顶部从
            // 最上沿开始绘制（状态栏 inset 由 RootPage 的 SafeArea 统一处理），
            // 只在底部收 16dp 的 Large 圆角。底色回到 primary 语义色，去掉
            // 装饰性渐变。页边距只作用于 header 下方的内容区。
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(heroPadding),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(16),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  viewModel.isLoggedIn
                                      ? semesterLabel
                                      : hasCachedOnlineSchedule
                                      ? '$semesterLabel（缓存）'
                                      : '本地自定义课表',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer
                                        .withValues(alpha: 0.72),
                                    fontSize: compact ? 14 : 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (viewModel.studentName != null) ...[
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      Tooltip(
                                        message: viewModel.hideStudentName
                                            ? '显示姓名'
                                            : '隐藏姓名',
                                        child: InkResponse(
                                          onTap: () {
                                            setState(() {
                                              viewModel.hideStudentName =
                                                  !viewModel.hideStudentName;
                                            });
                                            AppScope.of(
                                              context,
                                            ).diagnostics.addAction(
                                              viewModel.hideStudentName
                                                  ? '隐藏学号姓名'
                                                  : '显示学号姓名',
                                            );
                                          },
                                          radius: compact ? 14 : 16,
                                          containedInkWell: false,
                                          highlightShape: BoxShape.circle,
                                          child: Padding(
                                            padding: const EdgeInsets.all(1),
                                            child: Icon(
                                              viewModel.hideStudentName
                                                  ? Icons
                                                        .visibility_off_outlined
                                                  : Icons.visibility_outlined,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onPrimaryContainer
                                                  .withValues(alpha: 0.72),
                                              size: compact ? 15 : 16,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      Expanded(
                                        child: Text(
                                          viewModel.hideStudentName
                                              ? _maskValue(
                                                  viewModel.studentName!,
                                                )
                                              : viewModel.studentName!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onPrimaryContainer
                                                .withValues(alpha: 0.72),
                                            fontSize: compact ? 12 : 14,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: compact ? 132 : 156,
                            child: _buildViewModeSelector(
                              width: double.infinity,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      switch (_viewMode) {
                        _ScheduleViewMode.day => _buildDayControls(compact),
                        _ScheduleViewMode.week => _buildWeekControls(
                          compact: compact,
                          showLoginHint: showLoginHint,
                        ),
                        _ScheduleViewMode.semester => _buildSemesterSummary(
                          compact,
                        ),
                      },
                      if (showLoginHint) ...[
                        const SizedBox(height: 10),
                        Text(
                          '当前未登录，可在应用中添加自定义课程。',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer
                                .withValues(alpha: 0.72),
                          ),
                        ),
                      ] else if (hasCachedOnlineSchedule) ...[
                        const SizedBox(height: 10),
                        if (viewModel.isSyncing)
                          Row(
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimaryContainer
                                      .withValues(alpha: 0.72),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '正在尝试从远程获取最新课表…',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          Text(
                            '账号未登录，显示缓存内容',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onPrimaryContainer
                                  .withValues(alpha: 0.72),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      pagePadding,
                      sectionGap,
                      pagePadding,
                      pagePadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!viewModel.hasSemesterStartDate)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: OutlinedButton.icon(
                              onPressed: _openSemesterStartDateSettings,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primaryDeep,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                              ),
                              icon: const Icon(
                                Icons.event_available_rounded,
                                size: 18,
                              ),
                              label: const Text('设置开学日期'),
                            ),
                          ),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(cardRadius),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.shadow(context),
                                  blurRadius: 20,
                                  offset: Offset(0, 12),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(cardRadius),
                              child: showLoginHint
                                  ? _SchedulePlaceholder(
                                      icon: Icons.lock_outline_rounded,
                                      title: '请先登录教务系统',
                                      message: '登录成功后显示当前周课表。',
                                      backgroundOverlay:
                                          scheduleBackgroundBytes != null,
                                      onRefresh: _handleRefresh,
                                    )
                                  : showEmptyHint
                                  ? _SchedulePlaceholder(
                                      icon: Icons.calendar_month_outlined,
                                      title: '暂无课表数据',
                                      message: '当前账号还没有同步到课表内容，请稍后重新同步。',
                                      backgroundOverlay:
                                          scheduleBackgroundBytes != null,
                                      onRefresh: _handleRefresh,
                                    )
                                  : _viewMode != _ScheduleViewMode.day
                                  ? GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onHorizontalDragEnd: (details) {
                                        if (viewModel.showWholeSemester) {
                                          return;
                                        }
                                        final velocity =
                                            details.primaryVelocity ?? 0;
                                        if (velocity.abs() < 250) {
                                          return;
                                        }
                                        _changeWeek(velocity < 0 ? 1 : -1);
                                      },
                                      child: ScheduleGrid(
                                        days: scheduleDays,
                                        headerDates: headerDates,
                                        highlightedDayIndex:
                                            highlightedDayIndex,
                                        times: scheduleTimes,
                                        endTimes: scheduleEndTimes,
                                        courses: visibleCourses,
                                        // 整学期视图没有单一周次，此时备注按“全部周次”处理。
                                        currentWeek: viewModel.showWholeSemester
                                            ? null
                                            : viewModel.selectedWeek,
                                        onEmptySlotLongPress:
                                            _openCustomCourseEditorAtSlot,
                                        backgroundImageBytes:
                                            scheduleBackgroundBytes,
                                        backgroundImageOpacity:
                                            scheduleBackgroundOpacity,
                                        onRefresh: _handleRefresh,
                                        transitionKey: viewModel.selectedWeek,
                                        transitionDirection:
                                            viewModel.weekTransitionDirection,
                                      ),
                                    )
                                  : GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onHorizontalDragEnd: (details) {
                                        final velocity =
                                            details.primaryVelocity ?? 0;
                                        if (velocity.abs() < 250) {
                                          return;
                                        }
                                        _moveDay(velocity < 0 ? 1 : -1);
                                      },
                                      child: DayScheduleView(
                                        courses: visibleCourses
                                            .where(
                                              (course) =>
                                                  course.dayIndex ==
                                                  _selectedDayIndex,
                                            )
                                            .toList(growable: false),
                                        date: viewModel.dateForDayIndex(
                                          _selectedDayIndex,
                                        ),
                                        dayIndex: _selectedDayIndex,
                                        currentWeek: viewModel.selectedWeek,
                                        onRefresh: _handleRefresh,
                                        onCourseTap: (course) =>
                                            showCourseDetailsSheet(
                                              context,
                                              course: course,
                                              courses: visibleCourses,
                                              days: scheduleDays,
                                              times: scheduleTimes,
                                              endTimes: scheduleEndTimes,
                                              currentWeek:
                                                  viewModel.selectedWeek,
                                            ),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _maskValue(String value) {
    if (value.isEmpty) {
      return '';
    }
    return List.filled(value.length, '*').join();
  }
}

class _SchedulePlaceholder extends StatelessWidget {
  const _SchedulePlaceholder({
    required this.icon,
    required this.title,
    required this.message,
    required this.backgroundOverlay,
    required this.onRefresh,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool backgroundOverlay;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: backgroundOverlay ? AppColors.scheduleOverlay(context) : null,
      // 占位内容本身不可滚动，这里补一层「只能下拉」的滚动视图：高度撑满卡片
      // 以便内容继续垂直居中，下拉产生的 overscroll 交给 RefreshIndicator。
      child: RefreshIndicator(
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 42, color: AppColors.primaryDeep),
                        const SizedBox(height: 14),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
