import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_scope.dart';
import '../viewmodels/schedule_view_model.dart';
import '../app/app_colors.dart';
import '../models/course_block_data.dart';
import '../models/week_spec.dart';
import 'detail_row.dart';

class ScheduleGrid extends StatefulWidget {
  const ScheduleGrid({
    super.key,
    required this.days,
    this.headerDates,
    this.highlightedDayIndex,
    required this.times,
    required this.endTimes,
    required this.courses,
    this.currentWeek,
    this.backgroundImageBytes,
    this.backgroundImageOpacity = 0.32,
    this.transitionKey = 0,
    this.transitionDirection = 1,
    this.onEmptySlotLongPress,
  });

  final List<String> days;
  final List<String>? headerDates;
  final int? highlightedDayIndex;
  final List<String> times;
  final List<String> endTimes;
  final List<CourseBlockData> courses;

  /// 当前显示的周次；为空表示整学期视图（此时用全部周次共用的备注）。
  final int? currentWeek;
  final Uint8List? backgroundImageBytes;
  final double backgroundImageOpacity;
  final int transitionKey;
  final int transitionDirection;
  final FutureOr<void> Function(int dayIndex, int startSection)?
  onEmptySlotLongPress;

  @override
  State<ScheduleGrid> createState() => _ScheduleGridState();
}

class _ScheduleGridState extends State<ScheduleGrid> {
  late final ScheduleViewModel viewModel = AppScope.of(context).schedule;
  late final ScrollController _verticalController;

  @override
  void initState() {
    super.initState();
    _verticalController = ScrollController();
  }

  @override
  void dispose() {
    _verticalController.dispose();
    super.dispose();
  }

