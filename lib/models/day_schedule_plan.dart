import '../data/schedule_data.dart';
import 'course_block_data.dart';

enum DayScheduleKind { course, custom, exam }

enum DayScheduleNotice { upcoming, ongoing, endingSoon }

class DayScheduleSlot {
  const DayScheduleSlot({
    required this.course,
    required this.startMinute,
    required this.endMinute,
  });

  factory DayScheduleSlot.fromCourse(
    CourseBlockData course, {
    required List<String> times,
    required List<String> endTimes,
  }) {
    final endSection = course.startSection + course.sectionCount - 1;
    final hasTimedRange =
        course.sectionCount > 0 &&
        course.startSection >= 0 &&
        endSection < times.length - 1 &&
        endSection < endTimes.length - 1;
    final sectionStartMinute = hasTimedRange
        ? _parseClock(times[course.startSection])
        : null;
    final sectionEndMinute = hasTimedRange
        ? _parseClock(endTimes[endSection])
        : null;
    final examRange = course.source == CourseDataSource.exam
        ? _parseExamTimeRange(course.note)
        : null;
    final startMinute = examRange?.startMinute ?? sectionStartMinute;
    final endMinute = examRange?.endMinute ?? sectionEndMinute;
    final isValidRange =
        startMinute != null && endMinute != null && endMinute > startMinute;

    return DayScheduleSlot(
      course: course,
      startMinute: isValidRange ? startMinute : null,
      endMinute: isValidRange ? endMinute : null,
    );
  }

  final CourseBlockData course;
  final int? startMinute;
  final int? endMinute;

  bool get hasFixedTime => startMinute != null && endMinute != null;

  DayScheduleKind get kind {
    return switch (course.source) {
      CourseDataSource.custom => DayScheduleKind.custom,
      CourseDataSource.exam => DayScheduleKind.exam,
      CourseDataSource.remote => DayScheduleKind.course,
    };
  }

  String get sectionLabel {
    if (!hasFixedTime && course.startSection == scheduleTimes.length - 1) {
      return '网课';
    }
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    return '第 $start-$end 节';
  }

  String get clockLabel {
    final start = startMinute;
    final end = endMinute;
    if (start == null || end == null) {
      return '时间待定';
    }
    return '${_formatClock(start)}-${_formatClock(end)}';
  }

  /// 同一日期中起止时间相同的重叠安排共用一个关闭状态。
  String get periodKey {
    if (!hasFixedTime) {
      return 'untimed|${course.startSection}|${course.sectionCount}';
    }
    return '$startMinute|$endMinute';
  }
}

class DayScheduleReminder {
  const DayScheduleReminder({
    required this.slot,
    required this.notice,
    required this.minutesRemaining,
  });

  final DayScheduleSlot slot;
  final DayScheduleNotice notice;
  final int minutesRemaining;
}

class DaySchedulePlan {
  const DaySchedulePlan({
    required this.slots,
    required this.reminder,
    required this.next,
    required this.minutesUntilNext,
    required this.overlappingReminderSlots,
  });

  final List<DayScheduleSlot> slots;
  final DayScheduleReminder? reminder;
  final DayScheduleSlot? next;
  final int? minutesUntilNext;
  final List<DayScheduleSlot> overlappingReminderSlots;
}

/// 把当天课程整理成可供日视图直接渲染的时间计划。
///
/// 无固定时间的网课仍保留在 [DaySchedulePlan.slots] 中，但不会参与提醒、
/// 下一门课程或倒计时计算。
class DaySchedulePlanner {
  const DaySchedulePlanner();

  static const Duration upcomingWindow = Duration(minutes: 10);
  static const Duration endingSoonWindow = Duration(minutes: 5);

  DaySchedulePlan build({
    required List<CourseBlockData> courses,
    required DateTime now,
    required bool liveStatus,
    Set<String> dismissedPeriodKeys = const {},
  }) {
    final slots =
        courses
            .map(
              (course) => DayScheduleSlot.fromCourse(
                course,
                times: scheduleTimes,
                endTimes: scheduleEndTimes,
              ),
            )
            .toList()
          ..sort(_compareSlots);

    final nowMinute = _minuteOfDay(now);
    final reminders = <({DayScheduleSlot slot, DayScheduleNotice notice})>[];
    if (liveStatus) {
      for (final slot in slots) {
        final notice = _noticeFor(slot, nowMinute);
        if (notice == null || dismissedPeriodKeys.contains(slot.periodKey)) {
          continue;
        }
        reminders.add((slot: slot, notice: notice));
      }
    }

    reminders.sort((left, right) {
      final priority = _noticePriority(
        left.notice,
      ).compareTo(_noticePriority(right.notice));
      if (priority != 0) return priority;
      return left.slot.startMinute!.compareTo(right.slot.startMinute!);
    });

    final selected = reminders.firstOrNull;
    final focus = selected?.slot;
    final reminder = selected == null
        ? null
        : DayScheduleReminder(
            slot: selected.slot,
            notice: selected.notice,
            minutesRemaining: _minutesRemaining(
              selected.slot,
              selected.notice,
              nowMinute,
            ),
          );

    final next = liveStatus
        ? _nextSlot(
            slots,
            nowMinute: nowMinute,
            focus: focus,
            dismissedPeriodKeys: dismissedPeriodKeys,
          )
        : null;
    final minutesUntilNext = next?.startMinute == null
        ? null
        : (next!.startMinute! - nowMinute).ceil().clamp(1, 24 * 60).toInt();
    final overlapping = focus == null
        ? const <DayScheduleSlot>[]
        : slots
              .where(
                (slot) =>
                    slot.course.startSection < focus.course.endSection &&
                    focus.course.startSection < slot.course.endSection,
              )
              .toList();

    return DaySchedulePlan(
      slots: slots,
      reminder: reminder,
      next: next,
      minutesUntilNext: minutesUntilNext,
      overlappingReminderSlots: overlapping,
    );
  }

