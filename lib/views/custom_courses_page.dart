import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../viewmodels/custom_courses_view_model.dart';
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';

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
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => openCustomCourseEditor(context),
            backgroundColor: AppColors.primaryDeep,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add_rounded),
            label: const Text('添加课程'),
          ),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: courses.isEmpty
                ? const _EmptyCustomCourseView()
                : ListView(
                    children: [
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

Future<void> openCustomCourseEditor(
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
            builder: (_) => CustomCourseEditorPage(
              initialCourse: initialCourse,
              initialDayIndex: initialDayIndex,
              initialStartSection: initialStartSection,
              initialWeeks: initialWeeks,
            ),
          ),
        );
  if (result == null) {
    return;
  }
  if (initialCourse == null) {
    await viewModel.addCustomCourse(result);
  } else {
    await viewModel.updateCustomCourse(result);
  }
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
                      '${scheduleDays[course.dayIndex]} · 第 ${course.startSection + 1}-${course.endSection} 节',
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
                icon: const Icon(Icons.delete_outline_rounded),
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

  String _formatWeeks(List<int> weeks) {
    if (weeks.isEmpty) {
      return '第 1 周';
    }
    final sorted = [...weeks]..sort();
    return '第 ${sorted.first}${sorted.length > 1 ? '-${sorted.last}' : ''} 周';
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('删除课程'),
          content: Text('确定删除“${course.title}”吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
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
          Icon(icon, size: 16, color: AppColors.primaryDeep),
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
            const Icon(
              Icons.edit_calendar_outlined,
              size: 40,
              color: AppColors.primaryDeep,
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
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initialCourse == null ? '添加课程' : '编辑课程'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        children: [
          _CustomCourseEditorForm(
            initialCourse: widget.initialCourse,
            initialDayIndex: widget.initialDayIndex,
            initialStartSection: widget.initialStartSection,
            initialWeeks: widget.initialWeeks,
            onSubmitted: (course) => Navigator.of(context).pop(course),
          ),
        ],
      ),
    );
  }
}

class _CustomCourseEditorDialog extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Dialog(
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
                        initialCourse == null ? '添加课程' : '编辑课程',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _CustomCourseEditorForm(
                  initialCourse: initialCourse,
                  initialDayIndex: initialDayIndex,
                  initialStartSection: initialStartSection,
                  initialWeeks: initialWeeks,
                  onSubmitted: (course) => Navigator.of(context).pop(course),
                ),
              ],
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
  });

  final CourseBlockData? initialCourse;
  final int? initialDayIndex;
  final int? initialStartSection;
  final List<int>? initialWeeks;
  final ValueChanged<CourseBlockData> onSubmitted;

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
  late final TextEditingController _locationController;
  late final TextEditingController _teacherController;
  late final TextEditingController _weeksController;

  late int _dayIndex;
  late int _startSection;
  late int _sectionCount;

  @override
  void initState() {
    super.initState();
    final course = widget.initialCourse;
    _titleController = TextEditingController(text: course?.title ?? '');
    _noteController = TextEditingController(text: course?.note ?? '');
    _locationController = TextEditingController(text: course?.location ?? '');
    _teacherController = TextEditingController(text: course?.teacher ?? '');
    _weeksController = TextEditingController(
      text: course != null
          ? viewModel.weeksToInput(course.activeWeeks)
          : viewModel.weeksToInput(widget.initialWeeks ?? const [1]),
    );
    _dayIndex = course?.dayIndex ?? widget.initialDayIndex ?? 0;
    _startSection = course?.startSection ?? widget.initialStartSection ?? 0;
    _sectionCount = course?.sectionCount ?? 2;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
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
              const SizedBox(height: 12),
              _Field(
                controller: _noteController,
                label: '备注',
                hintText: '例如 分组汇报 / 带电脑',
              ),
              const SizedBox(height: 12),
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
              backgroundColor: AppColors.primaryDeep,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: const Text('保存课程'),
          ),
        ),
      ],
    );
  }

  void _submit() {
    try {
      widget.onSubmitted(
        viewModel.buildCourse(
          id: widget.initialCourse?.id ?? '',
          title: _titleController.text,
          weeks: _weeksController.text,
          note: _noteController.text,
          location: _locationController.text,
          teacher: _teacherController.text,
          dayIndex: _dayIndex,
          startSection: _startSection,
          sectionCount: _sectionCount,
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
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        filled: true,
        fillColor: AppColors.cardSoft(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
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
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppColors.cardSoft(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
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
