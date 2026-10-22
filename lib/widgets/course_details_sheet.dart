import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_block_data.dart';
import '../models/course_overlap_order.dart';
import '../views/custom_courses_page.dart' deferred as custom_courses_page;
import '../viewmodels/schedule_view_model.dart';
import 'app_confirm_dialog.dart';
import 'detail_row.dart';

/// 展示周视图和日视图共用的课程详情面板。
Future<void> showCourseDetailsSheet(
  BuildContext context, {
  required CourseBlockData course,
  required List<CourseBlockData> courses,
  required List<String> days,
  required List<String> times,
  required List<String> endTimes,
  required int? currentWeek,
}) async {
  final dependencies = AppScope.of(context);
  final viewModel = dependencies.schedule;
  final settings = dependencies.settings;
  final related = _relatedCourses(courses, course);
  final groupKey = courseOverlapGroupKey(related);
  var sheetCourses = applyCourseOverlapOrder(
    related,
    settings.courseOverlapOrders[groupKey],
  );

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setSheetState) {
          void replaceCourse(
            CourseBlockData target,
            CourseBlockData updatedCourse,
          ) {
            setSheetState(() {
              sheetCourses = [
                for (final current in sheetCourses)
                  _sameCourseIdentity(current, target)
                      ? viewModel.effectiveCourse(
                          updatedCourse,
                          week: currentWeek,
                        )
                      : current,
              ];
            });
          }

          final maxSheetHeight = MediaQuery.of(context).size.height * 0.88;
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetHeight),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.card(context),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(32),
                ),
              ),
              child: SafeArea(
                top: false,
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                    if (sheetCourses.length == 1) ...[
                      Text(
                        '课程详情',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppColors.textPrimary(context),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ] else ...[
                      Row(
                        children: [
                          Icon(
                            Icons.drag_indicator_rounded,
                            size: 16,
                            color: AppColors.textSecondary(context),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '长按卡片可调整上下顺序',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    _RelatedCourseList(
                      courses: sheetCourses,
                      currentWeek: currentWeek,
                      days: days,
                      times: times,
                      endTimes: endTimes,
                      viewModel: viewModel,
                      onReorder: (oldIndex, newIndex) {
                        final reordered = [...sheetCourses];
                        reordered.insert(
                          newIndex,
                          reordered.removeAt(oldIndex),
                        );
                        setSheetState(() => sheetCourses = reordered);
                        settings.saveCourseOverlapOrder(
                          groupKey,
                          courseOverlapOrderOf(reordered),
                        );
                      },
                      onCourseUpdated: replaceCourse,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _RelatedCourseList extends StatelessWidget {
  const _RelatedCourseList({
    required this.courses,
    required this.currentWeek,
    required this.days,
    required this.times,
    required this.endTimes,
    required this.viewModel,
    required this.onReorder,
    required this.onCourseUpdated,
  });

  final List<CourseBlockData> courses;
  final int? currentWeek;
  final List<String> days;
  final List<String> times;
  final List<String> endTimes;
  final ScheduleViewModel viewModel;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(CourseBlockData target, CourseBlockData updated)
  onCourseUpdated;

  @override
  Widget build(BuildContext context) {
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: courses.length,
      onReorderItem: onReorder,
      proxyDecorator: (child, index, animation) => AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final progress = Curves.easeInOut.transform(animation.value);
          return Transform.scale(
            scale: 1 + 0.02 * progress,
            child: Material(
              color: Colors.transparent,
              elevation: 8 * progress,
              shadowColor: AppColors.shadow(context),
              borderRadius: BorderRadius.circular(22),
              child: child,
            ),
          );
        },
        child: child,
      ),
      itemBuilder: (context, index) {
        final item = courses[index];
        return ReorderableDelayedDragStartListener(
          key: ValueKey(courseOrderIdentity(item)),
          index: index,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: index == courses.length - 1 ? 0 : 10,
            ),
            child: _CourseDetailCard(
              item: item,
              currentWeek: currentWeek,
              days: days,
              times: times,
              endTimes: endTimes,
              viewModel: viewModel,
              onCourseUpdated: (updatedCourse) =>
                  onCourseUpdated(item, updatedCourse),
            ),
          ),
        );
      },
    );
  }
}

class _CourseDetailCard extends StatelessWidget {
  const _CourseDetailCard({
    required this.item,
    required this.currentWeek,
    required this.days,
    required this.times,
    required this.endTimes,
    required this.viewModel,
    required this.onCourseUpdated,
  });

  final CourseBlockData item;
  final int? currentWeek;
  final List<String> days;
  final List<String> times;
  final List<String> endTimes;
  final ScheduleViewModel viewModel;
  final ValueChanged<CourseBlockData> onCourseUpdated;

  @override
  Widget build(BuildContext context) {
    final isExamItem = item.source == CourseDataSource.exam;
    final appliedAdjustment = viewModel.appliedAdjustment(item);
    final originalCourse = viewModel.originalCourseOf(item);
    final locationText = _detailLocation(
      item.location,
      annotateBuilding: AppScope.of(context).settings.showBuildingHintInDetail,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: AppColors.courseCardColor(context, item.color),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (item.sourceLabel.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.card(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    item.sourceLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDeep,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (item.courseCode.isNotEmpty)
            DetailRow(label: '课程号', value: item.courseCode),
          if (item.credit.isNotEmpty)
            DetailRow(label: '学分', value: item.credit),
          DetailRow(label: isExamItem ? '考试地点' : '上课地点', value: locationText),
          DetailRow(label: isExamItem ? '安排类型' : '上课老师', value: item.teacher),
          if (item.hasNoteForWeek(currentWeek))
            DetailRow(
              label: currentWeek == null ? '备注' : '第 $currentWeek 周备注',
              value: item.noteForWeek(currentWeek),
            ),
          if (appliedAdjustment != null)
            DetailRow(
              label: '本地调整',
              value: appliedAdjustment.describe(original: originalCourse),
            ),
          if (viewModel.courseOverrideOf(item) != null)
            const DetailRow(label: '本地编辑', value: '已整体修改课程信息（「还原」可恢复教务原值）'),
          DetailRow(
            label: isExamItem ? '考试时间' : '上课时间',
            value:
                '${days[item.dayIndex]}  ${_formatSectionRange(item)}\n'
                '${_formatClockRange(item, times: times, endTimes: endTimes)}',
          ),
          DetailRow(
            label: isExamItem ? '考试周次' : '上课周次',
            value: _formatWeeks(item.activeWeeks),
          ),
          if (!isExamItem) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (viewModel.adjustmentsFor(item).isNotEmpty ||
                    viewModel.courseOverrideOf(item) != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppColors.textSecondary(context),
                    ),
                    onPressed: () =>
                        _resetCourse(context, item, viewModel, onCourseUpdated),
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    label: const Text('还原'),
                  ),
                if (item.source == CourseDataSource.custom)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppColors.primaryDeep,
                    ),
                    onPressed: () => _deleteCustomCourse(context, item),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('删除'),
                  ),
                const Spacer(),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () async {
                    final updatedCourse = await _editCourse(
                      context,
                      item,
                      viewModel,
                      currentWeek,
                    );
                    if (!context.mounted || updatedCourse == null) return;
                    onCourseUpdated(updatedCourse);
                  },
                  icon: const Icon(
                    Icons.edit_rounded,
                    color: AppColors.primaryDeep,
                  ),
                  label: const Text('编辑'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<CourseBlockData?> _editCourse(
  BuildContext context,
  CourseBlockData course,
  ScheduleViewModel viewModel,
  int? currentWeek,
) async {
  final baseCourse = course.source == CourseDataSource.custom
      ? course
      : (viewModel.courseOverrideOf(course) ??
            viewModel.originalCourseOf(course) ??
            course);
  await custom_courses_page.loadLibrary();
  if (!context.mounted) return null;
  final updated = await custom_courses_page.openCustomCourseEditor(
    context,
    initialCourse: baseCourse,
    useDialog: true,
  );
  if (updated == null) return null;
  return viewModel.effectiveCourse(updated, week: currentWeek);
}

Future<void> _deleteCustomCourse(
  BuildContext context,
  CourseBlockData course,
) async {
  final dependencies = AppScope.of(context);
  final navigator = Navigator.of(context);
  final confirmed = await showAppConfirmDialog(
    context,
    title: '删除课程',
    message: '确定删除“${course.title}”吗？删除后不可恢复。',
    confirmLabel: '删除',
  );
  if (!confirmed) return;
  await dependencies.customCourses.deleteCustomCourse(course.id);
  if (context.mounted) navigator.pop();
}

Future<void> _resetCourse(
  BuildContext context,
  CourseBlockData course,
  ScheduleViewModel viewModel,
  ValueChanged<CourseBlockData> onCourseUpdated,
) async {
  final confirmed = await showAppConfirmDialog(
    context,
    title: '重置本地调整',
    message:
        '将清除「${course.title}」的全部本地修改（整体编辑、时间、地点），'
        '恢复为教务系统原值。备注会保留。',
    confirmLabel: '重置',
  );
  if (!confirmed || !context.mounted) return;
  AppScope.of(context).diagnostics.addAction('重置本地调整', detail: course.title);
  await viewModel.clearAdjustments(course);
  await viewModel.removeCourseOverride(course);
  if (!context.mounted) return;
  onCourseUpdated(viewModel.originalCourseOf(course) ?? course);
}

List<CourseBlockData> _relatedCourses(
  List<CourseBlockData> courses,
  CourseBlockData target,
) {
  final items = courses.where((course) => course.overlapsWith(target)).toList();
  items.sort((left, right) {
    final durationCompare = left.sectionCount.compareTo(right.sectionCount);
    if (durationCompare != 0) return durationCompare;
    final startCompare = left.startSection.compareTo(right.startSection);
    if (startCompare != 0) return startCompare;
    return left.title.compareTo(right.title);
  });
  return items;
}

bool _sameCourseIdentity(CourseBlockData left, CourseBlockData right) {
  if (left.id.isNotEmpty && right.id.isNotEmpty) {
    return left.id == right.id;
  }
  return left.source == right.source &&
      left.title == right.title &&
      left.location == right.location &&
      left.teacher == right.teacher &&
      left.dayIndex == right.dayIndex &&
      left.startSection == right.startSection &&
      left.sectionCount == right.sectionCount &&
      listEquals(left.activeWeeks, right.activeWeeks);
}

String _formatSectionRange(CourseBlockData course) {
  final start = course.startSection + 1;
  final end = course.startSection + course.sectionCount;
  return '第 $start-$end 节';
}

String _formatClockRange(
  CourseBlockData course, {
  required List<String> times,
  required List<String> endTimes,
}) {
  final startIndex = course.startSection.clamp(0, times.length - 1).toInt();
  final endIndex = (course.startSection + course.sectionCount - 1)
      .clamp(0, endTimes.length - 1)
      .toInt();
  return '${times[startIndex]} - ${endTimes[endIndex]}';
}

String _formatWeeks(List<int> weeks) {
  if (weeks.isEmpty) return '暂无周次信息';
  final sorted = [...weeks]..sort();
  final ranges = <String>[];
  var rangeStart = sorted.first;
  var previous = sorted.first;
  for (var index = 1; index < sorted.length; index++) {
    final current = sorted[index];
    if (current == previous + 1) {
      previous = current;
    } else {
      ranges.add(
        rangeStart == previous ? '$rangeStart' : '$rangeStart-$previous',
      );
      rangeStart = current;
      previous = current;
    }
  }
  ranges.add(rangeStart == previous ? '$rangeStart' : '$rangeStart-$previous');
  return '第 ${ranges.join('、')} 周';
}

String _detailLocation(String location, {required bool annotateBuilding}) {
  if (!annotateBuilding || location.contains('江阴')) return location;
  final building = _buildingForRomanNumeral(location);
  if (building == null) return location;
  return '$location（南京 $building）';
}

String? _buildingForRomanNumeral(String location) {
  if (location.contains('Ⅳ')) return '第四教学楼';
  if (location.contains('Ⅲ')) return '第三教学楼';
  if (location.contains('Ⅱ')) return '第二教学楼';
  if (location.contains('Ⅰ')) return '第一教学楼';
  final match = RegExp(
    r'(?:^|[^A-Za-z])(IV|III|II|I)(?![A-Za-z])',
  ).firstMatch(location);
  switch (match?.group(1)) {
    case 'IV':
      return '第四教学楼';
    case 'III':
      return '第三教学楼';
    case 'II':
      return '第二教学楼';
    case 'I':
      return '第一教学楼';
  }
  return null;
}
