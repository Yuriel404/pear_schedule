import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_colors.dart';
import '../../app/app_scope.dart';
import '../../app/window_setup.dart';
import '../../data/schedule_data.dart';
import '../../models/course_block_data.dart';
import '../../services/course_category_catalog.dart';
import '../../services/pe_course_location.dart';
import '../../viewmodels/schedule_view_model.dart';

/// 桌面迷你悬浮条：脱离主窗口时只保留「当前 / 下一节课 + 倒计时」。
///
/// 窗口形态（置顶、无边框、尺寸）由 `window_setup` 的原生实现负责；这里只
/// 负责内容。顶部一行是拖动把手，点击卡片任意位置或右上角按钮回到主窗口。
class DesktopMiniSchedule extends StatefulWidget {
  const DesktopMiniSchedule({super.key, required this.onRestore});

  final VoidCallback onRestore;

  @override
  State<DesktopMiniSchedule> createState() => _DesktopMiniScheduleState();
}

class _DesktopMiniScheduleState extends State<DesktopMiniSchedule> {
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.schedule,
      builder: (context, _) {
        final slot = _findMiniSlot(scope.schedule, _now);
        return Material(
          color: AppColors.card(context),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.accentTint(context).withValues(alpha: 0.9),
                  AppColors.card(context),
                  AppColors.cardSoft(context),
                ],
              ),
              border: Border.all(
                color: AppColors.divider(context).withValues(alpha: 0.7),
                width: 0.8,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MiniHeader(onRestore: widget.onRestore),
                Expanded(
                  child: InkWell(
                    onTap: widget.onRestore,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: slot == null
                          ? _MiniEmpty(onRestore: widget.onRestore)
                          : _MiniSlotBody(
                              slot: slot,
                              now: _now,
                              onRestore: widget.onRestore,
                            ),
                    ),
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

class _MiniHeader extends StatelessWidget {
  const _MiniHeader({required this.onRestore});

  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => unawaited(startDesktopWindowDrag()),
      child: SizedBox(
        height: 36,
        child: Padding(
          padding: const EdgeInsets.only(left: 10, right: 6),
          child: Row(
            children: [
              Icon(Icons.drag_indicator_rounded, size: 16, color: secondary),
              const SizedBox(width: 4),
              Text(
                '梨课程',
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.push_pin_outlined,
                      size: 10,
                      color: AppColors.accentDeep(context),
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '置顶',
                      style: TextStyle(
                        color: AppColors.accentDeep(context),
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '返回主窗口',
                onPressed: onRestore,
                style: IconButton.styleFrom(
                  fixedSize: const Size(28, 28),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  Icons.open_in_full_rounded,
                  size: 15,
                  color: secondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniEmpty extends StatelessWidget {
  const _MiniEmpty({required this.onRestore});

  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.event_busy_outlined, size: 24, color: secondary),
        const SizedBox(height: 5),
        Text(
          '接下来没有课程',
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '打开主窗口查看完整课表与日程',
          style: TextStyle(color: secondary, fontSize: 10.5),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: onRestore,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.accentDeep(context),
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text('返回主窗口'),
        ),
      ],
    );
  }
}

class _MiniSlotBody extends StatelessWidget {
  const _MiniSlotBody({
    required this.slot,
    required this.now,
    required this.onRestore,
  });

  final _MiniSlot slot;
  final DateTime now;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final course = slot.course;
    final isNow = !now.isBefore(slot.start) && now.isBefore(slot.end);
    final until = isNow ? slot.end.difference(now) : slot.start.difference(now);
    final clock = _formatCountdown(until);
    final timeText =
        '${_miniDayLabel(slot.start, now)}  ${_clockText(slot.startMinute)}–${_clockText(slot.endMinute)}';
    final progress = isNow
        ? (now.difference(slot.start).inMilliseconds /
                  slot.end.difference(slot.start).inMilliseconds)
              .clamp(0.0, 1.0)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isNow
                              ? accent.withValues(alpha: 0.16)
                              : AppColors.card(context),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: isNow
                                ? accent.withValues(alpha: 0.45)
                                : AppColors.divider(context),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          isNow ? '正在上课' : '下一节课',
                          style: TextStyle(
                            color: isNow ? accent : secondary,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    course.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  ValueListenableBuilder<int>(
                    valueListenable: CourseCategoryCatalog.revision,
                    builder: (context, _, _) {
                      final location = course.location.isEmpty
                          ? ''
                          : '${course.location}'
                                '${isConfirmedPeCourse(course) ? ' ?' : ''}';
                      final meta = [
                        if (location.isNotEmpty) location,
                        if (course.teacher.isNotEmpty) course.teacher,
                      ].join('  ·  ');
                      if (meta.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          meta,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: secondary,
                            fontSize: 10.5,
                            height: 1.35,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  isNow ? '距下课' : '距上课',
                  style: TextStyle(
                    color: secondary,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  clock,
                  style: TextStyle(
                    color: accent,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          timeText,
          style: TextStyle(
            color: primary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (progress != null) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 3,
              backgroundColor: AppColors.divider(
                context,
              ).withValues(alpha: 0.6),
              color: accent,
            ),
          ),
        ],
        const Spacer(),
        Row(
          children: [
            Icon(Icons.touch_app_outlined, size: 12, color: secondary),
            const SizedBox(width: 4),
            Text(
              '点击卡片返回主窗口',
              style: TextStyle(
                color: secondary,
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MiniSlot {
  const _MiniSlot({
    required this.course,
    required this.start,
    required this.end,
    required this.startMinute,
    required this.endMinute,
  });

  final CourseBlockData course;
  final DateTime start;
  final DateTime end;
  final int startMinute;
  final int endMinute;
}

/// 找出此刻正在上的课；没有正在上的就找接下来最近的一节（最多看未来 7 天）。
///
/// 周次按开学日期推算，而不是用课表当前浏览的周次：迷你条代表「真实时间」，
/// 用户在课表里翻到第 18 周不该影响悬浮卡显示的下一节课。
_MiniSlot? _findMiniSlot(ScheduleViewModel schedule, DateTime now) {
  final rawStart = schedule.semesterStartDate;
  if (rawStart == null) return null;
  final startDay = DateTime(rawStart.year, rawStart.month, rawStart.day);
  final today = DateTime(now.year, now.month, now.day);
  final courses = <CourseBlockData>[
    ...schedule.scheduleCourses,
    ...schedule.examCourses(),
  ];
  if (courses.isEmpty) return null;

  for (var offset = 0; offset <= 7; offset++) {
    final date = today.add(Duration(days: offset));
    final diffDays = date.difference(startDay).inDays;
    if (diffDays < 0) continue;
    final week = diffDays ~/ 7 + 1;
    if (week < ScheduleViewModel.minWeek || week > ScheduleViewModel.maxWeek) {
      continue;
    }
    _MiniSlot? best;
    for (final course in courses) {
      if (course.dayIndex != date.weekday - 1) continue;
      if (course.activeWeeks.isNotEmpty && !course.activeWeeks.contains(week)) {
        continue;
      }
      final range = _courseMinuteRange(course);
      if (range == null) continue;
      final start = date.add(Duration(minutes: range.$1));
      final end = date.add(Duration(minutes: range.$2));
      if (!end.isAfter(now)) continue;
      if (best == null || start.isBefore(best.start)) {
        best = _MiniSlot(
          course: course,
          start: start,
          end: end,
          startMinute: range.$1,
          endMinute: range.$2,
        );
      }
    }
    if (best != null) return best;
  }
  return null;
}

(int, int)? _courseMinuteRange(CourseBlockData course) {
  if (course.hasClockAnchor) {
    final start = course.clockStartMinute!;
    final end = course.clockEndMinute!;
    if (end > start) return (start, end);
  }
  final startIndex = course.startSection;
  final endIndex = startIndex + course.sectionCount - 1;
  if (startIndex < 0 ||
      endIndex < startIndex ||
      startIndex >= scheduleTimes.length ||
      endIndex >= scheduleEndTimes.length) {
    return null;
  }
  final start = _minutesFromClock(scheduleTimes[startIndex]);
  final end = _minutesFromClock(scheduleEndTimes[endIndex]);
  if (start == null || end == null || end <= start) return null;
  return (start, end);
}

int? _minutesFromClock(String value) {
  final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(value);
  if (match == null) return null;
  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  if (hour == null || minute == null) return null;
  return hour * 60 + minute;
}

String _clockText(int minutes) {
  final normalized = minutes % 1440;
  final hour = (normalized ~/ 60).toString().padLeft(2, '0');
  final minute = (normalized % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _miniDayLabel(DateTime target, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(target.year, target.month, target.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '明天';
  const labels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return labels[target.weekday - 1];
}

String _formatCountdown(Duration duration) {
  final total = duration.isNegative ? 0 : duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '${hours.toString().padLeft(2, '0')}:$mm:$ss';
  return '$mm:$ss';
}
