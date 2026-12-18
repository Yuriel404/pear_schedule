import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../viewmodels/custom_courses_view_model.dart';
import '../viewmodels/schedule_view_model.dart' show ScheduleViewModel;
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../models/course_schedule_dates.dart';
import '../models/section_clock.dart';
import '../models/week_spec.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_field.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/edited_courses_section.dart';

class CustomCoursesPage extends StatelessWidget {
  const CustomCoursesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).customCourses,
      builder: (context, child) {
        final courses = AppScope.of(context).customCourses.sortedCourses;

        return Scaffold(
          appBar: AppBar(
            title: const Text('自定义课程'),
            backgroundColor: Colors.transparent,
          ),
          // 悬浮按钮贴着屏幕底部，同样要给三键导航的系统栏让位。
          floatingActionButton: Padding(
            padding: EdgeInsets.only(bottom: bottomSafePadding(context)),
            child: FloatingActionButton.extended(
              onPressed: () => openCustomCourseEditor(context),
              backgroundColor: AppColors.accentButtonSurface(context),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('添加课程'),
            ),
          ),
          body: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            child: ListView(
              children: [
                // 教务课程的修改记录放在最上面：它们是「可撤回的本地改动」，
                // 与下方用户自己新增的自定义课程分开列出。
                const EditedCoursesSection(),
                if (courses.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: AppEmptyState(
                      icon: Icons.edit_calendar_outlined,
                      title: '还没有自定义课程',
                      message: '手动添加、编辑或删除本地课程',
                    ),
                  )
                else
                  for (final course in courses)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _CustomCourseCard(
                        course: course,
                        onEdit: () => openCustomCourseEditor(
                          context,
                          initialCourse: course,
                        ),
                        onDelete: () => AppScope.of(
                          context,
                        ).customCourses.deleteCustomCourse(course.id),
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 打开自定义课程编辑器（整页）。
///
/// 返回保存后的课程；用户取消时返回 null。新增 / 更新的持久化在这里完成，
/// 调用方（如课表详情面板）只需根据返回值刷新界面。
Future<CourseBlockData?> openCustomCourseEditor(
  BuildContext context, {
  CourseBlockData? initialCourse,
  int? initialDayIndex,
  int? initialStartSection,
  List<int>? initialWeeks,
}) async {
  final viewModel = AppScope.of(context).customCourses;
  final result = await Navigator.of(context).push<CourseBlockData>(
    MaterialPageRoute<CourseBlockData>(
      settings: const RouteSettings(name: '/custom-courses/editor'),
      builder: (_) => CustomCourseEditorPage(
        initialCourse: initialCourse,
        initialDayIndex: initialDayIndex,
        initialStartSection: initialStartSection,
        initialWeeks: initialWeeks,
      ),
    ),
  );
  if (result == null) {
    return null;
  }
  if (initialCourse == null) {
    await viewModel.addCustomCourse(result);
  } else if (initialCourse.source == CourseDataSource.remote) {
    // 教务课程：同一编辑器，按周次段保存。base 用来确定这次编辑作用于哪一段，
    // 同一门课的其他周次段不受影响。
    await viewModel.upsertCourseOverride(result, base: initialCourse);
  } else {
    await viewModel.updateCustomCourse(result);
  }
  return result;
}

class _CustomCourseCard extends StatelessWidget {
  const _CustomCourseCard({
    required this.course,
    required this.onEdit,
    required this.onDelete,
  });

  final CourseBlockData course;
  final VoidCallback onEdit;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      course.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _formatTimeLine(course),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                tooltip: '编辑',
              ),
              IconButton(
                onPressed: () => _confirmDelete(context),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.accentDeep(context),
                ),
                tooltip: '删除',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (course.note.isNotEmpty)
                _InfoChip(
                  label: course.note,
                  icon: Icons.sticky_note_2_outlined,
                ),
              if (course.location.isNotEmpty)
                _InfoChip(label: course.location, icon: Icons.place_outlined),
              if (course.teacher.isNotEmpty)
                _InfoChip(
                  label: course.teacher,
                  icon: Icons.person_outline_rounded,
                ),
              _InfoChip(
                label: _formatWeeks(course.activeWeeks),
                icon: Icons.date_range_outlined,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 「周一  第 2-3 节  09:40-11:25」：节次号本身不直观，带上钟点区间。
  ///
  /// 有钟点锚点时直接用真实起止，与课表上的位置保持一致；没有锚点的老数据
  /// 仍按节次换算。网课没有钟点，只写行名。
  String _formatTimeLine(CourseBlockData course) {
    final day = scheduleDays[course.dayIndex.clamp(0, scheduleDays.length - 1)];
    final range = SectionClock.rangeText(
      course.startSection,
      course.sectionCount,
    );
    if (!SectionClock.hasClock(course.startSection)) return '$day  $range';
    final clock = course.hasClockAnchor
        ? SectionClock.clockText(
            course.clockStartMinute!,
            course.clockEndMinute!,
          )
        : SectionClock.clockText(
            SectionClock.startMinuteOf(course.startSection)!,
            SectionClock.endMinuteOf(
              course.startSection + course.sectionCount - 1,
            )!,
          );
    return '$day  $range  $clock';
  }

  /// 与周次输入框同一种压缩写法：{1..7, 9} → 「第 1-7,9 周」。
  /// 不能只取首尾（会得到误导性的「第 1-9 周」，暗示第 8 周也有课）。
  String _formatWeeks(List<int> weeks) {
    if (weeks.isEmpty) {
      return '第 1 周';
    }
    return '第 ${WeekSpec.format(weeks.toSet())} 周';
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '删除课程',
      message: '确定删除“${course.title}”吗？删除后不可恢复。',
      confirmLabel: '删除',
    );
    if (confirmed) {
      await onDelete();
    }
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.accentDeep(context)),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}

class CustomCourseEditorPage extends StatefulWidget {
  const CustomCourseEditorPage({
    super.key,
    this.initialCourse,
    this.initialDayIndex,
    this.initialStartSection,
    this.initialWeeks,
  });

  final CourseBlockData? initialCourse;
  final int? initialDayIndex;
  final int? initialStartSection;
  final List<int>? initialWeeks;

  @override
  State<CustomCourseEditorPage> createState() => _CustomCourseEditorPageState();
}

class _CustomCourseEditorPageState extends State<CustomCourseEditorPage> {
  bool _dirty = false;

  /// × / 返回键 / 手势返回都走这里：改过没保存时先问一句。
  Future<void> _handleExit() async {
    // 先真正释放输入焦点。只让系统收起键盘的话，焦点还留在文本框上，
    // 返回列表或下次进入页面时键盘会自己再弹一次。
    FocusManager.instance.primaryFocus?.unfocus();
    final navigator = Navigator.of(context);
    if (!_dirty) {
      navigator.pop();
      return;
    }
    final discard = await showAppConfirmDialog(
      context,
      title: '放弃未保存的修改？',
      message: '这门课刚刚的改动还没有保存，直接退出会全部丢失。',
      confirmLabel: '放弃修改',
      cancelLabel: '继续编辑',
    );
    if (!discard || !mounted) return;
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleExit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.initialCourse == null ? '添加课程' : '编辑课程'),
          backgroundColor: Colors.transparent,
        ),
        body: GestureDetector(
          // 卡片之间的空隙、列表空白处也要能收键盘。点输入框、按钮、下拉时
          // 由更内层的手势获胜，这里只处理没人接手的空白区域。
          behavior: HitTestBehavior.opaque,
          onTap: () => FocusScope.of(context).unfocus(),
          child: ListView(
            // 手指一滚动就释放焦点，避免滚到「保存课程」后键盘仍在、
            // 再点按钮时又弹一次。
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              20 + bottomSafePadding(context),
            ),
            children: [
              _CustomCourseEditorForm(
                initialCourse: widget.initialCourse,
                initialDayIndex: widget.initialDayIndex,
                initialStartSection: widget.initialStartSection,
                initialWeeks: widget.initialWeeks,
                onSubmitted: (course) {
                  // 退出路由前先收键盘，返回值与路由动画互不影响。
                  FocusManager.instance.primaryFocus?.unfocus();
                  Navigator.of(context).pop(course);
                },
                onDirtyChanged: (dirty) => _dirty = dirty,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomCourseEditorForm extends StatefulWidget {
  const _CustomCourseEditorForm({
    required this.initialCourse,
    required this.initialDayIndex,
    required this.initialStartSection,
    required this.initialWeeks,
    required this.onSubmitted,
    this.onDirtyChanged,
  });

  final CourseBlockData? initialCourse;
  final int? initialDayIndex;
  final int? initialStartSection;
  final List<int>? initialWeeks;
  final ValueChanged<CourseBlockData> onSubmitted;

  /// 表单内容是否相对初始值发生过变化（脏态）。宿主页用它决定退出前要不要拦一下。
  final ValueChanged<bool>? onDirtyChanged;

  @override
  State<_CustomCourseEditorForm> createState() =>
      _CustomCourseEditorFormState();
}

class _CustomCourseEditorFormState extends State<_CustomCourseEditorForm> {
  late final CustomCoursesViewModel viewModel = AppScope.of(
    context,
  ).customCourses;

  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  late final TextEditingController _noteWeekController;
  late final TextEditingController _locationController;
  late final TextEditingController _teacherController;
  late final TextEditingController _weeksController;

  /// 当前选中的教学周；它和 [_weeksController] 保持同一份内容，
  /// 但界面只提供可点选的周按钮 / 日期，不再让用户手写 `1-8,10`。
  late Set<int> _selectedWeeks;

  _WeekPickMode _weekPickMode = _WeekPickMode.weeks;

  /// 底部日期预览是否展开全部上课日期。
  bool _showAllPreviewDates = false;

  // 每个输入框显式持有焦点节点：保存、返回、折叠选填区时可以直接释放它们，
  // 也让「下一项」的焦点顺序与屏幕上的阅读顺序一致。
  final FocusNode _titleFocus = FocusNode(debugLabel: 'course-title');
  final FocusNode _locationFocus = FocusNode(debugLabel: 'course-location');
  final FocusNode _teacherFocus = FocusNode(debugLabel: 'course-teacher');
  final FocusNode _noteFocus = FocusNode(debugLabel: 'course-note');
  final FocusNode _noteWeekFocus = FocusNode(debugLabel: 'course-note-weeks');

  /// 备注输入框默认隐藏，只有用户点「添加备注」才出现。
  bool _showNotes = false;

  /// 已收集的备注条目：全学期一条 + 若干按周备注。
  final List<_NoteEntry> _noteEntries = [];

  late int _dayIndex;

  /// 开始时间的输入单位。
  _TimeUnit _startUnit = _TimeUnit.section;

  /// 第二个框的语义：持续时长，或结束时刻。
  _EndKind _endKind = _EndKind.duration;

  /// 第二个框的输入单位，与 [_endKind] 独立：持续可以是分钟数，也可以是节数。
  _TimeUnit _endUnit = _TimeUnit.section;

  /// 开始与结束的时刻、节次、时长同时维护，界面按当前单位取值。
  int _startMinute = 8 * 60;
  int _endMinute = 9 * 60 + 35;
  int _startSectionIndex = 0;
  int _endSectionIndex = 1;
  int _durationMinutes = 95;
  int _durationSections = 2;

  /// 网课：没有固定钟点，只能按 1 节占位。
  bool _onlineCourse = false;

  /// 时间区当前的校验结果；无问题时为 null。
  String? _timeError;

  /// 进入时的内容指纹：与当前指纹不一致即视为「改过没保存」。
  late String _initialSignature;

  /// 当前全部可编辑内容的指纹。备注输入框里没收进列表的内容也算，
  /// 因为丢掉它同样等于丢了用户已经写下的东西。
  String get _signature {
    final notes = _noteEntries
        .map(
          (entry) =>
              '${entry.weeks == null ? '*' : WeekSpec.format(entry.weeks!)}'
              ':${entry.text}',
        )
        .join('|');
    return <String>[
      _titleController.text.trim(),
      _weeksController.text.trim(),
      _locationController.text.trim(),
      _teacherController.text.trim(),
      '$_dayIndex/${_startUnit.name}/$_startSectionIndex/$_startMinute'
          '/${_endKind.name}/${_endUnit.name}/$_endSectionIndex/$_endMinute'
          '/$_durationSections/$_durationMinutes/$_onlineCourse',
      _noteController.text.trim(),
      _noteWeekController.text.trim(),
      notes,
    ].join('\u0001');
  }

  bool get _isDirty => _signature != _initialSignature;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    // 下拉、备注标签增删这些改动都走 setState，这里统一上报脏态；
    // 文本框的改动由 initState 里的 listener 上报。
    widget.onDirtyChanged?.call(_isDirty);
  }

  @override
  void initState() {
    super.initState();
    final course = widget.initialCourse;
    _titleController = TextEditingController(text: course?.title ?? '');
    _noteController = TextEditingController();
    _noteWeekController = TextEditingController();
    _locationController = TextEditingController(text: course?.location ?? '');
    _teacherController = TextEditingController(text: course?.teacher ?? '');
    // 已有备注还原成标签：全学期备注一条；按周备注按内容分组，避免逐周重复。
    if (course != null) {
      if (course.note.trim().isNotEmpty) {
        _noteEntries.add(_NoteEntry(text: course.note.trim()));
      }
      final weeksByText = <String, Set<int>>{};
      final sortedWeeks = course.weekNotes.keys.toList()..sort();
      for (final week in sortedWeeks) {
        final text = course.weekNotes[week] ?? '';
        // 空内容的按周备注只会渲染出一个没有意义的标签，这里直接丢掉。
        if (text.trim().isEmpty) continue;
        weeksByText.putIfAbsent(text, () => {}).add(week);
      }
      for (final entry in weeksByText.entries) {
        _noteEntries.add(_NoteEntry(text: entry.key, weeks: entry.value));
      }
    }
    _weeksController = TextEditingController(
      text: course != null
          ? viewModel.weeksToInput(course.activeWeeks)
          : viewModel.weeksToInput(widget.initialWeeks ?? const [1]),
    );
    _selectedWeeks = viewModel.parseWeeks(_weeksController.text).toSet();
    _dayIndex = course?.dayIndex ?? widget.initialDayIndex ?? 0;
    _initSchedule(course);
    // 初值确定后再算指纹，作为「尚未修改」的基准。
    _initialSignature = _signature;
    for (final controller in [
      _titleController,
      _noteController,
      _noteWeekController,
      _locationController,
      _teacherController,
      _weeksController,
    ]) {
      controller.addListener(_reportDirty);
    }
  }

  void _reportDirty() {
    widget.onDirtyChanged?.call(_isDirty);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    _noteWeekController.dispose();
    _locationController.dispose();
    _teacherController.dispose();
    _weeksController.dispose();
    for (final node in [
      _titleFocus,
      _locationFocus,
      _teacherFocus,
      _noteFocus,
      _noteWeekFocus,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  /// 释放输入焦点，而不只是让系统把键盘藏起来。
  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    // 地点与老师都按重要信息保留在主表单，不折叠、不降级；只把用户此前
    // 填过的值做成「最近使用」的一键选项，省掉重复打字与输入法来回切换。
    final recentLocations = _recentValues((course) => course.location);
    final recentTeachers = _recentValues((course) => course.teacher);
    return Column(
      children: [
        _EditorCard(
          child: Column(
            children: [
              _Field(
                controller: _titleController,
                focusNode: _titleFocus,
                label: '课程名称',
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 14),
              _Field(
                controller: _locationController,
                focusNode: _locationFocus,
                label: '上课地点',
                textInputAction: TextInputAction.next,
              ),
              if (recentLocations.isNotEmpty)
                _RecentSuggestions(
                  label: '最近地点',
                  values: recentLocations,
                  onSelected: (value) =>
                      _applySuggestion(_locationController, value),
                ),
              const SizedBox(height: 12),
              _Field(
                controller: _teacherController,
                focusNode: _teacherFocus,
                label: '上课老师',
                textInputAction: TextInputAction.next,
              ),
              if (recentTeachers.isNotEmpty)
                _RecentSuggestions(
                  label: '最近老师',
                  values: recentTeachers,
                  onSelected: (value) =>
                      _applySuggestion(_teacherController, value),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _EditorCard(
          child: Column(
            children: [
              _DropdownField<int>(
                label: '星期',
                value: _dayIndex,
                items: [
                  for (var index = 0; index < scheduleDays.length; index++)
                    DropdownMenuItem<int>(
                      value: index,
                      child: Text(scheduleDays[index]),
                    ),
                ],
                onChanged: (value) => setState(() => _dayIndex = value!),
              ),
              const SizedBox(height: 16),
              _buildWeekSelector(context),
              const SizedBox(height: 16),
              _buildTimeFields(),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildNotesSection(),
        const SizedBox(height: 10),
        _buildPreviewCard(context),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentButtonSurface(context),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: const Text('保存课程'),
          ),
        ),
      ],
    );
  }

  /// 从现有课程里取不重复的最近值，供地点、老师这类高频文本一键带入。
  ///
  /// 教务课程与自定义课程都算：用户手动补录的往往正是课表上已有的课。
  /// 最多取 5 个，避免建议区比输入框本身还占地方。
  List<String> _recentValues(String Function(CourseBlockData course) pick) {
    final result = <String>[];
    void collect(Iterable<CourseBlockData> courses) {
      for (final course in courses) {
        final value = pick(course).trim();
        if (value.isNotEmpty && !result.contains(value)) {
          result.add(value);
          if (result.length >= 5) return;
        }
      }
    }

    collect(viewModel.customCourses);
    if (result.length < 5) {
      final schedule = AppScope.maybeOf(context)?.schedule;
      if (schedule != null) collect(schedule.scheduleCourses);
    }
    return result;
  }

  /// 点「最近地点 / 最近老师」时直接写入输入框并收键盘。
  ///
  /// 这是替代打字，不是替换必填项：用户仍然可以正常输入任何新值。
  void _applySuggestion(TextEditingController controller, String value) {
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _dismissKeyboard();
  }

  DateTime? _semesterStartDateOf(BuildContext context) =>
      AppScope.maybeOf(context)?.schedule.semesterStartDate;

  List<CourseOccurrenceDate> _selectedOccurrenceDates(BuildContext context) =>
      CourseScheduleDates.datesFor(
        semesterStartDate: _semesterStartDateOf(context),
        weeks: _selectedWeeks,
        dayIndex: _dayIndex,
      );

  void _setSelectedWeeks(Set<int> weeks) {
    final normalized = weeks
        .where((week) => week >= 1 && week <= ScheduleViewModel.maxWeek)
        .toSet();
    final text = WeekSpec.format(normalized);
    _weeksController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {
      _selectedWeeks = normalized;
      if (normalized.isEmpty) _showAllPreviewDates = false;
    });
  }

  void _toggleWeek(int week) {
    final next = {..._selectedWeeks};
    if (!next.add(week)) next.remove(week);
    _setSelectedWeeks(next);
  }

  bool _isWeekRange(int end) =>
      _selectedWeeks.length == end &&
      _selectedWeeks.every((week) => week >= 1 && week <= end);

  /// 周次与日期两种入口共用 [_selectedWeeks]：切到按日期时展示的仍是
  /// 同一批课，只是把「第 3 周」翻译成「9月21日」，方便核对真实日期。
  Widget _buildWeekSelector(BuildContext context) {
    final startDate = _semesterStartDateOf(context);
    final currentWeek = AppScope.maybeOf(context)?.schedule.selectedWeek;
    final dates = _selectedOccurrenceDates(context);
    final selectedText = _selectedWeeks.isEmpty
        ? '尚未选择'
        : '已选 ${_selectedWeeks.length} 周';
    final labelStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary(context),
    );
    final hintStyle = TextStyle(
      fontSize: 12,
      height: 1.4,
      color: AppColors.textSecondary(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('上课周次', style: labelStyle),
            const Spacer(),
            Text(selectedText, style: hintStyle),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (currentWeek != null)
              _QuickChoiceChip(
                key: const ValueKey('week-preset-current'),
                label: '本周 · 第$currentWeek周',
                selected:
                    _selectedWeeks.length == 1 &&
                    _selectedWeeks.contains(currentWeek),
                onSelected: (_) => _setSelectedWeeks({currentWeek}),
              ),
            _QuickChoiceChip(
              key: const ValueKey('week-preset-1-16'),
              label: '1-16周',
              selected: _isWeekRange(16),
              onSelected: (_) => _setSelectedWeeks({
                for (var week = 1; week <= 16; week++) week,
              }),
            ),
            _QuickChoiceChip(
              key: const ValueKey('week-preset-1-18'),
              label: '1-18周',
              selected: _isWeekRange(18),
              onSelected: (_) => _setSelectedWeeks({
                for (var week = 1; week <= 18; week++) week,
              }),
            ),
            if (_selectedWeeks.isNotEmpty)
              TextButton(
                key: const ValueKey('week-clear'),
                onPressed: () => _setSelectedWeeks({}),
                child: const Text('清空'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<_WeekPickMode>(
            showSelectedIcon: false,
            style: _segmentStyle(context),
            segments: [
              const ButtonSegment(
                value: _WeekPickMode.weeks,
                label: Text('按周'),
              ),
              ButtonSegment(
                value: _WeekPickMode.dates,
                label: const Text('按日期'),
                enabled: startDate != null,
              ),
            ],
            selected: {_weekPickMode},
            onSelectionChanged: (selection) {
              final mode = selection.first;
              if (mode == _WeekPickMode.dates && startDate == null) return;
              setState(() => _weekPickMode = mode);
            },
          ),
        ),
        const SizedBox(height: 10),
        if (_weekPickMode == _WeekPickMode.weeks)
          _buildWeekChips()
        else
          _buildDateMode(context, startDate, dates),
        if (startDate == null) ...[
          const SizedBox(height: 6),
          Text('未设置学期开始日期，暂时只能按周选择；设置后可切换「按日期」。', style: hintStyle),
        ],
      ],
    );
  }

  Widget _buildWeekChips() {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var week = 1; week <= ScheduleViewModel.maxWeek; week++)
          _QuickChoiceChip(
            key: ValueKey('week-chip-$week'),
            label: '第$week周',
            selected: _selectedWeeks.contains(week),
            onSelected: (_) => _toggleWeek(week),
          ),
      ],
    );
  }

  Widget _buildDateMode(
    BuildContext context,
    DateTime? startDate,
    List<CourseOccurrenceDate> dates,
  ) {
    if (startDate == null) {
      return Text(
        '先设置学期开始日期，才能把日期换算成教学周。',
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dates.isEmpty)
          Text(
            '还没有选择日期。点「添加日期」从日历中选，选过的日期可逐个删除。',
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: AppColors.textSecondary(context),
            ),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final occurrence in dates)
                InputChip(
                  key: ValueKey('date-chip-${occurrence.week}'),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: AppColors.cardSoft(context),
                  selectedColor: AppColors.accentTint(context),
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  label: Text(
                    '${CourseScheduleDates.dateLabel(occurrence.date)} '
                    '${CourseScheduleDates.weekdayLabel(_dayIndex)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  deleteButtonTooltipMessage:
                      '移除 ${CourseScheduleDates.dateLabel(occurrence.date)}',
                  onDeleted: () => _setSelectedWeeks(
                    {..._selectedWeeks}..remove(occurrence.week),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 6),
        Text(
          '只可选择${CourseScheduleDates.weekdayLabel(_dayIndex)}的日期；'
          '要换星期请先改上方「星期」。',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.4,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('course-add-date'),
          onPressed: _pickCourseDate,
          icon: const Icon(Icons.calendar_month_outlined, size: 18),
          label: const Text('添加日期'),
        ),
      ],
    );
  }

  Future<void> _pickCourseDate() async {
    final startDate = _semesterStartDateOf(context);
    if (startDate == null) {
      _showError('请先在设置中同步学期开始日期');
      return;
    }
    final firstDate = DateTime(startDate.year, startDate.month, startDate.day);
    final lastDate = firstDate.add(
      const Duration(days: CourseScheduleDates.maxWeek * 7 - 1),
    );
    // 日历默认停在当前星期对应的下一天：新课程落在当前周或下一周，
    // 选过的课程则从最后一个已选周的下一周继续往后选。
    final sortedWeeks = _selectedWeeks.toList()..sort();
    var initialWeek = sortedWeeks.isEmpty
        ? 1
        : (sortedWeeks.last < CourseScheduleDates.maxWeek
              ? sortedWeeks.last + 1
              : sortedWeeks.first);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (sortedWeeks.isEmpty) {
      initialWeek =
          CourseScheduleDates.locate(
            semesterStartDate: firstDate,
            date: today,
          )?.week ??
          1;
      final sameWeekDate = CourseScheduleDates.dateFor(
        semesterStartDate: firstDate,
        week: initialWeek,
        dayIndex: _dayIndex,
      );
      if (sameWeekDate != null &&
          sameWeekDate.isBefore(today) &&
          initialWeek < CourseScheduleDates.maxWeek) {
        initialWeek++;
      }
    }
    var initial =
        CourseScheduleDates.dateFor(
          semesterStartDate: firstDate,
          week: initialWeek,
          dayIndex: _dayIndex,
        ) ??
        firstDate;
    if (initial.isAfter(lastDate)) initial = firstDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: '选择上课日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null || !mounted) return;
    final located = CourseScheduleDates.locate(
      semesterStartDate: firstDate,
      date: picked,
    );
    if (located == null) {
      _showError('日期超出第 1-${CourseScheduleDates.maxWeek} 周范围');
      return;
    }
    if (located.dayIndex != _dayIndex) {
      final pickedWeekday = CourseScheduleDates.weekdayLabel(located.dayIndex);
      final courseWeekday = CourseScheduleDates.weekdayLabel(_dayIndex);
      _showError(
        '${CourseScheduleDates.dateLabel(picked)}是$pickedWeekday，'
        '当前课程是$courseWeekday；请先改星期，或选择$courseWeekday',
      );
      return;
    }
    if (_selectedWeeks.contains(located.week)) {
      _showError('${CourseScheduleDates.dateLabel(picked)}已经在课程里了');
      return;
    }
    _setSelectedWeeks({..._selectedWeeks, located.week});
  }

  /// 上课时间的统一预览文本；时间不合法时明确写「时间待调整」。
  String _previewClockText() {
    if (_onlineCourse) return '网课';
    final end = _endMinuteResolved;
    if (end <= _startMinute) return '时间待调整';
    return SectionClock.clockText(_startMinute, end);
  }

  /// 底部常驻预览：第一条始终是完整的「M月D日 星期X HH:mm-HH:mm」。
  ///
  /// 多周时不把十几行堆在摘要里：主行给首课，次行给总次数与末课，需要时
  /// 再展开全部日期。这样一眼能确认“到底哪一天、几点上”，又不会淹没表单。
  Widget _buildPreviewCard(BuildContext context) {
    final startDate = _semesterStartDateOf(context);
    final occurrences = _selectedOccurrenceDates(context);
    final weekday = CourseScheduleDates.weekdayLabel(_dayIndex);
    final clock = _previewClockText();
    final timeText = _onlineCourse ? '网课' : clock;
    final String primaryText;
    if (occurrences.isNotEmpty) {
      primaryText = CourseScheduleDates.fullLine(
        occurrences.first.date,
        dayIndex: _dayIndex,
        timeText: timeText,
      );
    } else if (startDate == null && _selectedWeeks.isNotEmpty) {
      primaryText =
          '第${WeekSpec.format(_selectedWeeks)}周  $weekday'
          '${timeText.isEmpty ? '' : ' $timeText'}';
    } else {
      primaryText =
          '请选择上课日期  $weekday'
          '${timeText.isEmpty ? '' : ' $timeText'}';
    }
    final hintStyle = TextStyle(
      fontSize: 12,
      height: 1.4,
      color: AppColors.textSecondary(context),
    );
    return _EditorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_available_outlined,
                size: 19,
                color: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 8),
              Text(
                '上课日期预览',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            primaryText,
            key: const ValueKey('course-preview-primary'),
            style: TextStyle(
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          if (occurrences.length > 1) ...[
            const SizedBox(height: 4),
            Text(
              '共 ${occurrences.length} 次 · 末次 '
              '${CourseScheduleDates.dateLabel(occurrences.last.date)} '
              '${CourseScheduleDates.weekdayLabel(_dayIndex)}',
              key: const ValueKey('course-preview-count'),
              style: hintStyle,
            ),
            TextButton.icon(
              key: const ValueKey('course-preview-toggle'),
              onPressed: () =>
                  setState(() => _showAllPreviewDates = !_showAllPreviewDates),
              icon: Icon(
                _showAllPreviewDates
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 18,
              ),
              label: Text(
                _showAllPreviewDates
                    ? '收起全部日期'
                    : '展开全部 ${occurrences.length} 个日期',
              ),
            ),
            if (_showAllPreviewDates)
              for (final occurrence in occurrences)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    CourseScheduleDates.fullLine(
                      occurrence.date,
                      dayIndex: _dayIndex,
                      timeText: timeText,
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
          ],
          if (startDate == null && _selectedWeeks.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '未设置学期开始日期，无法换算具体月日；可在设置里同步开学日期。',
              key: const ValueKey('course-preview-missing-start'),
              style: hintStyle,
            ),
          ],
        ],
      ),
    );
  }

  /// 备注输入区默认完全隐藏，只有点「添加备注」才出现。
  ///
  /// 已有备注仍以标签列出，便于删除；但不会一进页面就摆出两个输入框。
  Widget _buildNotesSection() {
    final color = AppColors.textSecondary(context);
    if (!_showNotes && _noteEntries.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('custom-course-notes-toggle'),
          onPressed: () => setState(() => _showNotes = true),
          icon: const Icon(Icons.add_comment_outlined, size: 18),
          label: const Text('添加备注'),
        ),
      );
    }
    return _EditorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '备注（选填）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('custom-course-notes-toggle'),
                onPressed: () {
                  // 收起前先释放备注框的焦点，避免输入框被移出树后键盘还停着。
                  _dismissKeyboard();
                  setState(() => _showNotes = !_showNotes);
                },
                child: Text(_showNotes ? '收起' : '添加备注'),
              ),
            ],
          ),
          if (_noteEntries.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var index = 0; index < _noteEntries.length; index++)
                  InputChip(
                    label: Text(_noteEntryLabel(_noteEntries[index])),
                    onDeleted: () =>
                        setState(() => _noteEntries.removeAt(index)),
                  ),
              ],
            ),
          ],
          if (_showNotes) ...[
            const SizedBox(height: 10),
            _buildNoteArea(),
          ] else if (_noteEntries.isEmpty)
            Text(
              '点「添加备注」后可填写全学期或按周备注。',
              style: TextStyle(fontSize: 12, height: 1.4, color: color),
            ),
        ],
      ),
    );
  }

  /// 上课时间：开始时间必填，第二个框在「持续」与「结束」之间切换。
  ///
  /// 两个值都能按时刻（hh:mm）或按节次（第 N 节）填，单位在字段右侧切换。
  /// 时刻与节次同时维护，切换单位只换显示、不改已经选好的范围；提交时两种都写，
  /// 网格按钟点定位，节次供小组件、提醒、打印这些只认节次的链路使用。
  Widget _buildTimeFields() {
    final hintStyle = TextStyle(
      fontSize: 12,
      height: 1.4,
      color: AppColors.textSecondary(context),
    );
    final errorStyle = TextStyle(
      fontSize: 12,
      height: 1.4,
      color: Theme.of(context).colorScheme.error,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_onlineCourse) ...[
          _buildStartField(),
          const SizedBox(height: 12),
          // 撑满整行，与上下两个字段同宽。
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<_EndKind>(
              showSelectedIcon: false,
              style: _segmentStyle(context),
              segments: const [
                ButtonSegment(value: _EndKind.duration, label: Text('持续')),
                ButtonSegment(value: _EndKind.end, label: Text('结束')),
              ],
              selected: {_endKind},
              onSelectionChanged: (selection) =>
                  setState(() => _endKind = selection.first),
            ),
          ),
          const SizedBox(height: 12),
          _buildEndField(),
          const SizedBox(height: 10),
          Text(_scheduleSummary(), style: hintStyle),
          if (_timeError != null) ...[
            const SizedBox(height: 4),
            Text(_timeError!, style: errorStyle),
          ],
        ],
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                '网课，没有固定上课时间',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            Switch(
              value: _onlineCourse,
              onChanged: (value) => setState(() {
                _onlineCourse = value;
                _timeError = null;
              }),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStartField() {
    final sectionUnit = _startUnit == _TimeUnit.section;
    return _TimeValueField(
      label: '开始时间',
      unit: _startUnit,
      onUnitChanged: _changeStartUnit,
      onTap: sectionUnit ? null : _pickStartMinute,
      child: sectionUnit
          ? _SectionDropdown(
              value: _startSectionIndex,
              onChanged: _setStartSection,
            )
          : _valueText(SectionClock.formatMinute(_startMinute)),
    );
  }

  /// 持续节数的下拉文案：`2 节  11:25`，后缀是从开始那一节数到该节数后的
  /// 下课时刻，与「结束时间」按节次选择时显示同一种信息。
  String _durationSectionsLabel(int count) {
    final index = (_startSectionIndex + count - 1).clamp(
      0,
      SectionClock.lastTimedIndex,
    );
    final end = SectionClock.endText(index);
    return end.isEmpty ? '$count 节' : '$count 节  $end';
  }

  Widget _buildEndField() {
    final label = _endKind == _EndKind.duration ? '持续时长' : '结束时间';
    if (_endUnit == _TimeUnit.clock) {
      return _TimeValueField(
        label: label,
        unit: _endUnit,
        onUnitChanged: _changeEndUnit,
        onTap: _endKind == _EndKind.duration ? null : _pickEndMinute,
        child: _endKind == _EndKind.duration
            ? _DurationInput(
                totalMinutes: _durationMinutes,
                onChanged: _setDurationMinutes,
              )
            : _valueText(SectionClock.formatMinute(_endMinute)),
      );
    }
    if (_endKind == _EndKind.duration) {
      // 持续节数：上限是「从开始那一节到最后一节」。
      final maxCount = (SectionClock.lastTimedIndex - _startSectionIndex + 1)
          .clamp(1, scheduleTimes.length);
      return _TimeValueField(
        label: label,
        unit: _endUnit,
        onUnitChanged: _changeEndUnit,
        child: _buildDurationSectionsPicker(maxCount),
      );
    }
    return _TimeValueField(
      label: label,
      unit: _endUnit,
      onUnitChanged: _changeEndUnit,
      child: _SectionDropdown(
        value: _endSectionIndex,
        onChanged: _setEndSection,
        showEndClock: true,
      ),
    );
  }

  /// 持续节数：1/2/3/4 节直接点，超过 4 节从「更多」里选。
  ///
  /// 原来只给一个下拉，用户得先点开、再在一长列里找。常用长度铺成一排，
  /// 一眼就知道两节连堂点是哪个；当前值下面仍写明下课时刻，避免只看数字。
  Widget _buildDurationSectionsPicker(int maxCount) {
    final current = _durationSections.clamp(1, maxCount);
    final quickMax = maxCount < 4 ? maxCount : 4;
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var count = 1; count <= quickMax; count++)
              _QuickChoiceChip(
                key: ValueKey('duration-preset-$count'),
                label: '$count 节',
                selected: current == count,
                onSelected: (_) => _setDurationSections(count),
              ),
            if (maxCount > 4)
              PopupMenuButton<int>(
                key: const ValueKey('duration-more'),
                initialValue: current > 4 ? current : null,
                tooltip: '选择更多节数',
                onSelected: _setDurationSections,
                itemBuilder: (context) => [
                  for (var count = 5; count <= maxCount; count++)
                    PopupMenuItem<int>(
                      value: count,
                      child: Text(_durationSectionsLabel(count)),
                    ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: current > 4
                        ? AppColors.accentTint(context)
                        : AppColors.cardSoft(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        current > 4 ? '$current 节' : '更多',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: current > 4 ? accent : secondary,
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 18,
                        color: current > 4 ? accent : secondary,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _durationSectionsLabel(current),
          style: TextStyle(fontSize: 12, color: secondary),
        ),
      ],
    );
  }

  Widget _valueText(String text) => Text(
    text,
    style: TextStyle(fontSize: 15, color: AppColors.textPrimary(context)),
  );

  ButtonStyle _segmentStyle(BuildContext context) {
    return SegmentedButton.styleFrom(
      backgroundColor: AppColors.cardSoft(context),
      foregroundColor: AppColors.textSecondary(context),
      selectedBackgroundColor: AppColors.accentDeep(
        context,
      ).withValues(alpha: 0.12),
      selectedForegroundColor: AppColors.accentDeep(context),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(vertical: 10),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    );
  }

  // ---- 时间状态 ----
  //
  // 时刻与节次同时维护：任何一次改动都先算出新的「开始 / 结束」分钟，再由
  // [_applyRange] 把节次、时长一并刷新。因此切换单位或切换「持续 / 结束」时
  // 只需要改一个枚举，界面上的范围不会跳动。

  void _applyRange(int start, int end) {
    final safeStart = start.clamp(0, 23 * 60 + 59);
    final safeEnd = end.clamp(0, 23 * 60 + 59);
    _startMinute = safeStart;
    _endMinute = safeEnd;
    _startSectionIndex = SectionClock.sectionAtMinute(safeStart);
    _endSectionIndex = SectionClock.sectionEndingAt(safeEnd);
    _durationMinutes = safeEnd - safeStart;
    _durationSections = (_endSectionIndex - _startSectionIndex + 1).clamp(
      1,
      99,
    );
  }

  /// 当前第二个框解析出的结束时刻。
  int get _endMinuteResolved {
    if (_endKind == _EndKind.end) {
      if (_endUnit == _TimeUnit.clock) return _endMinute;
      return SectionClock.endMinuteOf(_endSectionIndex) ?? _endMinute;
    }
    if (_endUnit == _TimeUnit.clock) return _startMinute + _durationMinutes;
    final index = (_startSectionIndex + _durationSections - 1).clamp(
      0,
      SectionClock.lastTimedIndex,
    );
    return SectionClock.endMinuteOf(index) ?? _endMinute;
  }

  /// 开始时间变了，保持已经选好的长度；固定的结束时刻若被越过就顺延一节。
  void _applyStart(int start) {
    final index = SectionClock.sectionAtMinute(start);
    int end;
    if (_endKind == _EndKind.duration) {
      end = _endUnit == _TimeUnit.clock
          ? start + _durationMinutes
          : SectionClock.endMinuteOf(
                  (index + _durationSections - 1).clamp(
                    0,
                    SectionClock.lastTimedIndex,
                  ),
                ) ??
                _endMinute;
    } else {
      end = _endMinuteResolved;
      if (end <= start) {
        end =
            SectionClock.endMinuteOf(
              (index + 1).clamp(0, SectionClock.lastTimedIndex),
            ) ??
            _endMinute;
      }
    }
    _applyRange(start, end);
  }

  /// 切换开始时间的单位。换到节次时把时刻对齐到该节的上课时刻，否则字段写
  /// 「第 3 节」而汇总行还是 10:05，两处对不上。
  void _changeStartUnit(_TimeUnit unit) {
    if (unit == _startUnit) return;
    setState(() {
      _startUnit = unit;
      if (unit == _TimeUnit.section) {
        final start = SectionClock.startMinuteOf(_startSectionIndex);
        if (start != null) _applyStart(start);
      }
      _timeError = _checkTime();
    });
  }

  /// 切换第二个框的单位。换到节次时把结束时刻对齐到节次下沿，理由同上。
  void _changeEndUnit(_TimeUnit unit) {
    if (unit == _endUnit) return;
    setState(() {
      _endUnit = unit;
      if (unit == _TimeUnit.section) {
        final end = SectionClock.endMinuteOf(_endSectionIndex);
        if (end != null) _applyRange(_startMinute, end);
      }
      _timeError = _checkTime();
    });
  }

  void _setStartSection(int index) {
    final start = SectionClock.startMinuteOf(index);
    if (start == null) return;
    setState(() {
      _applyStart(start);
      _timeError = _checkTime();
    });
  }

  void _setEndSection(int index) {
    final end = SectionClock.endMinuteOf(index);
    if (end == null) return;
    setState(() {
      _applyRange(_startMinute, end);
      _timeError = _checkTime();
    });
  }

  void _setDurationSections(int count) {
    final index = (_startSectionIndex + count - 1).clamp(
      0,
      SectionClock.lastTimedIndex,
    );
    final end = SectionClock.endMinuteOf(index);
    if (end == null) return;
    setState(() {
      _applyRange(_startMinute, end);
      _timeError = _checkTime();
    });
  }

  void _setDurationMinutes(int minutes) {
    setState(() {
      _applyRange(_startMinute, _startMinute + minutes);
      _timeError = _checkTime();
    });
  }

  Future<void> _pickStartMinute() async {
    final picked = await _pickClock(_startMinute, '选择开始时间');
    if (picked == null) return;
    setState(() {
      _applyStart(picked);
      _timeError = _checkTime();
    });
  }

  Future<void> _pickEndMinute() async {
    final picked = await _pickClock(_endMinuteResolved, '选择结束时间');
    if (picked == null) return;
    setState(() {
      _applyRange(_startMinute, picked);
      _timeError = _checkTime();
    });
  }

  Future<int?> _pickClock(int initialMinute, String helpText) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: (initialMinute ~/ 60) % 24,
        minute: initialMinute % 60,
      ),
      helpText: helpText,
      cancelText: '取消',
      confirmText: '确定',
      // 与考试编辑器同一口径：项目里全部是 24 小时制，跟随系统 12 小时制
      // 会出现 2:00 PM 与课表上的 14:00 对不上。
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked == null) return null;
    return picked.hour * 60 + picked.minute;
  }

  String? _checkTime() {
    if (_onlineCourse) return null;
    final end = _endMinuteResolved;
    if (end <= _startMinute) {
      return _endKind == _EndKind.duration ? '持续时间要大于 0' : '结束时间要晚于开始时间';
    }
    return null;
  }

  String _scheduleSummary() {
    if (_onlineCourse) return '网课按 1 节占位，不参与按时刻定位。';
    final end = _endMinuteResolved;
    final range = SectionClock.rangeText(_startSectionIndex, _durationSections);
    return '$range，${SectionClock.clockText(_startMinute, end)}，'
        '共 ${SectionClock.durationText(end - _startMinute)}';
  }

  /// 存档用的节次：两端都按节次填时直接取节次，否则由时刻推出近似值。
  ({int startSection, int sectionCount}) _sectionsToStore() {
    if (_onlineCourse) {
      return (startSection: SectionClock.lastTimedIndex + 1, sectionCount: 1);
    }
    if (_startUnit == _TimeUnit.section && _endUnit == _TimeUnit.section) {
      final endIndex = _endKind == _EndKind.duration
          ? _startSectionIndex + _durationSections - 1
          : _endSectionIndex;
      return (
        startSection: _startSectionIndex,
        sectionCount: (endIndex - _startSectionIndex + 1).clamp(1, 99),
      );
    }
    return SectionClock.rangeFor(_startMinute, _endMinuteResolved);
  }

  /// 初值：带钟点锚点的课程还原成「时刻 + 结束时刻」，其余按节次还原。
  void _initSchedule(CourseBlockData? course) {
    if (course != null && course.hasClockAnchor) {
      _applyRange(course.clockStartMinute!, course.clockEndMinute!);
      _startUnit = _TimeUnit.clock;
      _endKind = _EndKind.end;
      _endUnit = _TimeUnit.clock;
      return;
    }
    if (course != null) {
      if (!SectionClock.hasClock(course.startSection)) {
        _onlineCourse = true;
        _applyRange(
          SectionClock.startMinuteOf(0) ?? 8 * 60,
          SectionClock.endMinuteOf(0) ?? 9 * 60,
        );
        return;
      }
      final last = SectionClock.lastTimedIndex;
      final startIndex = course.startSection.clamp(0, last);
      final endIndex = (startIndex + course.sectionCount - 1).clamp(0, last);
      _applyRange(
        SectionClock.startMinuteOf(startIndex) ?? 8 * 60,
        SectionClock.endMinuteOf(endIndex) ?? 9 * 60,
      );
      return;
    }
    final last = SectionClock.lastTimedIndex;
    final startIndex = (widget.initialStartSection ?? 0).clamp(0, last);
    // 新课程的默认长度是两节；从最后一节开始时就只有一节。
    final endIndex = (startIndex + 1).clamp(0, last);
    _applyRange(
      SectionClock.startMinuteOf(startIndex) ?? 8 * 60,
      SectionClock.endMinuteOf(endIndex) ?? 9 * 60,
    );
  }

  /// 备注区：用「标签列表 + 添加行」取代裸的周次输入框。
  ///
  /// 每条备注是一个可删除的标签（全学期或指定周次）；同一门课可以同时有
  /// 全学期备注与若干按周备注，对应周次上按周备注优先于全学期备注。
  Widget _buildNoteArea() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 说明只用一行小字，不再在输入框上方放长句：
        // 那句会和输入框自己的标签 / hint 挤在一起。
        Text(
          '备注（可选）：留空周次表示全学期，可添加多条。',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: AppColors.textSecondary(context),
          ),
        ),
        if (_noteEntries.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var index = 0; index < _noteEntries.length; index++)
                InputChip(
                  label: Text(_noteEntryLabel(_noteEntries[index])),
                  onDeleted: () => setState(() => _noteEntries.removeAt(index)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        // 两个输入框上下排而不是并排：并排时「适用周次」只有 2/5 宽，
        // hint 永远被省略号截断。
        _Field(
          controller: _noteController,
          label: '备注内容',
          hintText: '例如 分组汇报 / 带电脑',
        ),
        const SizedBox(height: 12),
        _Field(
          controller: _noteWeekController,
          label: '适用周次',
          hintText: '留空 = 全学期，例如 1-7,9',
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _addNoteEntry,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('添加备注'),
          ),
        ),
      ],
    );
  }

  String _noteEntryLabel(_NoteEntry entry) {
    // 空集合与 null 同算「全学期」：兜住历史数据里的脏值，
    // 免得渲染出「第周：xxx」这种没有周次的标签。
    if (entry.weeks == null || entry.weeks!.isEmpty) {
      return '全学期：${entry.text}';
    }
    return '第${WeekSpec.format(entry.weeks!)}周：${entry.text}';
  }

  /// 把输入行收进备注列表；输入非法或与已有备注冲突被用户取消时返回 false。
  Future<bool> _addNoteEntry() async {
    final text = _noteController.text.trim();
    if (text.isEmpty) {
      _showError('请输入备注内容');
      return false;
    }
    final weeksText = _noteWeekController.text.trim();
    Set<int>? weeks;
    if (weeksText.isNotEmpty) {
      final parsed = WeekSpec.parse(
        weeksText,
        minWeek: ScheduleViewModel.minWeek,
        maxWeek: ScheduleViewModel.maxWeek,
      );
      if (!parsed.isValid) {
        _showError(parsed.error ?? '周次格式不正确');
        return false;
      }
      // 只打了分隔符（例如「,」「，，」）时解析结果是空集合：它既不等于「留空」，
      // 也不是任何一周。空集合落到后面会硬生生写成「第周」这种 label，
      // 而且 _submit 里一个周次都铺不到，备注会被静默丢掉 —— 这里按「留空」处理。
      weeks = parsed.weeks.isEmpty ? null : parsed.weeks;
    }
    if (!await _confirmNoteOverlap(weeks, text)) {
      return false;
    }
    setState(() {
      if (weeks == null) {
        // 全学期备注只有一条：新的替换旧的。
        _noteEntries.removeWhere((entry) => entry.weeks == null);
      }
      _noteEntries.add(_NoteEntry(text: text, weeks: weeks));
      _noteController.clear();
      _noteWeekController.clear();
      // 收进一条备注后重新隐藏输入区，避免两个空输入框一直占着页面。
      _showNotes = false;
    });
    _dismissKeyboard();
    return true;
  }

  /// 新备注与已有「按周」备注抢同一周次时，先把后果讲清楚再让用户决定。
  ///
  /// 备注的存储是一周一条（`weekNotes[week]`），而生效顺序是列表顺序：
  /// 后加的标签会覆盖先加的。于是两种顺序会分别导致两种用户看不见的结果：
  ///
  /// - 先加 1-10 再加 5：第 5 周改成新备注，旧那条下次打开编辑器被压成
  ///   「第1-4,6-10周」（看起来像被拆开了）；
  /// - 先加 5 再加 1-10：第 5 周又被大区间盖回去，旧那条彻底消失，
  ///   但编辑过程中标签还在列表里显示着，用户会以为它仍然生效。
  ///
  /// 这里统一拦一次，把「哪些周会被改」「旧的那条还剩什么」写清楚。
  Future<bool> _confirmNoteOverlap(Set<int>? weeks, String text) async {
    if (weeks == null) {
      return true;
    }
    final conflicts = <String>[];
    for (final entry in _noteEntries) {
      final entryWeeks = entry.weeks;
      if (entryWeeks == null) {
        continue;
      }
      final overlapped = weeks.intersection(entryWeeks);
      if (overlapped.isEmpty || entry.text == text) {
        continue;
      }
      final remaining = entryWeeks.difference(weeks);
      conflicts.add(
        '第${WeekSpec.format(overlapped)}周已有备注「${entry.text}」，'
        '保存后这些周次会显示「$text」'
        '${remaining.isEmpty ? '，「${entry.text}」将被完全替换' : '，「${entry.text}」只剩第${WeekSpec.format(remaining)}周'}。',
      );
    }
    if (conflicts.isEmpty) {
      return true;
    }
    return showAppConfirmDialog(
      context,
      title: '周次备注重叠',
      message: '${conflicts.join('\n')}\n\n是否继续？',
      confirmLabel: '覆盖',
      cancelLabel: '取消',
    );
  }

  Future<void> _submit() async {
    // 点保存就结束输入：先释放焦点，再校验 / 弹提示 / 保存返回。
    // 这样即便稍后弹出重叠确认框或保存失败提示，键盘也不会停在页面底部。
    _dismissKeyboard();
    // 时刻不合法就不往下走：节次由时刻推出，时刻错了节次也没有意义。
    final timeError = _checkTime();
    if (timeError != null) {
      setState(() => _timeError = timeError);
      return;
    }
    if (_selectedWeeks.isEmpty) {
      _showError('请至少选择一周或一个上课日期');
      return;
    }
    // 没点「添加」的备注内容在保存时自动收进列表，避免输入丢失。
    if (_noteController.text.trim().isNotEmpty && !await _addNoteEntry()) {
      return;
    }
    var note = '';
    final weekNotes = <int, String>{};
    for (final entry in _noteEntries) {
      if (entry.weeks == null || entry.weeks!.isEmpty) {
        note = entry.text;
      } else {
        for (final week in entry.weeks!) {
          weekNotes[week] = entry.text;
        }
      }
    }
    try {
      final sections = _sectionsToStore();
      // 两端都按节次填时不写钟点锚点：既有的按节次课程保持原样，
      // 网格走的还是节次分支。
      final usesClock =
          !_onlineCourse &&
          (_startUnit == _TimeUnit.clock || _endUnit == _TimeUnit.clock);
      widget.onSubmitted(
        viewModel.buildCourse(
          id: widget.initialCourse?.id ?? '',
          title: _titleController.text,
          weeks: _weeksController.text,
          note: note,
          weekNotes: weekNotes,
          location: _locationController.text,
          teacher: _teacherController.text,
          dayIndex: _dayIndex,
          startSection: sections.startSection,
          sectionCount: sections.sectionCount,
          clockStartMinute: usesClock ? _startMinute : null,
          clockEndMinute: usesClock ? _endMinuteResolved : null,
          color: widget.initialCourse?.color,
        ),
      );
    } on FormatException catch (error) {
      _showError(error.message);
    }
  }

  void _showError(String message) {
    AppToast.show(context, message, error: true);
  }
}

