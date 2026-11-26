import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../viewmodels/custom_courses_view_model.dart';
import '../viewmodels/schedule_view_model.dart' show ScheduleViewModel;
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../models/week_spec.dart';
import '../widgets/app_confirm_dialog.dart';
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
              backgroundColor: AppColors.accentDeep(context),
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
                    child: _EmptyCustomCourseView(),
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

/// 打开自定义课程编辑器（默认整页，[useDialog] 为 true 时用弹窗，供课表详情复用）。
///
/// 返回保存后的课程；用户取消时返回 null。新增 / 更新的持久化在这里完成，
/// 调用方（如课表详情面板）只需根据返回值刷新界面。
Future<CourseBlockData?> openCustomCourseEditor(
  BuildContext context, {
  CourseBlockData? initialCourse,
  int? initialDayIndex,
  int? initialStartSection,
  List<int>? initialWeeks,
  bool useDialog = false,
}) async {
  final viewModel = AppScope.of(context).customCourses;
  final result = useDialog
      ? await showDialog<CourseBlockData>(
          context: context,
          builder: (context) => _CustomCourseEditorDialog(
            initialCourse: initialCourse,
            initialDayIndex: initialDayIndex,
            initialStartSection: initialStartSection,
            initialWeeks: initialWeeks,
          ),
        )
      : await Navigator.of(context).push<CourseBlockData>(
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

  /// 「周一  第 2-3 节  08:50-09:35」：节次号本身不直观，带上钟点区间，
  /// 与课表详情页的「上课时间」一致；数据越界时按最近一节收口。
  String _formatTimeLine(CourseBlockData course) {
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    final startIndex = course.startSection.clamp(0, scheduleTimes.length - 1);
    final endIndex = (course.startSection + course.sectionCount - 1).clamp(
      0,
      scheduleEndTimes.length - 1,
    );
    return '${scheduleDays[course.dayIndex]}  第 $start-$end 节'
        '  ${scheduleTimes[startIndex]}-${scheduleEndTimes[endIndex]}';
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

class _EmptyCustomCourseView extends StatelessWidget {
  const _EmptyCustomCourseView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow(context),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.edit_calendar_outlined,
              size: 40,
              color: AppColors.accentDeep(context),
            ),
            const SizedBox(height: 14),
            Text(
              '还没有自定义课程',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '手动添加、编辑或删除本地课程',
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
        body: ListView(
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
              onSubmitted: (course) => Navigator.of(context).pop(course),
              onDirtyChanged: (dirty) => _dirty = dirty,
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomCourseEditorDialog extends StatefulWidget {
  const _CustomCourseEditorDialog({
    required this.initialCourse,
    required this.initialDayIndex,
    required this.initialStartSection,
    required this.initialWeeks,
  });

  final CourseBlockData? initialCourse;
  final int? initialDayIndex;
  final int? initialStartSection;
  final List<int>? initialWeeks;

  @override
  State<_CustomCourseEditorDialog> createState() =>
      _CustomCourseEditorDialogState();
}

class _CustomCourseEditorDialogState extends State<_CustomCourseEditorDialog> {
  bool _dirty = false;

  /// 右上角的 × 和系统返回键都走这里：改过没保存时先问一句。
  Future<void> _handleExit() async {
    final navigator = Navigator.of(context);
    if (!_dirty) {
      navigator.pop();
      return;
    }
    final discard = await showAppConfirmDialog(
      context,
      title: '放弃未保存的修改？',
      message: '这门课刚刚的改动还没有保存，直接关闭会全部丢失。',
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
      child: Dialog(
        backgroundColor: AppColors.card(context),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 460,
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.initialCourse == null ? '添加课程' : '编辑课程',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _handleExit,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _CustomCourseEditorForm(
                    initialCourse: widget.initialCourse,
                    initialDayIndex: widget.initialDayIndex,
                    initialStartSection: widget.initialStartSection,
                    initialWeeks: widget.initialWeeks,
                    onSubmitted: (course) => Navigator.of(context).pop(course),
                    onDirtyChanged: (dirty) => _dirty = dirty,
                  ),
                ],
              ),
            ),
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

  /// 已收集的备注条目：全学期一条 + 若干按周备注。
  final List<_NoteEntry> _noteEntries = [];

  late int _dayIndex;
  late int _startSection;
  late int _sectionCount;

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
      '$_dayIndex/$_startSection/$_sectionCount',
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
    _dayIndex = course?.dayIndex ?? widget.initialDayIndex ?? 0;
    _startSection = course?.startSection ?? widget.initialStartSection ?? 0;
    _sectionCount = course?.sectionCount ?? 2;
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxCount = scheduleTimes.length - _startSection;
    if (_sectionCount > maxCount) {
      _sectionCount = maxCount;
    }

    return Column(
      children: [
        _EditorCard(
          child: Column(
            children: [
              _Field(controller: _titleController, label: '课程名称'),
              const SizedBox(height: 14),
              _buildNoteArea(),
              const SizedBox(height: 14),
              _Field(controller: _locationController, label: '上课地点'),
              const SizedBox(height: 12),
              _Field(controller: _teacherController, label: '上课老师'),
              const SizedBox(height: 12),
              _Field(
                controller: _weeksController,
                label: '上课周次',
                hintText: '例如 1-8,10,12-16',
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
              const SizedBox(height: 12),
              _DropdownField<int>(
                label: '开始节次',
                value: _startSection,
                items: [
                  for (var index = 0; index < scheduleTimes.length; index++)
                    DropdownMenuItem<int>(
                      value: index,
                      child: Text('第 ${index + 1} 节'),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) {
                    return;
                  }
                  setState(() {
                    _startSection = value;
                    final limit = scheduleTimes.length - _startSection;
                    if (_sectionCount > limit) {
                      _sectionCount = limit;
                    }
                  });
                },
              ),
              const SizedBox(height: 12),
              _DropdownField<int>(
                label: '持续节数',
                value: _sectionCount,
                items: [
                  for (var count = 1; count <= maxCount; count++)
                    DropdownMenuItem<int>(
                      value: count,
                      child: Text('$count 节'),
                    ),
                ],
                onChanged: (value) => setState(() => _sectionCount = value!),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentDeep(context),
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: const Text('保存课程'),
          ),
        ),
      ],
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
    });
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
          startSection: _startSection,
          sectionCount: _sectionCount,
          color: widget.initialCourse?.color,
        ),
      );
    } on FormatException catch (error) {
      _showError(error.message);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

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
  const _Field({required this.controller, required this.label, this.hintText});

  final TextEditingController controller;
  final String label;
  final String? hintText;

  @override
  Widget build(BuildContext context) {
    // 描边与 `query_form_fields.dart` 一个口径：cardSoft 填充在白卡上只差 2%
    // 亮度，没有这条边线输入框会「消失」。
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide(color: AppColors.divider(context)),
    );
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        filled: true,
        fillColor: AppColors.cardSoft(context),
        border: border,
        enabledBorder: border,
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
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide(color: AppColors.divider(context)),
    );
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppColors.cardSoft(context),
        border: border,
        enabledBorder: border,
      ),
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