  void _showCourseDetails(CourseBlockData course) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        var courses = _relatedCourses(course);
        return StatefulBuilder(
          builder: (context, setSheetState) {
            // 高度随内容自适应，最多占屏 88%，内容不多时不再留大片空白，
            // 只有真正放不下时才允许滚动。
            final maxSheetHeight = MediaQuery.of(context).size.height * 0.88;
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxSheetHeight),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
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
                      if (courses.length == 1) ...[
                        Text(
                          '课程详情',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: AppColors.textPrimary(context),
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      for (var index = 0; index < courses.length; index++) ...[
                        if (index > 0) const SizedBox(height: 10),
                        _buildCourseDetailCard(
                          context,
                          item: courses[index],
                          onNoteUpdated: (updatedCourse) {
                            setSheetState(() {
                              courses = [
                                for (final current in courses)
                                  _sameCourseIdentity(current, courses[index])
                                      ? updatedCourse
                                      : current,
                              ];
                            });
                          },
                        ),
                      ],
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

  Widget _buildCourseDetailCard(
    BuildContext context, {
    required CourseBlockData item,
    required ValueChanged<CourseBlockData> onNoteUpdated,
  }) {
    final isExamItem = item.source == CourseDataSource.exam;
    // 详情页不删「江阴」，只按需在地址后补注教学楼。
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
                    style: TextStyle(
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
          DetailRow(
            label: isExamItem ? '考试地点' : '上课地点',
            value: locationText,
          ),
          DetailRow(label: isExamItem ? '安排类型' : '上课老师', value: item.teacher),
          if (item.hasNoteForWeek(widget.currentWeek))
            DetailRow(
              label: widget.currentWeek == null
                  ? '备注'
                  : '第 ${widget.currentWeek} 周备注',
              value: item.noteForWeek(widget.currentWeek),
            ),
          DetailRow(
            label: isExamItem ? '考试时间' : '上课时间',
            value:
                '${widget.days[item.dayIndex]}  ${_formatSectionRange(item)}\n${_formatClockRange(item)}',
          ),
          DetailRow(
            label: isExamItem ? '考试周次' : '上课周次',
            value: _formatWeeks(item.activeWeeks),
          ),
          if (!isExamItem) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () async {
                  final updatedCourse = await _editCourseNote(item);
                  if (!mounted || updatedCourse == null) {
                    return;
                  }
                  onNoteUpdated(updatedCourse);
                },
                icon: Icon(
                  item.hasNoteForWeek(widget.currentWeek)
                      ? Icons.edit_note_rounded
                      : Icons.note_add_outlined,
                  color: AppColors.primaryDeep,
                ),
                label: Text(
                  item.hasNoteForWeek(widget.currentWeek) ? '修改备注' : '添加备注',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<CourseBlockData?> _editCourseNote(CourseBlockData course) async {
    final week = widget.currentWeek;
    final currentNote = course.noteForWeek(week);
    // 这条备注原来覆盖的周次，回显成「3-5」这样的表达式。
    final initialWeeks = course.weeksWithNote(currentNote);
    final weekText = week == null ? '当前未选择' : '当前第$week周';
    final result = await showDialog<_CourseNoteResult>(
      context: context,
      builder: (context) {
        final existingWeeks = course.weekNotes.keys.toList()..sort();
        return _CourseNoteDialog(
          initialNote: currentNote,
          title: currentNote.isEmpty ? '添加备注' : '修改备注',
          weekHint: '$weekText。请输入想要对该课程添加备注的周次号。例如：1,3-5,7-12 ，留空则为全学期',
          initialWeeks: initialWeeks,
          existingWeeks: existingWeeks,
        );
      },
    );
    if (result == null) {
      return null;
    }
    return viewModel.updateCourseNote(
      course,
      note: result.note,
      weeks: result.weeks,
      clearWeeks: result.clearWeeks,
    );
  }

  List<CourseBlockData> _relatedCourses(CourseBlockData target) {
    final items = widget.courses
        .where((course) => course.overlapsWith(target))
        .toList();
    items.sort((left, right) {
      final durationCompare = left.sectionCount.compareTo(right.sectionCount);
      if (durationCompare != 0) {
        return durationCompare;
      }
      final startCompare = left.startSection.compareTo(right.startSection);
      if (startCompare != 0) {
        return startCompare;
      }
      return left.title.compareTo(right.title);
    });
    return items;
  }

  String _formatSectionRange(CourseBlockData course) {
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    return '第 $start-$end 节';
  }

  String _formatCardSectionRange(CourseBlockData course) {
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    return '$start-$end节';
  }

  String _formatClockRange(CourseBlockData course) {
    final startIndex = course.startSection
        .clamp(0, widget.times.length - 1)
        .toInt();
    final endIndex = (course.startSection + course.sectionCount - 1)
        .clamp(0, widget.endTimes.length - 1)
        .toInt();
    return '${widget.times[startIndex]} - ${widget.endTimes[endIndex]}';
  }

  Widget _buildScaleDownLine({
    required String text,
    required double fontSize,
    required Color color,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    return SizedBox(
      width: double.infinity,
      height: fontSize * 1.45,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            text,
            softWrap: false,
            style: TextStyle(
              fontSize: fontSize,
              color: color,
              fontWeight: fontWeight,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }

  /// 为每个课程计算重叠层号：与它重叠且在它之前的课程数量。
  ///
  /// 互相重叠的课程一定拿到不同层号，逐层错开后下层卡片不会被完全盖住。
  List<int> _overlapLayers() {
    final layers = List<int>.filled(widget.courses.length, 0);
    for (var index = 0; index < widget.courses.length; index++) {
      final course = widget.courses[index];
      var layer = 0;
      for (var previous = 0; previous < index; previous++) {
        if (widget.courses[previous].overlapsWith(course)) {
          layer++;
        }
      }
      layers[index] = layer;
    }
    return layers;
  }

  bool _hasOverlappingCourse(CourseBlockData target) {
    return widget.courses.any(
      (course) =>
          !_sameCourseIdentity(course, target) && course.overlapsWith(target),
    );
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

  bool _hasCourseAtSlot(int dayIndex, int sectionIndex) {
    return widget.courses.any(
      (course) =>
          course.dayIndex == dayIndex &&
          course.startSection <= sectionIndex &&
          sectionIndex < course.endSection,
    );
  }

  int? _sectionIndexForOffset(
    double dy, {
    required double headerHeight,
    required List<double> sectionUnits,
    required double rowHeight,
  }) {
    if (dy < headerHeight) {
      return null;
    }
    final relativeY = dy - headerHeight;
    var accumulatedHeight = 0.0;
    for (var index = 0; index < sectionUnits.length; index++) {
      accumulatedHeight += sectionUnits[index] * rowHeight;
      if (relativeY < accumulatedHeight) {
        return index;
      }
    }
    return null;
  }

  void _handleLongPressAtPosition(
    Offset localPosition, {
    required double timeColumnWidth,
    required double dayColumnWidth,
    required double headerHeight,
    required List<double> sectionUnits,
    required double rowHeight,
  }) {
    final callback = widget.onEmptySlotLongPress;
    if (callback == null) {
      return;
    }
    if (localPosition.dx < timeColumnWidth || localPosition.dy < headerHeight) {
      return;
    }
    final dayIndex = ((localPosition.dx - timeColumnWidth) / dayColumnWidth)
        .floor();
    if (dayIndex < 0 || dayIndex >= widget.days.length) {
      return;
    }
    final sectionIndex = _sectionIndexForOffset(
      localPosition.dy,
      headerHeight: headerHeight,
      sectionUnits: sectionUnits,
      rowHeight: rowHeight,
    );
    if (sectionIndex == null || _hasCourseAtSlot(dayIndex, sectionIndex)) {
      return;
    }
    callback(dayIndex, sectionIndex);
  }

  String _formatWeeks(List<int> weeks) {
    if (weeks.isEmpty) {
      return '暂无周次信息';
    }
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
    ranges.add(
      rangeStart == previous ? '$rangeStart' : '$rangeStart-$previous',
    );
    return '第 ${ranges.join('、')} 周';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 848.0;
        final viewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 940.0;
        // 时间栏按视口比例收窄（28~34），把省下的宽度让给课程列；
        // 列内文字用 FittedBox 缩放，窄一点也不会被截断。
        final timeColumnWidth = math.min(
          viewportWidth,
          (viewportWidth * 0.08).clamp(28.0, 34.0),
        );
        final dayColumnWidth =
            (viewportWidth - timeColumnWidth) / widget.days.length;
        // Keep the whole week visible; adapt text to its actual column width
        // instead of enforcing a minimum width that requires horizontal scroll.
        final compactMode = dayColumnWidth < 88.0;
        final hasHeaderDates =
            widget.headerDates != null &&
            widget.headerDates!.length == widget.days.length;
        final sectionUnits = [
          for (final time in widget.times) time == '网课' ? 1.8 : 1.0,
        ];
        final totalSectionUnits = sectionUnits.fold<double>(
          0,
          (sum, value) => sum + value,
        );
        final headerHeight =
            (viewportHeight *
                    (hasHeaderDates
                        ? (compactMode ? 0.068 : 0.082)
                        : (compactMode ? 0.05 : 0.062)))
                .clamp(
                  hasHeaderDates
                      ? (compactMode ? 38.0 : 46.0)
                      : (compactMode ? 28.0 : 36.0),
                  hasHeaderDates
                      ? (compactMode ? 50.0 : 66.0)
                      : (compactMode ? 38.0 : 50.0),
                )
                .toDouble();
        final rowHeight = (viewportHeight - headerHeight) / totalSectionUnits;
        final totalWidth = viewportWidth;
        final totalHeight = headerHeight + totalSectionUnits * rowHeight;
        double sectionTop(int sectionIndex) {
          var unitsBefore = 0.0;
          for (
            var index = 0;
            index < sectionIndex && index < sectionUnits.length;
            index++
          ) {
            unitsBefore += sectionUnits[index];
          }
          return headerHeight + unitsBefore * rowHeight;
        }

        double sectionHeight(int sectionIndex, int sectionCount) {
          var units = 0.0;
          final end = (sectionIndex + sectionCount).clamp(
            0,
            sectionUnits.length,
          );
          for (var index = sectionIndex; index < end; index++) {
            units += sectionUnits[index];
          }
          return units * rowHeight;
        }

        final courseInset = (math.min(dayColumnWidth, rowHeight) * 0.06).clamp(
          4.0,
          8.0,
        );
        final courseRadius = (math.min(dayColumnWidth, rowHeight) * 0.18).clamp(
          6.0,
          8.0,
        );
        final titleFontSize = (dayColumnWidth * (compactMode ? 0.17 : 0.13))
            .clamp(compactMode ? 8.5 : 12.0, compactMode ? 12.0 : 15.0)
            .toDouble();
        final bodyFontSize = (dayColumnWidth * (compactMode ? 0.14 : 0.1))
            .clamp(compactMode ? 7.5 : 10.0, compactMode ? 10.0 : 12.5)
            .toDouble();
        // 教室与下方「x-x节」共用同一字号，保持卡片内的信息层级一致。
        final metaFontSize = bodyFontSize + (compactMode ? 0.6 : 1.0);
        final overlapIndicatorColor = AppColors.isDark(context)
            ? const Color(0xFFFFFFFF)
            : const Color(0xFFFFFFFF);
        final primaryTextColor = AppColors.textPrimary(context);
        final secondaryTextColor = AppColors.textSecondary(context);
        final dividerColor = AppColors.divider(context);
        final highlightColor = AppColors.isDark(context)
            ? const Color(0x223E8ED0)
            : const Color(0x709A8AE6);
        final highlightEdgeColor = AppColors.isDark(context)
            ? const Color(0xAA7EC8FF)
            : const Color(0x908F7BFF);
        // 重叠课程逐层错开几像素，保证下层卡片始终露出一角可点可见。
        // 设置里关掉后回到原始的完全重叠排布。
        final overlapLayers = _overlapLayers();
        final overlapStep = viewModel.overlapOffsetEnabled
            ? (compactMode ? 4.0 : 6.0)
            : 0.0;
        final showStartTime = viewModel.showSectionStartTime;
        final showEndTime = viewModel.showSectionEndTime;

        return Scrollbar(
          controller: _verticalController,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _verticalController,
            primary: false,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPressStart: (details) {
                _handleLongPressAtPosition(
                  details.localPosition,
                  timeColumnWidth: timeColumnWidth,
                  dayColumnWidth: dayColumnWidth,
                  headerHeight: headerHeight,
                  sectionUnits: sectionUnits,
                  rowHeight: rowHeight,
                );
              },
              child: SizedBox(
                width: totalWidth,
                height: totalHeight,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.scheduleGridBackground(context),
                          image: widget.backgroundImageBytes == null
                              ? null
                              : DecorationImage(
                                  image: MemoryImage(
                                    widget.backgroundImageBytes!,
                                  ),
                                  fit: BoxFit.cover,
                                  alignment: Alignment.center,
                                  opacity: widget.backgroundImageOpacity,
                                ),
                        ),
                      ),
                    ),
                    for (var index = 0; index <= widget.days.length; index++)
                      Positioned(
                        left: timeColumnWidth + index * dayColumnWidth,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 0.5, color: dividerColor),
                      ),
                    for (var index = 0; index <= widget.times.length; index++)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: index == widget.times.length
                            ? totalHeight
                            : sectionTop(index),
                        child: Container(height: 0.5, color: dividerColor),
                      ),
                    // Positioned(
                    //   left: 0,
                    //   top: 0,
                    //   width: timeColumnWidth,
                    //   height: headerHeight,
                    //   child: Center(
                    //     child: Text(
                    //       '三月',
                    //       style: TextStyle(
                    //         color: const Color(0xFF48606E),
                    //         fontWeight: FontWeight.w700,
                    //         fontSize: (dayColumnWidth * (compactMode ? 0.24 : 0.13))
                    //             .clamp(compactMode ? 10.0 : 12.0, compactMode ? 13.0 : 16.0)
                    //             .toDouble(),
                    //       ),
                    //     ),
                    //   ),
                    // ),
                    for (var index = 0; index < widget.times.length; index++)
                      Positioned(
                        left: 0,
                        top: sectionTop(index),
                        width: timeColumnWidth,
                        height: sectionHeight(index, 1),
                        key: ValueKey('schedule-time-slot-$index'),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final indexFontSize =
                                (rowHeight * (compactMode ? 0.18 : 0.22))
                                    .clamp(
                                      compactMode ? 11.0 : 13.0,
                                      compactMode ? 14.0 : 16.0,
                                    )
                                    .toDouble();
                            final timeFontSize =
                                (rowHeight * (compactMode ? 0.11 : 0.14))
                                    .clamp(
                                      compactMode ? 8.0 : 10.0,
                                      compactMode ? 10.0 : 12.0,
                                    )
                                    .toDouble();

                            // Scale the complete label to the available slot,
                            // keeping both the section number and start time.
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 1,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // 开始时间放在小节号上方，结束时间放在下方，
                                    // 两者都可在设置里单独关掉。
                                    if (showStartTime) ...[
                                      Text(
                                        widget.times[index],
                                        maxLines: 1,
                                        softWrap: false,
                                        style: TextStyle(
                                          fontSize: timeFontSize,
                                          color: secondaryTextColor,
                                          height: 1,
                                        ),
                                      ),
                                      SizedBox(height: rowHeight * 0.03),
                                    ],
                                    Text(
                                      '${index + 1}',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: primaryTextColor,
                                        fontSize: indexFontSize,
                                        height: 1,
                                      ),
                                    ),
                                    // 本节结束时间（开始时间 + 45 分钟）；
                                    // 「网课」这类无区间的行不显示。
                                    if (showEndTime &&
                                        index < widget.endTimes.length &&
                                        widget.endTimes[index].isNotEmpty &&
                                        widget.endTimes[index] !=
                                            widget.times[index]) ...[
                                      SizedBox(height: rowHeight * 0.03),
                                      Text(
                                        widget.endTimes[index],
                                        maxLines: 1,
                                        softWrap: false,
                                        style: TextStyle(
                                          fontSize: timeFontSize,
                                          color: secondaryTextColor.withValues(
                                            alpha: 0.72,
                                          ),
                                          height: 1,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        layoutBuilder: (currentChild, previousChildren) {
                          return Stack(
                            fit: StackFit.expand,
                            children: [...previousChildren, ?currentChild],
                          );
                        },
                        transitionBuilder: (child, animation) {
                          final isIncoming =
                              child.key == ValueKey<int>(widget.transitionKey);
                          final beginOffset = isIncoming
                              ? Offset(widget.transitionDirection * 0.16, 0)
                              : Offset(widget.transitionDirection * -0.16, 0);
                          final endOffset = isIncoming
                              ? Offset.zero
                              : Offset(widget.transitionDirection * -0.08, 0);

                          return SlideTransition(
                            position: Tween<Offset>(
                              begin: beginOffset,
                              end: endOffset,
                            ).animate(animation),
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          );
                        },
                        child: KeyedSubtree(
                          key: ValueKey<int>(widget.transitionKey),
                          child: Stack(
                            children: [
                              if (widget.highlightedDayIndex != null)
                                Positioned(
                                  left:
                                      timeColumnWidth +
                                      widget.highlightedDayIndex! *
                                          dayColumnWidth,
                                  top: 0,
                                  width: dayColumnWidth,
                                  height: totalHeight,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: highlightColor,
                                      ),
                                    ),
                                  ),
                                ),
                              if (widget.highlightedDayIndex != null)
                                Positioned(
                                  left:
                                      timeColumnWidth +
                                      widget.highlightedDayIndex! *
                                          dayColumnWidth,
                                  top: 0,
                                  width: 2,
                                  height: totalHeight,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.centerLeft,
                                          end: Alignment.centerRight,
                                          colors: [
                                            highlightEdgeColor,
                                            highlightEdgeColor.withValues(
                                              alpha: 0.18,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (widget.highlightedDayIndex != null)
                                Positioned(
                                  left:
                                      timeColumnWidth +
                                      (widget.highlightedDayIndex! + 1) *
                                          dayColumnWidth -
                                      2,
                                  top: 0,
                                  width: 2,
                                  height: totalHeight,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.centerLeft,
                                          end: Alignment.centerRight,
                                          colors: [
                                            highlightEdgeColor.withValues(
                                              alpha: 0.18,
                                            ),
                                            highlightEdgeColor,
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              for (
                                var index = 0;
                                index < widget.days.length;
                                index++
                              )
                                Positioned(
                                  left:
                                      timeColumnWidth + index * dayColumnWidth,
                                  top: 0,
                                  width: dayColumnWidth,
                                  height: headerHeight,
                                  child: Center(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          compactMode
                                              ? widget.days[index].replaceFirst(
                                                  '周',
                                                  '',
                                                )
                                              : widget.days[index],
                                          style: TextStyle(
                                            color:
                                                widget.highlightedDayIndex ==
                                                    index
                                                ? primaryTextColor
                                                : secondaryTextColor,
                                            fontWeight: FontWeight.w700,
                                            fontSize:
                                                (dayColumnWidth *
                                                        (compactMode
                                                            ? 0.24
                                                            : 0.13))
                                                    .clamp(
                                                      compactMode ? 10.0 : 12.0,
                                                      compactMode ? 13.0 : 16.0,
                                                    )
                                                    .toDouble(),
                                          ),
                                        ),
                                        if (hasHeaderDates) ...[
                                          SizedBox(height: compactMode ? 2 : 4),
                                          Text(
                                            widget.headerDates![index],
                                            style: TextStyle(
                                              color:
                                                  (widget.highlightedDayIndex ==
                                                              index
                                                          ? primaryTextColor
                                                          : secondaryTextColor)
                                                      .withValues(alpha: 0.88),
                                              fontWeight: FontWeight.w600,
                                              fontSize:
                                                  (dayColumnWidth *
                                                          (compactMode
                                                              ? 0.16
                                                              : 0.1))
                                                      .clamp(
                                                        compactMode
                                                            ? 8.0
                                                            : 10.0,
                                                        compactMode
                                                            ? 10.0
                                                            : 12.0,
                                                      )
                                                      .toDouble(),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              for (
                                var courseIndex = 0;
                                courseIndex < widget.courses.length;
                                courseIndex++
                              )
                                Positioned(
                                  left:
                                      timeColumnWidth +
                                      widget.courses[courseIndex].dayIndex *
                                          dayColumnWidth +
                                      courseInset +
                                      math.min(overlapLayers[courseIndex], 3) *
                                          overlapStep,
                                  top:
                                      sectionTop(
                                        widget
                                            .courses[courseIndex]
                                            .startSection,
                                      ) +
                                      courseInset +
                                      math.min(overlapLayers[courseIndex], 3) *
                                          overlapStep,
                                  width: dayColumnWidth - courseInset * 2,
                                  height:
                                      sectionHeight(
                                        widget
                                            .courses[courseIndex]
                                            .startSection,
                                        widget
                                            .courses[courseIndex]
                                            .sectionCount,
                                      ) -
                                      courseInset * 2,
                                  child: Builder(
                                    builder: (context) {
                                      final course =
                                          widget.courses[courseIndex];
                                      final hasOverlap = _hasOverlappingCourse(
                                        course,
                                      );
                                      // 课表卡片按设置移除冗余的「江阴」；详情页不受影响。
                                      final displayLocation =
                                          _scheduleCardLocation(
                                            course.location,
                                            hideJiangyin: AppScope.of(
                                              context,
                                            ).settings.hideJiangyinInSchedule,
                                          );
                                      return Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            courseRadius,
                                          ),
                                          onTap: () =>
                                              _showCourseDetails(course),
                                          child: Ink(
                                            decoration: BoxDecoration(
                                              color: AppColors.courseCardColor(
                                                context,
                                                course.color,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    courseRadius,
                                                  ),
                                              border: Border.all(
                                                color: AppColors.isDark(context)
                                                    ? const Color(0x3AFFFFFF)
                                                    : const Color(0x220F172A),
                                                width: 0.8,
                                              ),
                                              boxShadow: const [
                                                BoxShadow(
                                                  color: Color(0x16000000),
                                                  blurRadius: 12,
                                                  offset: Offset(0, 6),
                                                ),
                                              ],
                                            ),
                                            child: LayoutBuilder(
                                              builder: (context, cardConstraints) {
                                                final compactMetaHeight =
                                                    (bodyFontSize - 0.3) * 1.45;
                                                final showCompactMeta =
                                                    compactMode &&
                                                    cardConstraints.maxHeight >=
                                                        compactMetaHeight * 2 +
                                                            courseInset * 1.2;
                                                final compactTitleLines =
                                                    showCompactMeta ? 3 : 5;
                                                final indicatorSize = math.min(
                                                  10.0,
                                                  math.max(
                                                    6.0,
                                                    math.min(
                                                          cardConstraints
                                                              .maxWidth,
                                                          cardConstraints
                                                              .maxHeight,
                                                        ) *
                                                        0.12,
                                                  ),
                                                );
                                                final indicatorInset = math.min(
                                                  6.0,
                                                  math.max(
                                                    courseInset * 0.65,
                                                    3.0,
                                                  ),
                                                );
                                                final indicatorWidth = math.min(
                                                  16.0,
                                                  math.max(
                                                    indicatorSize * 1.55,
                                                    10.0,
                                                  ),
                                                );
                                                final indicatorHeight = math
                                                    .min(
                                                      7.0,
                                                      math.max(
                                                        indicatorSize * 0.6,
                                                        4.0,
                                                      ),
                                                    );

                                                return Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Padding(
                                                      padding: EdgeInsets.fromLTRB(
                                                        courseInset * 1.6,
                                                        courseInset * 1.6 +
                                                            (hasOverlap
                                                                ? indicatorHeight +
                                                                      indicatorInset
                                                                : 0),
                                                        courseInset * 1.6,
                                                        courseInset * 1.6,
                                                      ),
                                                      child: LayoutBuilder(
                                                        builder:
                                                            (
                                                              context,
                                                              textConstraints,
                                                            ) {
                                                              final titleSize =
                                                                  compactMode
                                                                  ? titleFontSize -
                                                                        0.4
                                                                  : titleFontSize;
                                                              final titleStyle = TextStyle(
                                                                color:
                                                                    primaryTextColor,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                fontSize:
                                                                    titleSize,
                                                                height:
                                                                    compactMode
                                                                    ? 1.08
                                                                    : 1.28,
                                                              );
                                                              // Account for the actual font and accessibility scale.
                                                              final painter = TextPainter(
                                                                text: TextSpan(
                                                                  text: '课',
                                                                  style:
                                                                      titleStyle,
                                                                ),
                                                                textDirection:
                                                                    Directionality.of(
                                                                      context,
                                                                    ),
                                                                textScaler:
                                                                    MediaQuery.textScalerOf(
                                                                      context,
                                                                    ),
                                                              )..layout();
                                                              final lineHeight =
                                                                  painter
                                                                      .height;
                                                              painter.dispose();
                                                              final roomForMeta =
                                                                  textConstraints
                                                                      .maxHeight >=
                                                                  lineHeight *
                                                                          3 +
                                                                      courseInset *
                                                                          2;
                                                              if (!roomForMeta) {
                                                                return ClipRect(
                                                                  child: Text(
                                                                    course
                                                                        .title,
                                                                    maxLines: math.max(
                                                                      1,
                                                                      (textConstraints.maxHeight /
                                                                              lineHeight)
                                                                          .floor(),
                                                                    ),
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                    style:
                                                                        titleStyle,
                                                                  ),
                                                                );
                                                              }
                                                              return Column(
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .start,
                                                                children: [
                                                                  Expanded(
                                                                    child: Column(
                                                                      crossAxisAlignment:
                                                                          CrossAxisAlignment
                                                                              .start,
                                                                      children: [
                                                                        Flexible(
                                                                          child: Text(
                                                                            course.title,
                                                                            maxLines:
                                                                                compactMode
                                                                                ? compactTitleLines
                                                                                : 3,
                                                                            overflow:
                                                                                TextOverflow.ellipsis,
                                                                            style:
                                                                                titleStyle,
                                                                          ),
                                                                        ),
                                                                        if (!compactMode &&
                                                                            course.hasNoteForWeek(
                                                                              widget.currentWeek,
                                                                            )) ...[
                                                                          SizedBox(
                                                                            height:
                                                                                courseInset *
                                                                                0.28,
                                                                          ),
                                                                          Flexible(
                                                                            child: Text(
                                                                              course.noteForWeek(
                                                                                widget.currentWeek,
                                                                              ),
                                                                              maxLines: 1,
                                                                              overflow: TextOverflow.ellipsis,
                                                                              style: TextStyle(
                                                                                fontSize: bodyFontSize,
                                                                                color: secondaryTextColor,
                                                                              ),
                                                                            ),
                                                                          ),
                                                                        ],
                                                                      ],
                                                                    ),
                                                                  ),
                                                                  // 教室固定单行，紧贴「1-2节」上方，
                                                                  // 中间腾出的高度全部留给课程名。
                                                                  if (course
                                                                      .location
                                                                      .isNotEmpty) ...[
                                                                    SizedBox(
                                                                      height:
                                                                          courseInset *
                                                                          (compactMode
                                                                              ? 0.2
                                                                              : 0.35),
                                                                    ),
                                                                    _buildScaleDownLine(
                                                                      text:
                                                                          displayLocation,
                                                                      fontSize:
                                                                          metaFontSize,
                                                                      color:
                                                                          secondaryTextColor,
                                                                    ),
                                                                  ],
                                                                  SizedBox(
                                                                    height:
                                                                        courseInset *
                                                                        (compactMode
                                                                            ? 0.2
                                                                            : 0.4),
                                                                  ),
                                                                  _buildScaleDownLine(
                                                                    text:
                                                                        _formatCardSectionRange(
                                                                          course,
                                                                        ),
                                                                    fontSize:
                                                                        metaFontSize,
                                                                    color:
                                                                        secondaryTextColor,
                                                                  ),
                                                                ],
                                                              );
                                                            },
                                                      ),
                                                    ),
                                                    if (hasOverlap)
                                                      Positioned(
                                                        top: indicatorInset,
                                                        left: indicatorInset,
                                                        child: IgnorePointer(
                                                          child: Container(
                                                            width:
                                                                indicatorWidth,
                                                            height:
                                                                indicatorHeight,
                                                            decoration: BoxDecoration(
                                                              color:
                                                                  overlapIndicatorColor,
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    indicatorHeight /
                                                                        2,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    if (course.hasNoteForWeek(
                                                          widget.currentWeek,
                                                        ) &&
                                                        AppScope.of(
                                                          context,
                                                        ).settings.showNoteStar)
                                                      Positioned(
                                                        top: compactMode
                                                            ? -7.5
                                                            : -9,
                                                        right: compactMode
                                                            ? -7.5
                                                            : -9,
                                                        child: IgnorePointer(
                                                          child: Container(
                                                            padding:
                                                                const EdgeInsets.all(
                                                                  2,
                                                                ),
                                                            decoration:
                                                                const BoxDecoration(
                                                                  color: Colors
                                                                      .white,
                                                                  shape: BoxShape
                                                                      .circle,
                                                                ),
                                                            child: Icon(
                                                              Icons
                                                                  .star_rounded,
                                                              size: compactMode
                                                                  ? 11
                                                                  : 14,
                                                              color:
                                                                  Colors.amber,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 备注编辑的结果。
///
/// [weeks] 为空表示作用于全学期；[clearWeeks] 是这组备注原来覆盖的周次，
/// 保存后需要清掉，避免把范围改小后仍有残留。
class _CourseNoteResult {
  const _CourseNoteResult({required this.note, this.weeks, this.clearWeeks});

  final String note;
  final Set<int>? weeks;
  final Set<int>? clearWeeks;
}

class _CourseNoteDialog extends StatefulWidget {
  const _CourseNoteDialog({
    required this.initialNote,
    required this.title,
    required this.weekHint,
    this.initialWeeks = const {},
    this.existingWeeks = const [],
  });

  final String initialNote;
  final String title;

  /// 周次输入框的提示语（含当前周次）。
  final String weekHint;

  /// 预填的周次范围：当前这条备注原来覆盖的周次，没有则留空（全学期）。
  final Set<int> initialWeeks;

  /// 该课程已单独设置备注的周次，用于提示。
  final List<int> existingWeeks;

  @override
  State<_CourseNoteDialog> createState() => _CourseNoteDialogState();
}

class _CourseNoteDialogState extends State<_CourseNoteDialog> {
  late final TextEditingController _noteController;
  late final TextEditingController _weekController;
  String? _weekError;
  String _noteHint = '';

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.initialNote);
    _weekController = TextEditingController(
      text: WeekSpec.format(widget.initialWeeks),
    );
    // 边输入边解析，备注框的提示语跟着变。
    _weekController.addListener(_handleWeekChanged);
    _updateNoteHint();
  }

  @override
  void dispose() {
    _weekController.removeListener(_handleWeekChanged);
    _noteController.dispose();
    _weekController.dispose();
    super.dispose();
  }

  WeekSpecParse _parseWeeks() => WeekSpec.parse(
    _weekController.text,
    minWeek: ScheduleViewModel.minWeek,
    maxWeek: ScheduleViewModel.maxWeek,
  );

  void _handleWeekChanged() {
    setState(() {
      _weekError = null;
      _updateNoteHint();
    });
  }

  void _updateNoteHint() {
    final parsed = _parseWeeks();
    _noteHint = switch (parsed) {
      WeekSpecParse(isValid: false) => '周次无法识别，请检查',
      WeekSpecParse(weeks: final weeks) when weeks.isEmpty => '为全学期创建备注',
      WeekSpecParse(weeks: final weeks) => '为第${WeekSpec.format(weeks)}周创建备注',
    };
  }

  void _submit() {
    final parsed = _parseWeeks();
    if (!parsed.isValid) {
      setState(() => _weekError = parsed.error);
      return;
    }
    Navigator.of(context).pop(
      _CourseNoteResult(
        note: _noteController.text,
        // 留空 = 全学期。
        weeks: parsed.weeks.isEmpty ? null : parsed.weeks,
        clearWeeks: widget.initialWeeks.isEmpty ? null : widget.initialWeeks,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      title: Text(widget.title),
      // 键盘弹起后对话框的可用高度会明显变小，内容必须可滚动；
      // 否则内容按自身高度撑开时会触发 Bottom Overflowed。
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orange.shade700,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '提醒：同一课程的同一周次若重复设置备注，将以最新设置的备注为准，'
                      '原备注会被覆盖。\n'
                      '例如：先设置第 1-9 周备注，再单独设置第 7 周备注，'
                      '则第 7 周原有备注会被新备注覆盖。',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.orange.shade900,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _weekController,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '周次',
                border: const OutlineInputBorder(),
                helperText: widget.weekHint,
                helperMaxLines: 3,
                errorText: _weekError,
                errorMaxLines: 2,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              maxLines: 4,
              minLines: 2,
              decoration: InputDecoration(
                hintText: _noteHint,
                border: const OutlineInputBorder(),
              ),
            ),
            if (widget.existingWeeks.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '已单独设置备注的周次：${widget.existingWeeks.join('、')}',
                style: TextStyle(fontSize: 12, color: secondary),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

/// 课表卡片上的地点：按设置移除冗余的「江阴」。
///
/// 只在开启设置、且地点确实含「江阴」时处理；清理后若为空（例如原文只有「江阴」）
/// 则退回原文，避免卡片上什么都不显示。
String _scheduleCardLocation(String location, {required bool hideJiangyin}) {
  if (!hideJiangyin || !location.contains('江阴')) return location;
  final stripped = location
      .replaceAll('江阴', '')
      .replaceAll(RegExp(r'^[\s\-—–·、,，/]+'), '')
      .replaceAll(RegExp(r'[\s\-—–·、,，/]+$'), '')
      .trim();
  return stripped.isEmpty ? location : stripped;
}

/// 详情页地点：保留原文，必要时在末尾补注教学楼。
///
/// 江阴校区的楼栋不用「I/II/III/IV」命名，因此含「江阴」时不补南京教学楼说明。
String _detailLocation(
  String location, {
  required bool annotateBuilding,
}) {
  if (!annotateBuilding || location.contains('江阴')) return location;
  final building = _buildingForRomanNumeral(location);
  if (building == null) return location;
  return '$location（南京 $building）';
}

/// 从地点里识别 I / II / III / IV（含 Ⅰ / Ⅱ / Ⅲ / Ⅳ）对应的教学楼。
///
/// 字母形式要求两侧不是英文字母，避免把单词里的 `I` 误当成楼栋编号；
/// 交替顺序按长到短，保证 `IV` 不会被当成 `I`。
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