/// 周次区的两种入口：按教学周点选，或按具体日期增删。
enum _WeekPickMode { weeks, dates }

/// 一个时间字段的输入单位：按钟点，或按节次。
enum _TimeUnit { clock, section }

/// 第二个框的语义：持续的时长，或结束的时刻。
enum _EndKind { duration, end }

/// 编辑器里的一条备注：全学期（[weeks] 为 null）或指定周次。
class _NoteEntry {
  const _NoteEntry({required this.text, this.weeks});

  final String text;

  /// 适用周次；null 表示全学期。
  final Set<int>? weeks;
}

class _EditorCard extends StatelessWidget {
  const _EditorCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.hintText,
    this.focusNode,
    this.textInputAction = TextInputAction.next,
  });

  final TextEditingController controller;
  final String label;
  final String? hintText;
  final FocusNode? focusNode;
  final TextInputAction textInputAction;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      textInputAction: textInputAction,
      // 与全项目统一的 AppTextField 同一口径：手机端点空白只收键盘不会
      // 清焦点，切回页面时键盘会自己再弹出来。这里直接清掉焦点。
      // 输入框之间共享 EditableText 的 TapRegion 组，所以点下一个输入框
      // 不会被当成「外部点击」，不会出现键盘先收再弹的闪动。
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      style: AppFieldMetrics.textStyle(context),
      decoration: appFieldDecoration(
        context,
        labelText: label,
        hintText: hintText,
      ),
    );
  }
}

