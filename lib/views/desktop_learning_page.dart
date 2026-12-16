import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_page_route.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../models/course_block_data.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_field.dart';
import '../widgets/desktop/desktop_panel.dart';
import 'course_location_page.dart';
import 'course_outline_page.dart';
import 'experiment_page.dart';

/// 桌面端「大纲 / 实验」模块。
///
/// 一个模块承载两类学习资料：
/// - 课程大纲：从当前课表里取有课程号的课，点开直接看大纲；也能跳到全校课程
///   查询继续找别的课；
/// - 实验安排：嵌入现有实验系统页面，保留它的学期切换与刷新。
///
/// 两块内容用 `IndexedStack` 懒加载：默认只显示大纲列表，第一次切到实验才创建
/// `ExperimentPage` 并发起网络请求，不让打开这个模块就等网络。
class DesktopLearningPage extends StatefulWidget {
  const DesktopLearningPage({super.key});

  @override
  State<DesktopLearningPage> createState() => _DesktopLearningPageState();
}

class _DesktopLearningPageState extends State<DesktopLearningPage> {
  final TextEditingController _search = TextEditingController();
  final GlobalKey<ExperimentPageState> _experimentKey =
      GlobalKey<ExperimentPageState>();
  int _tab = 0;
  bool _experimentVisited = false;
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (index == _tab) return;
    setState(() {
      _tab = index;
      if (index == 1) _experimentVisited = true;
    });
  }

  Future<void> _openCourseLocation() {
    return Navigator.of(context).push(
      appPageRoute<void>(
        context: context,
        builder: (_) => const CourseLocationPage(),
        settings: const RouteSettings(name: '/course-location'),
      ),
    );
  }

  void _openOutline(CourseBlockData course) {
    Navigator.of(context).push(
      appPageRoute<void>(
        context: context,
        builder: (_) => CourseOutlinePage(
          courseCode: course.courseCode,
          courseName: course.title,
        ),
        settings: const RouteSettings(name: '/course-outline'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 22, 28, 0),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: DesktopPageHeader(
                title: '大纲与实验',
                subtitle: '查看已选课程的教学大纲与实验安排',
                trailing: [
                  _LearningTabSwitch(value: _tab, onChanged: _selectTab),
                  if (_tab == 1)
                    Tooltip(
                      message: '刷新实验安排',
                      child: IconButton(
                        onPressed: () => unawaited(
                          Future<void>.microtask(
                            () => _experimentKey.currentState?.reload(),
                          ),
                        ),
                        icon: Icon(
                          Icons.refresh_rounded,
                          size: 20,
                          color: AppColors.textSecondary(context),
                        ),
                        style: IconButton.styleFrom(
                          fixedSize: const Size(36, 36),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: IndexedStack(
            index: _tab,
            children: [
              _buildOutlineTab(context),
              if (_experimentVisited)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: ExperimentPage(key: _experimentKey, embedded: true),
                  ),
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOutlineTab(BuildContext context) {
    final schedule = AppScope.of(context).schedule;
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    // 同一课程号只列一次；列表只包含能打开大纲的课程（有课程号）。
    final seen = <String>{};
    final courses = <CourseBlockData>[];
    for (final course in schedule.scheduleCourses) {
      if (course.courseCode.isEmpty) continue;
      if (seen.add(course.courseCode)) courses.add(course);
    }
    courses.sort((a, b) => a.title.compareTo(b.title));
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? courses
        : courses
              .where(
                (course) =>
                    course.title.toLowerCase().contains(query) ||
                    course.courseCode.toLowerCase().contains(query) ||
                    course.teacher.toLowerCase().contains(query),
              )
              .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _search,
                      hintText: '搜索课程名、课程号或教师',
                      prefixIcon: Icons.search_rounded,
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Tooltip(
                    message: '搜索全校课程与大纲',
                    child: IconButton.outlined(
                      onPressed: () => unawaited(_openCourseLocation()),
                      icon: Icon(
                        Icons.travel_explore_rounded,
                        size: 20,
                        color: AppColors.accentDeep(context),
                      ),
                      style: IconButton.styleFrom(
                        fixedSize: const Size(44, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (courses.isEmpty)
                Expanded(
                  child: AppEmptyState(
                    icon: Icons.menu_book_outlined,
                    title: '还没有可查大纲的课程',
                    message: '登录教务并同步课表后，这里会列出本学期有课程号的课程；也可以先搜索全校课程。',
                    actions: [
                      FilledButton.icon(
                        onPressed: () => unawaited(_openCourseLocation()),
                        icon: const Icon(
                          Icons.travel_explore_rounded,
                          size: 18,
                        ),
                        label: const Text('搜索全校课程'),
                      ),
                    ],
                  ),
                )
              else if (filtered.isEmpty)
                Expanded(
                  child: AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: '没有匹配的课程',
                    message: '换个关键词试试，或清除搜索查看全部课程。',
                    actions: [
                      OutlinedButton(
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                        child: const Text('清除搜索'),
                      ),
                    ],
                  ),
                )
              else
                Expanded(
                  child: DesktopPanel(
                    padding: EdgeInsets.zero,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 58,
                        color: AppColors.divider(
                          context,
                        ).withValues(alpha: 0.55),
                      ),
                      itemBuilder: (context, index) {
                        final course = filtered[index];
                        return _OutlineRow(
                          course: course,
                          primary: primary,
                          secondary: secondary,
                          onTap: () => _openOutline(course),
                        );
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                '${filtered.length} 门课程可查大纲',
                style: AppType.caption.copyWith(color: secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OutlineRow extends StatelessWidget {
  const _OutlineRow({
    required this.course,
    required this.primary,
    required this.secondary,
    required this.onTap,
  });

  final CourseBlockData course;
  final Color primary;
  final Color secondary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final meta = [
      course.courseCode,
      if (course.teacher.isNotEmpty) course.teacher,
    ].join('  ·  ');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.menu_book_outlined,
                  size: 17,
                  color: AppColors.accentDeep(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      course.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: primary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: secondary, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: secondary.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LearningTabSwitch extends StatelessWidget {
  const _LearningTabSwitch({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const labels = ['课程大纲', '实验安排'];
    const icons = [Icons.menu_book_outlined, Icons.science_outlined];
    final divider = AppColors.divider(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: divider.withValues(alpha: 0.7), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            Semantics(
              button: true,
              selected: i == value,
              label: labels[i],
              child: Material(
                color: i == value
                    ? AppColors.card(context)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icons[i],
                          size: 15,
                          color: i == value
                              ? AppColors.accentDeep(context)
                              : AppColors.textSecondary(context),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          labels[i],
                          style: TextStyle(
                            color: i == value
                                ? AppColors.accentDeep(context)
                                : AppColors.textSecondary(context),
                            fontSize: 12,
                            fontWeight: i == value
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
