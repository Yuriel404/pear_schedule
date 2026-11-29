import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/motion_spec.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';
import '../models/agenda_view_mode.dart';
import '../models/agenda_schedule_link.dart';
import '../models/course_block_data.dart';
import '../viewmodels/agenda_view_model.dart';
import '../widgets/agenda_course_sheet.dart';
import '../widgets/reminder_permission_banner.dart';
import '../widgets/day_agenda_view.dart';
import '../widgets/agenda_editor_sheet.dart';

/// 日程页：单日时间轴 + 未安排待办。
///
/// 与课表页的单日视图共用 [DayAgendaView]，数据也来自同一个日程仓库。
/// 这一页只是把它放到一个独立路由里，方便从应用中心直接进入。
class AgendaPage extends StatefulWidget {
  const AgendaPage({super.key});

  @override
  State<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends State<AgendaPage> {
  static const _weekdayLabels = ['一', '二', '三', '四', '五', '六', '日'];

  /// 周条的基准页。向前翻到 0 页约合两年前，向后不限。
  static const int _homePage = 100;

  PageController? _weekController;

  /// 第 [_homePage] 页那一周的周一。
  DateTime? _weekAnchor;

  /// 当前可见的周页。翻页不改选中日期，只改这个。
  int _weekPage = _homePage;

  AgendaViewModel? _agenda;
  DateTime? _lastSyncedDate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_weekController != null) return;
    final agenda = AppScope.of(context).agenda;
    final date = agenda.selectedDate;
    _weekAnchor = date.subtract(Duration(days: date.weekday - 1));
    _weekController = PageController(initialPage: _homePage);
    _agenda = agenda;
    _lastSyncedDate = date;
    agenda.addListener(_syncWeekToSelectedDate);
  }

  @override
  void dispose() {
    _agenda?.removeListener(_syncWeekToSelectedDate);
    _weekController?.dispose();
    super.dispose();
  }

  /// 选中日期一变就把周条滚到对应周。
  ///
  /// 只跟日期走，不跟翻页走：手动翻页只改 `_weekPage`，不会触发 ViewModel 通知，
  /// 所以「翻页不改选中日期」的规则不受影响。覆盖三条路径：从清单切回时间轴、
  /// 保存提示条点「查看」、日期选择器跳日。
  void _syncWeekToSelectedDate() {
    final agenda = _agenda;
    final controller = _weekController;
    if (agenda == null || controller == null) return;
    final date = agenda.selectedDate;
    final last = _lastSyncedDate;
    _lastSyncedDate = date;
    if (last != null && AgendaEntry.isSameDay(last, date)) return;
    if (!controller.hasClients) return;
    final page = _pageOfWeek(date);
    if (page == _weekPage) return;
    setState(() => _weekPage = page);
    controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  DateTime _weekStartOfPage(int page) =>
      _weekAnchor!.add(Duration(days: (page - _homePage) * 7));

  int _pageOfWeek(DateTime date) {
    final day = AgendaEntry.dayOnly(date);
    final weekStart = day.subtract(Duration(days: day.weekday - 1));
    final diff = weekStart.difference(_weekAnchor!).inDays;
    return _homePage + (diff / 7).round();
  }

  void _goToToday(AgendaViewModel viewModel) {
    final page = _pageOfWeek(viewModel.today);
    viewModel.goToToday();
    setState(() => _weekPage = page);
    _weekController?.animateToPage(
      page,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    final viewModel = dependencies.agenda;
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final date = viewModel.selectedDate;
        final courses = _coursesOn(context, date);
        final unscheduled = viewModel.unscheduledEntries;
        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: AppBar(
            title: const Text('日程'),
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
                      _clearCompleted(viewModel);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem<int>(
                    value: 0,
                    child: Text(viewModel.showCompleted ? '隐藏已完成' : '显示已完成'),
                  ),
                  PopupMenuItem<int>(value: 1, child: const Text('清空已完成')),
                ],
              ),
              const SizedBox(width: 4),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            tooltip: '新建',
            onPressed: _showAddMenu,
            backgroundColor: AppColors.accentDeep(context),
            foregroundColor: Colors.white,
            child: const Icon(Icons.add_rounded),
          ),
          body: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildMonthRow(viewModel),
                const SizedBox(height: 6),
                const ReminderPermissionBanner(),
                _buildModeSwitch(viewModel),
                const SizedBox(height: 8),
                if (viewModel.viewMode == AgendaViewMode.grouped)
                  Expanded(child: _buildGroupedList(viewModel))
                else ...[
                  _buildDayStrip(viewModel),
                  const SizedBox(height: 10),
                  if (unscheduled.isNotEmpty) ...[
                    _buildUnscheduledBar(unscheduled),
                    const SizedBox(height: 10),
                  ],
                  Expanded(
                    child: DayAgendaView(
                      date: date,
                      courses: courses,
                      timedEntries: viewModel.selectedDayTimedEntries,
                      allDayEntries: viewModel.selectedDayAllDayEntries,
                      previousNightEntries:
                          viewModel.selectedDayPreviousNightEntries,
                      onEntryTap: (entry) =>
                          _openEditor(entry, allowDelete: true),
                      onEntryToggle: (entry) => viewModel.toggleDone(entry.id),
                      onCourseTap: _showCourseSheetFor,
                      onEmptySlotTap: (minute) => _openEditor(
                        viewModel.draftEvent(startMinute: minute),
                      ),
                      onEmptyAllDayTap: () => _openEditor(
                        viewModel.draftEvent().copyWith(allDay: true),
                      ),
                      // 二级页铺满整屏，底部导航条被路由盖住，不需要再让位。
                      highlightEntryId: viewModel.highlightEntryId,
                      bottomObstruction: 0,
                      showCompleted: viewModel.showCompleted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  /// 视图切换：时间轴与分组清单。
  Widget _buildModeSwitch(AgendaViewModel viewModel) {
    final grouped = viewModel.viewMode == AgendaViewMode.grouped;
    return Row(
      children: [
        _ModeChip(
          label: '时间轴',
          selected: !grouped,
          onTap: () => viewModel.setViewMode(AgendaViewMode.timeline),
        ),
        const SizedBox(width: 6),
        _ModeChip(
          label: '清单',
          selected: grouped,
          onTap: () => viewModel.setViewMode(AgendaViewMode.grouped),
        ),
        const Spacer(),
        if (grouped && viewModel.showCompleted)
          Text(
            '含已完成',
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary(context),
            ),
          ),
      ],
    );
  }

  /// 分组清单：今天、本周、更晚、未安排、已完成。
  Widget _buildGroupedList(AgendaViewModel viewModel) {
    final groups = viewModel.buildGroups();
    if (groups.isEmpty) {
      return Center(
        child: Text(
          '还没有日程与待办',
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary(context),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 80),
      children: [
        for (final group in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 12, 2, 6),
            child: Row(
              children: [
                Text(
                  group.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: group.group == AgendaGroup.overdue
                        ? Theme.of(context).colorScheme.error
                        : AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${group.entries.length}',
                  style: TextStyle(
                    fontSize: 12,
                    color: group.group == AgendaGroup.overdue
                        ? Theme.of(context).colorScheme.error
                        : AppColors.textSecondary(context),
                  ),
                ),
                const Spacer(),
                if (group.group == AgendaGroup.overdue)
                  TextButton(
                    onPressed: () => _shiftOverdue(viewModel),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                        .difference(AgendaEntry.dayOnly(entry.date!))
                        .inDays
                  : null,
              onTap: () => _openEditor(entry, allowDelete: true),
              onToggle: entry.isTodo
                  ? () => viewModel.toggleDone(entry.id)
                  : null,
            ),
        ],
      ],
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
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已保存至 ${date.month} 月 ${date.day} 日'),
          action: SnackBarAction(
            label: '查看',
            onPressed: () => viewModel.selectDate(date),
          ),
        ),
      );
  }

  Widget _buildMonthRow(AgendaViewModel viewModel) {
    final date = viewModel.selectedDate;
    // 时间轴模式下月份跟随可见周，翻页时立即变化；清单模式没有周条，用选中日期。
    final visibleStart = viewModel.viewMode == AgendaViewMode.timeline
        ? _weekStartOfPage(_weekPage)
        : date;
    final visibleEnd = visibleStart.add(const Duration(days: 6));
    final monthLabel = visibleStart.month == visibleEnd.month
        ? '${visibleStart.year} 年 ${visibleStart.month} 月'
        : '${visibleStart.month} 月 / ${visibleEnd.month} 月';
    return Row(
      children: [
        Text(
          monthLabel,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary(context),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '周${_weekdayLabels[date.weekday - 1]}',
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary(context),
          ),
        ),
        const Spacer(),
        if (!AgendaEntry.isSameDay(date, viewModel.today))
          TextButton(
            onPressed: () => _goToToday(viewModel),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accentDeep(context),
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('回到今天'),
          ),
        IconButton(
          tooltip: '选择日期',
          visualDensity: VisualDensity.compact,
          onPressed: _pickDate,
          icon: Icon(
            Icons.calendar_month_rounded,
            size: 20,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }

  /// 7 天日期条，按自然周分页。
  ///
  /// 左右滑动只换可见的一周，不改选中日期；点具体某天才切换下方视图。
  Widget _buildDayStrip(AgendaViewModel viewModel) {
    final selected = viewModel.selectedDate;
    return SizedBox(
      height: 58,
      child: PageView.builder(
        controller: _weekController,
        onPageChanged: (page) => setState(() => _weekPage = page),
        itemBuilder: (context, page) {
          final start = _weekStartOfPage(page);
          return Row(
            children: [
              for (var index = 0; index < 7; index++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final date = start.add(Duration(days: index));
                      return _DayChip(
                        date: date,
                        selected: AgendaEntry.isSameDay(date, selected),
                        isToday: AgendaEntry.isSameDay(date, viewModel.today),
                        label: _weekdayLabels[date.weekday - 1],
                        onTap: () => viewModel.selectDate(date),
                      );
                    },
                  ),
                ),
            ],
          );
        },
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
    final picked = await showDatePicker(
      context: context,
      initialDate: viewModel.selectedDate,
      firstDate: DateTime(DateTime.now().year - 2),
      lastDate: DateTime(DateTime.now().year + 5),
      helpText: '选择日期',
    );
    if (picked == null || !mounted) return;
    viewModel.selectDate(picked);
  }

  Future<void> _showAddMenu() async {
    final viewModel = AppScope.of(context).agenda;
    final choice = await showModalBottomSheet<AgendaEntryKind>(
      context: context,
      backgroundColor: Colors.transparent,
      // 用 Material 而不是带底色的 Container：ListTile 的点击水波画在最近的
      // Material 上，隔着 DecoratedBox 会看不见（调试模式会直接断言失败）。
      builder: (context) => Material(
        color: AppColors.card(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: AppColors.divider(context),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.event_rounded),
                title: const Text('新建日程'),
                subtitle: const Text('占用一段时间，可设为全天'),
                onTap: () => Navigator.of(context).pop(AgendaEntryKind.event),
              ),
              ListTile(
                leading: const Icon(Icons.check_circle_outline_rounded),
                title: const Text('新建待办'),
                subtitle: const Text('可以定时，也可以不设时间'),
                onTap: () => Navigator.of(context).pop(AgendaEntryKind.todo),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await _openEditor(
      choice == AgendaEntryKind.event
          ? viewModel.draftEvent()
          : viewModel.draftTodo(),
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
            onPressed: () => Navigator.of(dialogContext).pop(
              _RecurringDeleteScope.single,
            ),
            child: const Text('仅这一次'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(
              _RecurringDeleteScope.series,
            ),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空已完成？'),
        content: Text('将移除 ${ids.length} 条已完成待办，4 秒内可以撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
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
    final key = agendaCourseKeyOf(course);
    final draft = kind == AgendaEntryKind.event
        ? viewModel.draftEvent(courseKey: key, courseTitle: course.title)
        : viewModel.draftTodo(
            date: viewModel.selectedDate,
            courseKey: key,
            courseTitle: course.title,
          );
    await _openEditor(draft);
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
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.date,
    required this.selected,
    required this.isToday,
    required this.label,
    required this.onTap,
  });

  final DateTime date;
  final bool selected;
  final bool isToday;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final surface = selected ? accent : AppColors.cardSoft(context);
    final ink = selected ? Colors.white : AppColors.textPrimary(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: MotionSpec.durationOf(context, MotionSpec.short),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: selected
                      ? Colors.white.withValues(alpha: 0.85)
                      : AppColors.textSecondary(context),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              const SizedBox(height: 2),
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isToday
                      ? (selected ? Colors.white : accent)
                      : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 视图切换胶囊。
class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? Colors.white : AppColors.textSecondary(context);
    return Material(
      color: selected
          ? AppColors.accentDeep(context)
          : AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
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
    final accent = AppColors.accentDeep(context);
    final done = entry.isTodo && entry.done;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            if (entry.isTodo)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onToggle,
                child: Icon(
                  done
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 19,
                  color: done ? accent.withValues(alpha: 0.55) : accent,
                ),
              )
            else
              Container(
                width: 3,
                height: 26,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            const SizedBox(width: 10),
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
      if (entry.courseTitle.isNotEmpty) entry.courseTitle,
    ];
    return parts.join('  ');
  }
}

/// 重复条目的删除范围。
enum _RecurringDeleteScope { single, series }