/// 一键选项胶囊：周次、常用时长共用，选中状态沿用全项目的强调色浅底。
class _QuickChoiceChip extends StatelessWidget {
  const _QuickChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: onSelected,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: AppColors.cardSoft(context),
      selectedColor: AppColors.accentTint(context),
      side: BorderSide(
        color: selected
            ? accent.withValues(alpha: 0.45)
            : AppColors.divider(context),
      ),
      shape: const StadiumBorder(),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: selected ? accent : secondary,
      ),
    );
  }
}

/// 最近使用的地点 / 老师：点一下就带入输入框，仍可继续改或手动输入新值。
class _RecentSuggestions extends StatelessWidget {
  const _RecentSuggestions({
    required this.label,
    required this.values,
    required this.onSelected,
  });

  final String label;
  final List<String> values;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary(context),
            ),
          ),
          for (final value in values)
            ActionChip(
              key: ValueKey('suggestion-$label-$value'),
              visualDensity: VisualDensity.compact,
              backgroundColor: AppColors.cardSoft(context),
              side: BorderSide.none,
              shape: const StadiumBorder(),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
              onPressed: () => onSelected(value),
            ),
        ],
      ),
    );
  }
}

/// 只读的时刻字段：点一下打开系统时间选择器。
///
/// 外观与 [_DropdownField] 一致，避免同一张卡片里出现两种输入框。
/// 时间字段：左为值，右侧是单位切换（时刻 / 节次）。
///
/// 值为按时刻时整块可点，点了弹系统时间选择器；值为按节次时里面放下拉，
/// 下拉自己处理手势，外层不再拦截。
class _TimeValueField extends StatelessWidget {
  const _TimeValueField({
    required this.label,
    required this.unit,
    required this.onUnitChanged,
    required this.child,
    this.onTap,
  });

