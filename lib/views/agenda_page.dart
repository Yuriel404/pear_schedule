import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/a11y_announce.dart';
import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/motion_spec.dart';
import '../models/agenda_day_data.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';
import '../models/agenda_view_mode.dart';
import '../models/agenda_schedule_link.dart';
import '../models/course_block_data.dart';
import '../repositories/feature_guide_store.dart';
import '../viewmodels/agenda_view_model.dart';
import '../widgets/agenda_calendar_header.dart';
import '../widgets/agenda_course_sheet.dart';
import '../widgets/agenda_editor_sheet.dart';
import '../widgets/agenda_month_view.dart';
import '../widgets/agenda_quick_add_sheet.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/day_agenda_view.dart';
import '../widgets/feature_guide_overlay.dart';
import '../widgets/reminder_permission_banner.dart';

/// 日程页：日时间轴、月历 + 选中日清单、分组清单。
///
/// 周视图由原课表页承载：顶部分段里的「周」只负责切回原课表标签，不在
/// 日程页内再维护第二套周 / 三日网格。时间轴与周条、月历、日期选择器和
/// 通知跳转共用 [AgendaViewModel.selectedDate] 作为唯一日期源。
class AgendaPage extends StatefulWidget {
  const AgendaPage({super.key});

  @override
  State<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends State<AgendaPage> {
  /// 日分页与周分页的基准。向前翻到 0 页分别约合 27 年、96 年，足够覆盖
  /// 日期选择器的范围，同时保留向两端无限滑动的空间。
  static const int _dayHomePage = 10000;
  static const int _weekHomePage = 10000;

  PageController? _dayController;
  PageController? _weekController;

  /// 基准日的 UTC 纪元日序号，避免夏令时造成 `inDays` 误差。
  int? _dayAnchor;
  int? _weekAnchor;

  /// 当前可见的日页 / 周页。
  int _dayPage = _dayHomePage;
  int _weekPage = _weekHomePage;

  AgendaViewModel? _agenda;
  DateTime? _lastSyncedDate;

  _AgendaListFilter _listFilter = _AgendaListFilter.all;
  String _listCourseKey = '';

  /// 首次引导：日视图长按拖动选择时间段。
  final Map<int, GlobalKey> _dayRangeGuideKeys = <int, GlobalKey>{};
  GlobalKey _dayRangeGuideKeyFor(int page) =>
      _dayRangeGuideKeys.putIfAbsent(page, GlobalKey.new);
  bool _showDayRangeGuide = false;
  bool _dayRangeGuideChecked = false;

  /// 本次构建内按日期缓存看板数据：月历相邻月份、选中日清单会重复请求同一天。
  Map<int, AgendaDayData>? _dayDataCache;

  /// 控制器尚未挂到树上（处于清单视图）时暂存的同步请求。
  bool _pendingDaySync = false;
  bool _pendingWeekSync = false;
  bool _controllerSyncScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_dayController != null) return;
    final agenda = AppScope.of(context).agenda;
    final date = AgendaEntry.dayOnly(agenda.selectedDate);
    final day = _epochDay(date);
    _dayAnchor = day;
    _weekAnchor = day - (date.weekday - 1);
    _dayPage = _dayHomePage;
    _weekPage = _weekHomePage;
    _dayController = PageController(initialPage: _dayHomePage);
    _weekController = PageController(initialPage: _weekHomePage);
    _agenda = agenda;
    _lastSyncedDate = date;
    agenda.addListener(_syncToSelectedDate);
    unawaited(_maybeShowDayRangeGuide());
  }

  @override
  void dispose() {
    _agenda?.removeListener(_syncToSelectedDate);
    _dayController?.dispose();
    _weekController?.dispose();
    super.dispose();
  }

  Future<void> _maybeShowDayRangeGuide() async {
    if (_dayRangeGuideChecked || !mounted) return;
    _dayRangeGuideChecked = true;
    final scope = AppScope.of(context);
    final seen = await scope.featureGuides.hasSeen(
      FeatureGuideStore.agendaDayRange,
    );
    if (!mounted || seen) return;
    setState(() => _showDayRangeGuide = true);
  }

  Future<void> _finishDayRangeGuide() async {
    await AppScope.of(context).featureGuides.markSeen(
      FeatureGuideStore.agendaDayRange,
    );
    if (!mounted) return;
    setState(() => _showDayRangeGuide = false);
  }

  // ── 日期 ↔ 分页序号 ────────────────────────────────────────────────

  static int _epochDay(DateTime date) {
    final day = AgendaEntry.dayOnly(date);
    return DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
  }

  static DateTime _dateFromEpochDay(int days) {
    final utc = DateTime.fromMillisecondsSinceEpoch(
      days * Duration.millisecondsPerDay,
      isUtc: true,
    );
    return DateTime(utc.year, utc.month, utc.day);
  }

  int _pageOfDay(DateTime date) => _dayHomePage + _epochDay(date) - _dayAnchor!;

  DateTime _dayOfPage(int page) =>
      _dateFromEpochDay(_dayAnchor! + page - _dayHomePage);

  int _pageOfWeek(DateTime date) =>
      _weekHomePage +
      ((_epochDay(date) - (date.weekday - 1) - _weekAnchor!) ~/ 7);

  DateTime _weekStartOfPage(int page) =>
      _dateFromEpochDay(_weekAnchor! + (page - _weekHomePage) * 7);

  // ── 日期同步 ──────────────────────────────────────────────────────

  /// 选中日期一变，日页与周条一起跟上。
  ///
  /// 用户滑日时 [_dayPage] 已先更新，所以这里不会再次驱动日分页；用户滑周条
  /// 时 [_weekPage] 已先更新，也不会重复驱动周分页。来自日期选择器、通知、
  /// 「今天」和日清单点选的跳转则由这里驱动。
  void _syncToSelectedDate() {
    final agenda = _agenda;
    if (agenda == null) return;
    final date = AgendaEntry.dayOnly(agenda.selectedDate);
    final last = _lastSyncedDate;
    if (last != null && AgendaEntry.isSameDay(last, date)) return;
    _lastSyncedDate = date;
    if (!mounted) return;

    final targetDay = _pageOfDay(date);
    final targetWeek = _pageOfWeek(date);
    final dayChanged = _dayPage != targetDay;
    final weekChanged = _weekPage != targetWeek;
    if (dayChanged) _dayPage = targetDay;
    if (weekChanged) _weekPage = targetWeek;
    if (dayChanged || weekChanged) setState(() {});
    if (dayChanged || weekChanged) {
      _queueControllerSync(day: dayChanged, week: weekChanged);
    }
  }

  /// 把控制器对齐到最新页号；控件尚未挂载时保留请求，等切回时间轴再执行。
  void _queueControllerSync({bool day = false, bool week = false}) {
    if (day) _pendingDaySync = true;
    if (week) _pendingWeekSync = true;
    if (_controllerSyncScheduled) return;
    _controllerSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controllerSyncScheduled = false;
      if (!mounted) return;
      _flushControllerSync();
    });
  }

  void _flushControllerSync() {
    final dayController = _dayController;
    final weekController = _weekController;
    if (_pendingDaySync && dayController != null) {
      _pendingDaySync = false;
      _moveController(dayController, _dayPage);
    }
    if (_pendingWeekSync && weekController != null) {
      _pendingWeekSync = false;
      _moveController(weekController, _weekPage);
    }
  }

  void _moveController(PageController controller, int target) {
    if (!controller.hasClients) {
      // 清单视图下控制器没有挂载：保留待同步标记，切回时间轴时再补。
      if (identical(controller, _dayController)) {
        _pendingDaySync = true;
      } else {
        _pendingWeekSync = true;
      }
      return;
    }
    final current = controller.page?.round();
    if (current == target) return;
    final reduceMotion = MotionSpec.reduced(context);
    if (!reduceMotion && current != null && (target - current).abs() <= 1) {
      unawaited(
        controller.animateToPage(
          target,
          duration: MotionSpec.state,
          curve: MotionSpec.decelerate,
        ),
      );
      return;
    }
    controller.jumpToPage(target);
  }

  /// 用户横向滑动时间轴，落到某一天。
  void _onDayPageChanged(int page) {
    if (_dayPage != page) setState(() => _dayPage = page);
    final agenda = _agenda;
    if (agenda == null) return;
    final date = _dayOfPage(page);
    if (AgendaEntry.isSameDay(date, agenda.selectedDate)) return;
    agenda.selectDate(date);
    _announceDate(agenda, date);
  }

  /// 用户横向滑动周条：保留当前选中的星期几，跳到可见周的对应一天。
  void _onWeekPageChanged(int page) {
    if (_weekPage != page) setState(() => _weekPage = page);
    final agenda = _agenda;
    if (agenda == null) return;
    final selected = agenda.selectedDate;
    // 程序化对齐（点某天、回到今天、日期选择器）不改选中日期。
    if (_pageOfWeek(selected) == page) return;
    final date = _dateFromEpochDay(
      _weekAnchor! + (page - _weekHomePage) * 7 + (selected.weekday - 1),
    );
    agenda.selectDate(date);
    _announceDate(agenda, date);
  }

  void _announceDate(AgendaViewModel viewModel, DateTime date) {
    final today = AgendaEntry.isSameDay(date, viewModel.today);
    final weekday = kAgendaWeekdayLabels[date.weekday - 1];
    announceForA11y(
      context,
      '${date.month} 月 ${date.day} 日 周$weekday${today ? '，今天' : ''}',
    );
  }

  // ── 日期动作 ──────────────────────────────────────────────────────

  void _shiftSelectedDay(AgendaViewModel viewModel, int delta) {
    viewModel.shiftDay(delta);
    _announceDate(viewModel, viewModel.selectedDate);
  }

  void _goToToday(AgendaViewModel viewModel) {
    if (AgendaEntry.isSameDay(viewModel.selectedDate, viewModel.today)) return;
    viewModel.goToToday();
    _announceDate(viewModel, viewModel.selectedDate);
  }

  void _handleDayShortcut(AgendaViewModel viewModel, int delta) {
    if (viewModel.viewMode == AgendaViewMode.grouped) return;
    _shiftSelectedDay(viewModel, delta);
  }

  void _handleTodayShortcut(AgendaViewModel viewModel) {
    if (viewModel.viewMode == AgendaViewMode.grouped) return;
    _goToToday(viewModel);
  }

  /// 月导航箭头按当前视图的步长移动：日视图 ±1 天，月视图 ±1 个月
  /// （同号日期，月末自动落到当月最后一天）。
  void _shiftViewRange(AgendaViewModel viewModel, int direction) {
    switch (viewModel.viewMode) {
      case AgendaViewMode.timeline:
        _shiftSelectedDay(viewModel, direction);
      case AgendaViewMode.month:
        final selected = viewModel.selectedDate;
        final totalMonths =
            selected.year * 12 + (selected.month - 1) + direction;
        final year = totalMonths ~/ 12;
        final month = totalMonths % 12 + 1;
        final lastDay = DateTime(year, month + 1, 0).day;
        viewModel.selectDate(
          DateTime(
            year,
            month,
            selected.day <= lastDay ? selected.day : lastDay,
          ),
        );
        _announceDate(viewModel, viewModel.selectedDate);
      case AgendaViewMode.grouped:
        return;
    }
  }

  String _monthLabel(AgendaViewModel viewModel) {
    final selected = viewModel.selectedDate;
    return '${selected.year} 年 ${selected.month} 月';
  }

  String _previousRangeLabel(AgendaViewMode mode) => switch (mode) {
    AgendaViewMode.timeline => '前一天',
    AgendaViewMode.month => '上个月',
    AgendaViewMode.grouped => '向前',
  };

  String _nextRangeLabel(AgendaViewMode mode) => switch (mode) {
    AgendaViewMode.timeline => '后一天',
    AgendaViewMode.month => '下个月',
    AgendaViewMode.grouped => '向后',
  };

  /// 周视图仍由原课表页承载：选中目标周、切回课表标签并退出当前日程路由。
  void _openWeekSchedule(AgendaViewModel viewModel) {
    final dependencies = AppScope.of(context);
    dependencies.schedule.requestWeekView(viewModel.selectedDate);
    dependencies.diagnostics.addAction('从日程打开周课表');
    dependencies.root.selectTab(1);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _setViewMode(AgendaViewModel viewModel, AgendaViewMode mode) {
    if (viewModel.viewMode == mode) return;
    unawaited(viewModel.setViewMode(mode));
    setState(() {});
    if (mode == AgendaViewMode.timeline) {
      // 非日视图期间日 / 周控制器没有挂载，切回后立即补齐页号。
      _queueControllerSync(day: true, week: true);
    }
  }

  // ── 页面构建 ──────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    final viewModel = dependencies.agenda;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _handleDayShortcut(viewModel, -1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _handleDayShortcut(viewModel, 1),
        const SingleActivator(LogicalKeyboardKey.keyT): () =>
            _handleTodayShortcut(viewModel),
        const SingleActivator(LogicalKeyboardKey.keyN): () =>
            unawaited(_showCreate()),
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, child) {
            // 每次数据或选中日变化都重新取数，同一次构建里的重复日期复用结果。
            _dayDataCache = <int, AgendaDayData>{};
            final grouped = viewModel.viewMode == AgendaViewMode.grouped;
            return Scaffold(
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              appBar: _buildAppBar(context, viewModel),
              floatingActionButton: FloatingActionButton(
                tooltip: '创建日程或待办',
                onPressed: _showCreate,
                backgroundColor: AppColors.accentButtonSurface(context),
                foregroundColor: Colors.white,
                child: const Icon(Icons.add_rounded),
              ),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: _buildModeRow(context, viewModel, grouped: grouped),
                  ),
                  const ReminderPermissionBanner(),
                  if (grouped)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: _buildGroupedList(viewModel),
                      ),
                    )
                  else
                    Expanded(child: _buildCalendarBody(context, viewModel)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    AgendaViewModel viewModel,
  ) {
    return AppBar(
      title: Text(
        '日程',
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary(context),
        ),
      ),
      centerTitle: false,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      actions: [
        PopupMenuButton<int>(
          tooltip: '更多操作',
          icon: Icon(
            Icons.more_horiz_rounded,
            color: AppColors.textSecondary(context),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          onSelected: (value) {
            switch (value) {
              case 0:
                viewModel.showCompleted = !viewModel.showCompleted;
              case 1:
                unawaited(_clearCompleted(viewModel));
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem<int>(
              value: 0,
              child: Text(viewModel.showCompleted ? '隐藏已完成' : '显示已完成'),
            ),
            const PopupMenuItem<int>(value: 1, child: Text('清空已完成')),
          ],
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  /// 视图切换一行：左侧可横向滚动的五段视图选择；月视图右侧是密度菜单，
  /// 清单模式右侧提示已完成是否可见。
  Widget _buildModeRow(
    BuildContext context,
    AgendaViewModel viewModel, {
    required bool grouped,
  }) {
    final isMonth = viewModel.viewMode == AgendaViewMode.month;
    final density = viewModel.calendarDensity;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: AgendaViewModeSwitch(
                value: viewModel.viewMode,
                onChanged: (mode) => _setViewMode(viewModel, mode),
                onOpenWeek: () => _openWeekSchedule(viewModel),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (isMonth)
          PopupMenuButton<AgendaCalendarDensity>(
            key: const ValueKey('agenda-density-menu'),
            tooltip: '月视图密度：${density.label}',
            initialValue: density,
            onSelected: (value) =>
                unawaited(viewModel.setCalendarDensity(value)),
            icon: Icon(
              density == AgendaCalendarDensity.compact
                  ? Icons.grid_view_rounded
                  : Icons.calendar_view_month_rounded,
              size: 21,
              color: AppColors.textSecondary(context),
            ),
            itemBuilder: (context) => [
              for (final option in AgendaCalendarDensity.values)
                PopupMenuItem<AgendaCalendarDensity>(
                  key: ValueKey('agenda-density-${option.name}'),
                  value: option,
                  child: Row(
                    children: [
                      Icon(
                        option == density
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 18,
                        color: option == density
                            ? AppColors.navSelected(context)
                            : AppColors.textSecondary(context),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        option.label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: option == density
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          )
        else if (grouped && viewModel.showCompleted)
          SizedBox(
            width: 64,
            child: Text(
              '含已完成',
              maxLines: 1,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCalendarBody(BuildContext context, AgendaViewModel viewModel) {
    return switch (viewModel.viewMode) {
      AgendaViewMode.timeline => _buildTimeline(context, viewModel),
      AgendaViewMode.month => _buildMonthView(context, viewModel),
      AgendaViewMode.grouped => const SizedBox.shrink(),
    };
  }

  /// 日历模式共用的月导航卡片；日视图在下面挂周条，其余视图只显示导航。
  Widget _buildCalendarHeader(
    BuildContext context,
    AgendaViewModel viewModel, {
    required String label,
    Widget? below,
  }) {
    final selected = viewModel.selectedDate;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: AppColors.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            color: AppColors.divider(context).withValues(alpha: 0.65),
            width: 0.8,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.fromLTRB(8, 4, 8, below == null ? 4 : 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AgendaMonthNavigation(
                label: label,
                isToday: AgendaEntry.isSameDay(selected, viewModel.today),
                previousLabel: _previousRangeLabel(viewModel.viewMode),
                nextLabel: _nextRangeLabel(viewModel.viewMode),
                onPreviousDay: () => _shiftViewRange(viewModel, -1),
                onNextDay: () => _shiftViewRange(viewModel, 1),
                onToday: () => _goToToday(viewModel),
                onPickDate: _pickDate,
              ),
              if (below != null) ...[const SizedBox(height: 2), below],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimeline(BuildContext context, AgendaViewModel viewModel) {
    final selected = viewModel.selectedDate;
    final today = viewModel.today;
    final unscheduled = viewModel.unscheduledEntries;
    final weekStart = _weekStartOfPage(_weekPage);
    final weekStrip = SizedBox(
      height: agendaWeekStripHeight(context),
      child: PageView.builder(
        key: const ValueKey('agenda-week-pager'),
        controller: _weekController,
        onPageChanged: _onWeekPageChanged,
        itemBuilder: (context, page) {
          final start = _weekStartOfPage(page);
          return AgendaWeekStrip(
            weekStart: start,
            selectedDate: selected,
            today: today,
            activeCounts: _activeCountsForWeek(viewModel, start),
            onSelectDate: (date) {
              if (AgendaEntry.isSameDay(date, viewModel.selectedDate)) return;
              viewModel.selectDate(date);
              _announceDate(viewModel, date);
            },
          );
        },
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCalendarHeader(
          context,
          viewModel,
          label: agendaMonthLabel(weekStart),
          below: weekStrip,
        ),
        const SizedBox(height: 8),
        if (unscheduled.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildUnscheduledBar(unscheduled),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: PageView.builder(
            key: const ValueKey('agenda-day-pager'),
            controller: _dayController,
            onPageChanged: _onDayPageChanged,
            allowImplicitScrolling: true,
            itemBuilder: (context, page) =>
                _buildDayPage(context, viewModel, page),
          ),
        ),
      ],
    );
  }

  Widget _buildMonthView(BuildContext context, AgendaViewModel viewModel) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCalendarHeader(context, viewModel, label: _monthLabel(viewModel)),
        const SizedBox(height: 6),
        Expanded(
          child: AgendaMonthView(
            selectedDate: viewModel.selectedDate,
            today: viewModel.today,
            density: viewModel.calendarDensity,
            loader: (date) => _dayDataFor(viewModel, date),
            showCompleted: viewModel.showCompleted,
            onSelectDate: (date) {
              if (AgendaEntry.isSameDay(date, viewModel.selectedDate)) return;
              viewModel.selectDate(date);
              _announceDate(viewModel, date);
            },
            onOpenDayView: () =>
                _setViewMode(viewModel, AgendaViewMode.timeline),
            onEntryTap: (entry) => _openEditor(entry, allowDelete: true),
            onEntryToggle: (entry) => viewModel.toggleDone(entry.id),
            onCourseTap: _showCourseSheetFor,
          ),
        ),
      ],
    );
  }

  AgendaDayData _dayDataFor(AgendaViewModel viewModel, DateTime date) {
    final day = AgendaEntry.dayOnly(date);
    final cache = _dayDataCache ??= <int, AgendaDayData>{};
    return cache.putIfAbsent(
      _epochDay(day),
      () => AgendaDayData(
        date: day,
        timedEntries: viewModel.timedEntriesOn(day),
        allDayEntries: viewModel.allDayEntriesOn(day),
        previousNightEntries: viewModel.previousNightEntriesOn(day),
        courses: _coursesOn(context, day),
      ),
    );
  }

  /// 周条上的负载圆点：只数未完成待办和个人日程，已完成待办不再占一个点。
  List<int> _activeCountsForWeek(AgendaViewModel viewModel, DateTime start) {
    final counts = List<int>.filled(7, 0);
    final startDay = _epochDay(start);
    final end = _dateFromEpochDay(startDay + 6);
    for (final entry in viewModel.entriesBetween(start, end)) {
      final date = entry.date;
      if (date == null || (entry.isTodo && entry.done)) continue;
      final index = _epochDay(date) - startDay;
      if (index >= 0 && index < 7) counts[index] += 1;
    }
    return counts;
  }

  /// 单日页按自己的日期取数，相邻页在滑入前就显示正确内容。
  Widget _buildDayPage(
    BuildContext context,
    AgendaViewModel viewModel,
    int page,
  ) {
    final date = _dayOfPage(page);
    final timed = viewModel.timedEntriesOn(date);
    final allDay = viewModel.allDayEntriesOn(date);
    final courses = _coursesOn(context, date);
    final eventCount =
        timed.where((entry) => entry.isEvent).length +
        allDay.where((entry) => entry.isEvent).length;
    final dayTodos = [
      for (final entry in [...timed, ...allDay])
        if (entry.isTodo) entry,
    ];
    final todoCount = dayTodos.length;
    final todoDoneCount = dayTodos.where((entry) => entry.done).length;
    final dateKey = AgendaEntry.formatDateKey(date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AgendaDayHeading(
            date: date,
            today: viewModel.today,
            eventCount: eventCount,
            todoCount: todoCount,
            todoDoneCount: todoDoneCount,
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Stack(
              children: [
                Positioned.fill(
                  child: KeyedSubtree(
                    key: _dayRangeGuideKeyFor(page),
                    child: DayAgendaView(
                      key: ValueKey('agenda-day-view-$dateKey'),
                      date: date,
                      courses: courses,
                      timedEntries: timed,
                      allDayEntries: allDay,
                      previousNightEntries: viewModel.previousNightEntriesOn(
                        date,
                      ),
                      onEntryTap: (entry) =>
                          _openEditor(entry, allowDelete: true),
                      onEntryToggle: (entry) =>
                          viewModel.toggleDone(entry.id),
                      onEntryRescheduled: _rescheduleEntry,
                      onCourseTap: _showCourseSheetFor,
                      onEmptySlotTap: (minute) => _openEditor(
                        viewModel.draftEvent(date: date, startMinute: minute),
                      ),
                      onEmptyRangeSelected: (start, end) => _openEditor(
                        viewModel
                            .draftEvent(date: date, startMinute: start)
                            .copyWith(endMinute: end),
                      ),
                      onEmptyAllDayTap: () => _openEditor(
                        viewModel.draftEvent(date: date).copyWith(allDay: true),
                      ),
                      onAddTodo: () => _addTodoOn(viewModel, date),
                      overdueTodos: AgendaEntry.isSameDay(date, viewModel.today)
                          ? viewModel.overdueTodoEntries
                          : const [],
                      highlightEntryId: viewModel.highlightEntryId,
                      bottomObstruction: 72,
                      showCompleted: viewModel.showCompleted,
                    ),
                  ),
                ),
                if (_showDayRangeGuide && page == _dayPage)
                  Positioned.fill(
                    child: FeatureGuideOverlay(
                      steps: [
                        FeatureGuideStep(
                          targetKey: _dayRangeGuideKeyFor(page),
                          title: '长按拖动选择时间段',
                          description: '在空白时间处长按并拖动，可快速选择开始和结束时间。',
                          highlightFraction: 0.28,
                        ),
                      ],
                      onFinished: () => unawaited(_finishDayRangeGuide()),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 分组清单：今天、本周、更晚、未安排、已完成。
  Widget _buildGroupedList(AgendaViewModel viewModel) {
    final allGroups = viewModel.buildGroups();
    if (allGroups.isEmpty) {
      return _AgendaEmptyState(onCreate: _showCreate);
    }
    final courses = <String, String>{};
    for (final entry in viewModel.entries) {
      if (entry.courseKey.isNotEmpty && entry.courseTitle.isNotEmpty) {
        courses[entry.courseKey] = entry.courseTitle;
      }
    }
    final sortedCourses = courses.entries.toList()
      ..sort((left, right) => left.value.compareTo(right.value));
    final groups = [
      for (final group in allGroups)
        AgendaGroupData(
          group.group,
          group.entries.where(_matchesListFilter).toList(),
        ),
    ].where((group) => group.entries.isNotEmpty).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildListFilters(viewModel, sortedCourses),
        Expanded(
          child: groups.isEmpty
              ? _buildFilteredEmpty()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 96),
                  children: [
                    for (final group in groups) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
                        child: Row(
                          children: [
                            Text(
                              group.label,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: group.group == AgendaGroup.overdue
                                    ? AppColors.danger(context)
                                    : AppColors.textPrimary(context),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.cardSoft(context),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${group.entries.length}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: group.group == AgendaGroup.overdue
                                      ? AppColors.danger(context)
                                      : AppColors.textSecondary(context),
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (group.group == AgendaGroup.overdue)
                              TextButton(
                                onPressed: () => _shiftOverdue(viewModel),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.danger(context),
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  '全部顺延至今天',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                          ],
                        ),
                      ),
                      for (final entry in group.entries)
                        _GroupedRow(
                          entry: entry,
                          overdueDays: group.group == AgendaGroup.overdue
                              ? viewModel.today
                                    .difference(
                                      AgendaEntry.dayOnly(entry.date!),
                                    )
                                    .inDays
                              : null,
                          onTap: () => _openEditor(entry, allowDelete: true),
                          onToggle: entry.isTodo
                              ? () => viewModel.toggleDone(entry.id)
                              : null,
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  bool _matchesListFilter(AgendaEntry entry) {
    if (_listCourseKey.isNotEmpty && entry.courseKey != _listCourseKey) {
      return false;
    }
    return switch (_listFilter) {
      _AgendaListFilter.all => true,
      _AgendaListFilter.todo => entry.isTodo,
      _AgendaListFilter.event => entry.isEvent,
    };
  }

  Widget _buildListFilters(
    AgendaViewModel viewModel,
    List<MapEntry<String, String>> courses,
  ) {
    var selectedCourse = '全部课程';
    if (_listCourseKey.isNotEmpty) {
      selectedCourse = '所选课程';
      for (final entry in courses) {
        if (entry.key == _listCourseKey) {
          selectedCourse = entry.value;
          break;
        }
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ListFilterChip(
                    key: const ValueKey('agenda-list-filter-all'),
                    label: '全部',
                    selected: _listFilter == _AgendaListFilter.all,
                    onTap: () =>
                        setState(() => _listFilter = _AgendaListFilter.all),
                  ),
                  const SizedBox(width: 6),
                  _ListFilterChip(
                    key: const ValueKey('agenda-list-filter-todo'),
                    label: '待办',
                    selected: _listFilter == _AgendaListFilter.todo,
                    onTap: () =>
                        setState(() => _listFilter = _AgendaListFilter.todo),
                  ),
                  const SizedBox(width: 6),
                  _ListFilterChip(
                    key: const ValueKey('agenda-list-filter-event'),
                    label: '日程',
                    selected: _listFilter == _AgendaListFilter.event,
                    onTap: () =>
                        setState(() => _listFilter = _AgendaListFilter.event),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            key: const ValueKey('agenda-list-course-filter'),
            tooltip: '按课程筛选',
            initialValue: _listCourseKey,
            onSelected: (value) => setState(() => _listCourseKey = value),
            itemBuilder: (context) => [
              const PopupMenuItem<String>(value: '', child: Text('全部课程')),
              for (final course in courses)
                PopupMenuItem<String>(
                  value: course.key,
                  child: Text(
                    course.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.school_outlined,
                    size: 14,
                    color: AppColors.textSecondary(context),
                  ),
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 88),
                    child: Text(
                      selectedCourse,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 16,
                    color: AppColors.textSecondary(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilteredEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.filter_list_off_rounded,
            size: 28,
            color: AppColors.textSecondary(context),
          ),
          const SizedBox(height: 8),
          Text(
            '当前筛选没有条目',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => setState(() {
              _listFilter = _AgendaListFilter.all;
              _listCourseKey = '';
            }),
            child: const Text('清除筛选'),
          ),
        ],
      ),
    );
  }

  /// 一键把逾期条目顺延到今天，带撤销。
  Future<void> _shiftOverdue(AgendaViewModel viewModel) async {
    final shifted = await viewModel.shiftOverdueToToday();
    if (!mounted || shifted == 0) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已顺延 $shifted 条到今天'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () => viewModel.undoOverdueShift(),
          ),
        ),
      );
  }

  /// 保存到别的日期时的提示，带「查看」跳转。
  void _showMovedSnack(AgendaViewModel viewModel, DateTime date) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    AppToast.showOn(
      messenger,
      '已保存至 ${date.month} 月 ${date.day} 日',
      action: SnackBarAction(
        label: '查看',
        onPressed: () => viewModel.selectDate(date),
      ),
    );
  }

  Widget _buildUnscheduledBar(List<AgendaEntry> entries) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Text(
            '未安排',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  return ActionChip(
                    label: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _openEditor(entry, allowDelete: true),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: AppColors.card(context),
                    side: BorderSide.none,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final viewModel = AppScope.of(context).agenda;
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: viewModel.selectedDate,
      firstDate: DateTime(today.year - 2),
      lastDate: DateTime(today.year + 5),
      helpText: '选择日期',
    );
    if (picked == null || !mounted) return;
    viewModel.selectDate(picked);
    _announceDate(viewModel, viewModel.selectedDate);
  }

  /// 唯一的创建入口：快速输入为主，面板里的「手动填写」进入完整编辑器。
  Future<void> _showCreate() async {
    final viewModel = AppScope.of(context).agenda;
    final entry = await pickAgendaCreationEntry(
      context,
      defaultDate: viewModel.selectedDate,
      courseOptions: _courseOptions(),
    );
    if (entry == null || !mounted) return;
    await _saveCreatedEntry(entry);
  }

  Future<void> _addTodoOn(AgendaViewModel viewModel, DateTime date) async {
    final entry = await pickAgendaCreationEntry(
      context,
      initialKind: AgendaEntryKind.todo,
      defaultDate: date,
      courseOptions: _courseOptions(),
    );
    if (entry == null || !mounted) return;
    await _saveCreatedEntry(entry);
  }

  Future<void> _saveCreatedEntry(AgendaEntry entry) async {
    final viewModel = AppScope.of(context).agenda;
    try {
      final saved = await viewModel.save(entry);
      if (!mounted) return;
      if (saved.movedToOtherDay && saved.date != null) {
        _showMovedSnack(viewModel, saved.date!);
        return;
      }
      _snack(entry.isTodo ? '已保存待办' : '已保存日程');
    } on FormatException catch (error) {
      _snack(error.message);
    }
  }

  /// 拖拽改变时间 / 日期 / 时长后写库；重复日程只移动本次，并给出撤销。
  Future<void> _rescheduleEntry(
    AgendaEntry entry,
    DateTime date,
    int startMinute,
    int endMinute,
  ) async {
    final viewModel = AppScope.of(context).agenda;
    final change = await viewModel.rescheduleEntry(
      entry,
      date: date,
      startMinute: startMinute,
      endMinute: endMinute,
    );
    if (change == null || !mounted) return;
    final target = change.after.date ?? date;
    final scope = change.isDetachedInstance ? '本次' : '';
    final what = entry.isTodo ? '待办' : '日程';
    _snackWithUndo(
      '已移动$scope$what到 ${target.month} 月 ${target.day} 日 '
      '${AgendaEntry.formatMinute(change.after.startMinute ?? 0)}',
      () => viewModel.undoReschedule(change),
    );
  }

  Future<void> _openEditor(
    AgendaEntry initial, {
    bool allowDelete = false,
  }) async {
    final viewModel = AppScope.of(context).agenda;
    final result = await showAgendaEditor(
      context,
      initial: initial,
      courseOptions: _courseOptions(),
      allowDelete: allowDelete,
    );
    if (result == null || !mounted) return;
    if (result.deleted) {
      // 重复系列删一条时先问范围：只删这一次，还是整个系列。
      if (isRecurringInstanceId(initial.id)) {
        final scope = await _askRecurringDeleteScope();
        if (!mounted || scope == null) return;
        final target = scope == _RecurringDeleteScope.series
            ? recurringSeriesIdOf(initial.id)
            : initial.id;
        await viewModel.remove(target);
        if (!mounted) return;
        _snackWithUndo('已删除', () => viewModel.restoreDeleted([target]));
        return;
      }
      await viewModel.remove(initial.id);
      if (!mounted) return;
      _snackWithUndo('已删除', () => viewModel.restoreDeleted([initial.id]));
      return;
    }
    final entry = result.entry;
    if (entry == null) return;
    try {
      final saved = await viewModel.save(entry);
      if (!mounted) return;
      if (saved.movedToOtherDay && saved.date != null) {
        _showMovedSnack(viewModel, saved.date!);
        return;
      }
      _snack(entry.isTodo ? '已保存待办' : '已保存日程');
    } on FormatException catch (error) {
      _snack(error.message);
    }
  }

  /// 重复条目的删除范围。
  Future<_RecurringDeleteScope?> _askRecurringDeleteScope() {
    return showDialog<_RecurringDeleteScope>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除重复条目'),
        content: const Text('这条内容会重复出现，要删除哪一部分？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_RecurringDeleteScope.single),
            child: const Text('仅这一次'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_RecurringDeleteScope.series),
            child: const Text('整个系列'),
          ),
        ],
      ),
    );
  }

  Future<void> _clearCompleted(AgendaViewModel viewModel) async {
    final ids = viewModel.completedTodoIds;
    if (ids.isEmpty) {
      _snack('没有已完成的内容');
      return;
    }
    final confirmed = await showAppDialog<bool>(
      context: context,
      icon: Icons.delete_sweep_outlined,
      iconColor: Theme.of(context).colorScheme.error,
      title: '清空已完成？',
      content: Text('将永久删除 ${ids.length} 条已完成待办，删除后不能恢复。'),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '清空',
          variant: AppDialogActionVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    final removed = await viewModel.clearCompleted();
    if (!mounted) return;
    if (removed == 0) {
      _snack('没有已完成的内容');
      return;
    }
    _snackWithUndo('已清空 $removed 条', () => viewModel.restoreDeleted(ids));
  }

  void _showCourseSheetFor(CourseBlockData course) {
    unawaited(
      showAgendaCourseSheet(
        context,
        course: course,
        timeText: agendaCourseTimeText(course),
        onAdd: (kind) => _addForCourse(course, kind),
      ),
    );
  }

  Future<void> _addForCourse(
    CourseBlockData course,
    AgendaEntryKind kind,
  ) async {
    final viewModel = AppScope.of(context).agenda;
    final entry = await pickAgendaCreationEntry(
      context,
      initialKind: kind,
      defaultDate: viewModel.selectedDate,
      courseKey: agendaCourseKeyOf(course),
      courseTitle: course.title,
      courseOptions: _courseOptions(),
    );
    if (entry == null || !mounted) return;
    await _saveCreatedEntry(entry);
  }

  List<CourseBlockData> _courseOptions() {
    final schedule = AppScope.of(context).schedule;
    final all = [...schedule.scheduleCourses, ...schedule.examCourses()];
    final seen = <String>{};
    final result = <CourseBlockData>[];
    for (final course in all) {
      final key = agendaCourseKeyOf(course);
      if (seen.add(key)) result.add(course);
    }
    result.sort((left, right) => left.title.compareTo(right.title));
    return result;
  }

  /// 某一天实际要上的课。
  List<CourseBlockData> _coursesOn(BuildContext context, DateTime date) {
    final schedule = AppScope.of(context).schedule;
    return agendaCoursesOn(
      date: date,
      semesterStartDate: schedule.semesterStartDate,
      courses: [...schedule.scheduleCourses, ...schedule.examCourses()],
      effective: (course, week) => schedule.effectiveCourse(course, week: week),
    );
  }

  /// 带「撤销」的提示条。软删除都能从存档里恢复，界面上给 4 秒后悔期。
  void _snackWithUndo(String message, Future<void> Function() onUndo) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () => unawaited(onUndo()),
          ),
        ),
      );
  }

  void _snack(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }
}

/// 清单为空时的引导：说明这里能做什么，并直接给出第一步动作。
class _AgendaEmptyState extends StatelessWidget {
  const _AgendaEmptyState({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.navSelected(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.accentTint(context),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.event_note_rounded, size: 26, color: accent),
            ),
            const SizedBox(height: 14),
            Text(
              '还没有日程或待办',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '记下要赴的约、要交的作业，或者一件想完成的小事。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新建第一条'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentButtonSurface(context),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 分组清单里的一行。
class _GroupedRow extends StatelessWidget {
  const _GroupedRow({
    required this.entry,
    required this.onTap,
    this.onToggle,
    this.overdueDays,
  });

  final AgendaEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onToggle;

  /// 仅「已逾期」分组传入，用于在副标题前标注逾期天数。
  final int? overdueDays;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.navSelected(context);
    final done = entry.isTodo && entry.done;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          children: [
            if (entry.isTodo)
              SizedBox(
                width: 44,
                height: 44,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onToggle,
                  child: Center(
                    child: Icon(
                      done
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: done ? accent.withValues(alpha: 0.55) : accent,
                    ),
                  ),
                ),
              )
            else
              SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Container(
                    width: 3,
                    height: 26,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: done
                          ? AppColors.textSecondary(context)
                          : AppColors.textPrimary(context),
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _subtitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textSecondary(context),
            ),
          ],
        ),
      ),
    );
  }

  String _subtitle() {
    final parts = <String>[
      if (overdueDays != null) '已逾期 $overdueDays 天',
      if (entry.date == null)
        entry.timeLabel
      else
        '${entry.date!.month}/${entry.date!.day}  ${entry.timeLabel}',
      if (entry.courseTitle.isNotEmpty) '课程 · ${entry.courseTitle}',
    ];
    return parts.join('  ');
  }
}

/// 重复条目的删除范围。
enum _RecurringDeleteScope { single, series }

enum _AgendaListFilter { all, todo, event }

class _ListFilterChip extends StatelessWidget {
  const _ListFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }
}
