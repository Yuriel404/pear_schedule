import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_scope.dart';
import '../viewmodels/schedule_view_model.dart';
import '../app/app_colors.dart';
import '../models/course_block_data.dart';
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
            return FractionallySizedBox(
              heightFactor: courses.length > 1 ? 0.62 : 0.46,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: Column(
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
                        const SizedBox(height: 18),
                        if (courses.length == 1) ...[
                          Text(
                            '课程详情',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  color: AppColors.textPrimary(context),
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        Expanded(
                          child: ListView.separated(
                            itemCount: courses.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final item = courses[index];
                              final courseAccentColor =
                                  AppColors.courseCardColor(
                                    context,
                                    item.color,
                                  );
                              final isExamItem =
                                  item.source == CourseDataSource.exam;
                              return Container(
                                padding: const EdgeInsets.all(16),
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
                                            color: courseAccentColor,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            item.title,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  color: AppColors.textPrimary(
                                                    context,
                                                  ),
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
                                              borderRadius:
                                                  BorderRadius.circular(999),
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
                                    const SizedBox(height: 14),
                                    DetailRow(
                                      label: isExamItem ? '考试地点' : '上课地点',
                                      value: item.location,
                                    ),
                                    DetailRow(
                                      label: isExamItem ? '安排类型' : '上课老师',
                                      value: item.teacher,
                                    ),
                                    if (item.note.isNotEmpty)
                                      DetailRow(label: '备注', value: item.note),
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
                                      const SizedBox(height: 12),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: TextButton.icon(
                                          onPressed: () async {
                                            final updatedCourse =
                                                await _editCourseNote(item);
                                            if (!mounted ||
                                                updatedCourse == null) {
                                              return;
                                            }
                                            setSheetState(() {
                                              courses = [
                                                for (final current in courses)
                                                  _sameCourseIdentity(
                                                        current,
                                                        item,
                                                      )
                                                      ? updatedCourse
                                                      : current,
                                              ];
                                            });
                                          },
                                          icon: Icon(
                                            item.note.isEmpty
                                                ? Icons.note_add_outlined
                                                : Icons.edit_note_rounded,
                                            color: AppColors.primaryDeep,
                                          ),
                                          label: Text(
                                            item.note.isEmpty ? '添加备注' : '修改备注',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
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
            );
          },
        );
      },
    );
  }

  Future<CourseBlockData?> _editCourseNote(CourseBlockData course) async {
    final note = await showDialog<String>(
      context: context,
      builder: (context) {
        return _CourseNoteDialog(
          initialNote: course.note,
          title: course.note.isEmpty ? '添加备注' : '修改备注',
        );
      },
    );
    if (note == null) {
      return null;
    }
    return viewModel.updateCourseNote(course, note: note);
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

  String _allowWrapAnywhere(String text) {
    if (text.isEmpty) {
      return text;
    }
    return text.split('').join('\u200B');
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
        final timeColumnWidth = math.min(40.0, viewportWidth);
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
                                    SizedBox(height: rowHeight * 0.03),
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
                              for (final course in widget.courses)
                                Positioned(
                                  left:
                                      timeColumnWidth +
                                      course.dayIndex * dayColumnWidth +
                                      courseInset,
                                  top:
                                      sectionTop(course.startSection) +
                                      courseInset,
                                  width: dayColumnWidth - courseInset * 2,
                                  height:
                                      sectionHeight(
                                        course.startSection,
                                        course.sectionCount,
                                      ) -
                                      courseInset * 2,
                                  child: Builder(
                                    builder: (context) {
                                      final hasOverlap = _hasOverlappingCourse(
                                        course,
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
                                                                    ? 0.98
                                                                    : 1.1,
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
                                                                                : 2,
                                                                            overflow:
                                                                                TextOverflow.ellipsis,
                                                                            style:
                                                                                titleStyle,
                                                                          ),
                                                                        ),
                                                                        SizedBox(
                                                                          height:
                                                                              courseInset *
                                                                              (compactMode
                                                                                  ? 0.2
                                                                                  : 0.28),
                                                                        ),
                                                                        Flexible(
                                                                          child: Text(
                                                                            _allowWrapAnywhere(
                                                                              course.location,
                                                                            ),
                                                                            maxLines:
                                                                                compactMode
                                                                                ? 2
                                                                                : 3,
                                                                            overflow:
                                                                                TextOverflow.ellipsis,
                                                                            style: TextStyle(
                                                                              fontSize: compactMode
                                                                                  ? bodyFontSize -
                                                                                        0.3
                                                                                  : bodyFontSize,
                                                                              color: secondaryTextColor,
                                                                              height: compactMode
                                                                                  ? 1.0
                                                                                  : 1.1,
                                                                            ),
                                                                          ),
                                                                        ),
                                                                        if (!compactMode &&
                                                                            course.note.isNotEmpty) ...[
                                                                          SizedBox(
                                                                            height:
                                                                                courseInset *
                                                                                0.28,
                                                                          ),
                                                                          Flexible(
                                                                            child: Text(
                                                                              course.note,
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
                                                                  SizedBox(
                                                                    height:
                                                                        courseInset *
                                                                        (compactMode
                                                                            ? 0.3
                                                                            : 0.6),
                                                                  ),
                                                                  _buildScaleDownLine(
                                                                    text:
                                                                        _formatCardSectionRange(
                                                                          course,
                                                                        ),
                                                                    fontSize:
                                                                        bodyFontSize +
                                                                        (compactMode
                                                                            ? 0.6
                                                                            : 1.0),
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

class _CourseNoteDialog extends StatefulWidget {
  const _CourseNoteDialog({required this.initialNote, required this.title});

  final String initialNote;
  final String title;

  @override
  State<_CourseNoteDialog> createState() => _CourseNoteDialogState();
}

class _CourseNoteDialogState extends State<_CourseNoteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        maxLines: 4,
        minLines: 2,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: '输入课程备注',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