  final String label;
  final _TimeUnit unit;
  final ValueChanged<_TimeUnit> onUnitChanged;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final field = InputDecorator(
      decoration: appFieldDecoration(context, labelText: label).copyWith(
        suffixIcon: _UnitSwitch(unit: unit, onChanged: onUnitChanged),
        suffixIconConstraints: const BoxConstraints(minWidth: 76),
      ),
      child: child,
    );
    if (onTap == null) return field;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.field),
      child: field,
    );
  }
}

/// 字段右侧的单位切换：显示当前单位，点开选另一种。
class _UnitSwitch extends StatelessWidget {
  const _UnitSwitch({required this.unit, required this.onChanged});

  final _TimeUnit unit;
  final ValueChanged<_TimeUnit> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.accentDeep(context);
    return PopupMenuButton<_TimeUnit>(
      tooltip: '切换单位',
      initialValue: unit,
      onSelected: onChanged,
      itemBuilder: (context) => const [
        PopupMenuItem(value: _TimeUnit.clock, child: Text('时刻')),
        PopupMenuItem(value: _TimeUnit.section, child: Text('节次')),
      ],
      child: Padding(
        padding: const EdgeInsets.only(left: 4, right: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              unit == _TimeUnit.clock ? '时刻' : '节次',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}

/// 节次下拉：`第 3 节  09:40-10:25`，钟点和节次一起给，省得用户自己换算。
/// 节次下拉：每项给出节次与该节的定格时刻。
///
/// 开始位置显示上课时刻（`第 3 节  09:40`），结束位置显示下课时刻
///（`第 4 节  11:25`），与字段的实际含义一致；节次号本身不直观，把钟点
/// 并列出来，用户不必自己换算。
class _SectionDropdown extends StatelessWidget {
  const _SectionDropdown({
    required this.value,
    required this.onChanged,
    this.showEndClock = false,
  });

  final int value;
  final ValueChanged<int> onChanged;

  /// 为真时每项显示该节的下课时刻，用于「结束时间」按节次选择。
  final bool showEndClock;

  @override
  Widget build(BuildContext context) {
    final last = SectionClock.lastTimedIndex;
    return _BareDropdown<int>(
      value: value.clamp(0, last),
      items: [
        for (var index = 0; index <= last; index++)
          DropdownMenuItem<int>(
            value: index,
            child: Text(
              '第 ${index + 1} 节  '
              '${showEndClock ? SectionClock.endText(index) : SectionClock.startText(index)}',
              style: const TextStyle(fontSize: 15),
            ),
          ),
      ],
      onChanged: (next) {
        if (next != null) onChanged(next);
      },
    );
  }
}

/// 持续时长：小时与分钟两个下拉，写回的总分钟数由调用方决定。
///
/// 用下拉而不是预设时长，是因为连堂的墙钟跨度不都是 15 分钟的倍数
///（第 1-2 节是 95 分钟）。当前值不在整 5 分钟上时也会补进列表，
/// 否则 DropdownButton 会因为找不到对应项而报错。
class _DurationInput extends StatelessWidget {
  const _DurationInput({required this.totalMinutes, required this.onChanged});

  final int totalMinutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    final hourItems = <int>{
      for (var hour = 0; hour <= 6; hour++) hour,
      hours,
    }.toList()..sort();
    final minuteItems = <int>{
      for (var minute = 0; minute < 60; minute += 5) minute,
      minutes,
    }.toList()..sort();
    return Row(
      children: [
        Expanded(
          child: _BareDropdown<int>(
            value: hours,
            items: [
              for (final hour in hourItems)
                DropdownMenuItem<int>(value: hour, child: Text('$hour 小时')),
            ],
            onChanged: (hour) {
              if (hour != null) onChanged(hour * 60 + minutes);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _BareDropdown<int>(
            value: minutes,
            items: [
              for (final minute in minuteItems)
                DropdownMenuItem<int>(value: minute, child: Text('$minute 分')),
            ],
            onChanged: (minute) {
              if (minute != null) onChanged(hours * 60 + minute);
            },
          ),
        ),
      ],
    );
  }
}

/// 不带外框的下拉，供已经套了 InputDecorator 的字段使用。
class _BareDropdown<T> extends StatelessWidget {
  const _BareDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: value,
        isExpanded: true,
        isDense: true,
        dropdownColor: AppColors.dropdownSurface(context),
        items: items,
        onChanged: onChanged,
      ),
    );
  }
}

class _DropdownField<T> extends StatelessWidget {
  const _DropdownField({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: appFieldDecoration(context, labelText: label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: AppColors.dropdownSurface(context),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