  int _compareSlots(DayScheduleSlot left, DayScheduleSlot right) {
    if (left.hasFixedTime != right.hasFixedTime) {
      return left.hasFixedTime ? -1 : 1;
    }
    if (left.hasFixedTime && right.hasFixedTime) {
      final startCompare = left.startMinute!.compareTo(right.startMinute!);
      if (startCompare != 0) return startCompare;
      final endCompare = left.endMinute!.compareTo(right.endMinute!);
      if (endCompare != 0) return endCompare;
    }
    final dayCompare = left.course.dayIndex.compareTo(right.course.dayIndex);
    if (dayCompare != 0) return dayCompare;
    return left.course.title.compareTo(right.course.title);
  }

  DayScheduleNotice? _noticeFor(DayScheduleSlot slot, double nowMinute) {
    final start = slot.startMinute;
    final end = slot.endMinute;
    if (start == null || end == null) {
      return null;
    }
    if (nowMinute >= start && nowMinute < end) {
      return end - nowMinute <= endingSoonWindow.inMinutes
          ? DayScheduleNotice.endingSoon
          : DayScheduleNotice.ongoing;
    }
    if (nowMinute < start && start - nowMinute <= upcomingWindow.inMinutes) {
      return DayScheduleNotice.upcoming;
    }
    return null;
  }

  int _noticePriority(DayScheduleNotice notice) {
    return switch (notice) {
      DayScheduleNotice.endingSoon => 0,
      DayScheduleNotice.ongoing => 1,
      DayScheduleNotice.upcoming => 2,
    };
  }

  int _minutesRemaining(
    DayScheduleSlot slot,
    DayScheduleNotice notice,
    double nowMinute,
  ) {
    final target = notice == DayScheduleNotice.upcoming
        ? slot.startMinute!
        : slot.endMinute!;
    return (target - nowMinute).ceil().clamp(1, 24 * 60).toInt();
  }

  DayScheduleSlot? _nextSlot(
    List<DayScheduleSlot> slots, {
    required double nowMinute,
    required DayScheduleSlot? focus,
    required Set<String> dismissedPeriodKeys,
  }) {
    final focusEnd = focus?.endMinute;
    for (final slot in slots) {
      if (!slot.hasFixedTime || dismissedPeriodKeys.contains(slot.periodKey)) {
        continue;
      }
      final start = slot.startMinute!;
      if ((focusEnd != null && start < focusEnd) ||
          (focusEnd == null && start <= nowMinute)) {
        continue;
      }
      return slot;
    }
    return null;
  }

  static double _minuteOfDay(DateTime value) {
    return value.hour * 60 +
        value.minute +
        value.second / 60 +
        value.millisecond / 60000 +
        value.microsecond / 60000000;
  }
}

int? _parseClock(String value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
  if (match == null) return null;
  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  if (hour == null ||
      minute == null ||
      hour < 0 ||
      hour > 23 ||
      minute < 0 ||
      minute > 59) {
    return null;
  }
  return hour * 60 + minute;
}

({int startMinute, int endMinute})? _parseExamTimeRange(String note) {
  final match = RegExp(
    r'考试时间\s*(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})',
  ).firstMatch(note);
  if (match == null) return null;

  final startHour = int.tryParse(match.group(1)!);
  final startMinute = int.tryParse(match.group(2)!);
  final endHour = int.tryParse(match.group(3)!);
  final endMinute = int.tryParse(match.group(4)!);
  if (startHour == null ||
      startMinute == null ||
      endHour == null ||
      endMinute == null ||
      startHour < 0 ||
      startHour > 23 ||
      endHour < 0 ||
      endHour > 23 ||
      startMinute < 0 ||
      startMinute > 59 ||
      endMinute < 0 ||
      endMinute > 59) {
    return null;
  }

  return (
    startMinute: startHour * 60 + startMinute,
    endMinute: endHour * 60 + endMinute,
  );
}

String _formatClock(int minute) {
  final hour = (minute ~/ 60).toString().padLeft(2, '0');
  final minutePart = (minute % 60).toString().padLeft(2, '0');
  return '$hour:$minutePart';
}
