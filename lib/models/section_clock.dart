import '../data/schedule_data.dart';

/// 节次与钟点的换算。
///
/// 课表格子按节次画，但带真实钟点的条目（考试）可以被摆到任意纵坐标上：
/// `CourseBlockData.hasClockAnchor` 为真时，网格用时间轴把分钟换成像素，
/// 不再按节次取位置。自定义课程沿用同一套锚点，因此用户可以填任意起止时刻。
///
/// 节次仍然要算：桌面小组件、上课提醒、打印导出这些链路只认节次。本类负责
/// 由起止分钟推出「覆盖到哪几节」，作为那些链路的近似值，不参与课表定位。
class SectionClock {
  SectionClock._();

  /// 课表最后一行「网课」：没有钟点，网格里按 1.8 节高度占位。
  static const String onlineLabel = '网课';

  /// 该下标的节次是否有真实钟点。
  static bool hasClock(int sectionIndex) {
    if (sectionIndex < 0 || sectionIndex >= scheduleTimes.length) {
      return false;
    }
    return scheduleTimes[sectionIndex] != onlineLabel &&
        scheduleEndTimes[sectionIndex] != onlineLabel;
  }

  /// 最后一个有钟点的节次下标。用于限制节次范围不越过「网课」行。
  static int get lastTimedIndex {
    for (var index = scheduleTimes.length - 1; index >= 0; index--) {
      if (hasClock(index)) return index;
    }
    return -1;
  }

  /// 某节的上课时刻，距零点分钟数；无钟点返回 null。
  static int? startMinuteOf(int sectionIndex) =>
      hasClock(sectionIndex) ? _parse(scheduleTimes[sectionIndex]) : null;

  /// 某节的下课时刻，距零点分钟数；无钟点返回 null。
  static int? endMinuteOf(int sectionIndex) =>
      hasClock(sectionIndex) ? _parse(scheduleEndTimes[sectionIndex]) : null;

  /// 由起止分钟推出覆盖的节次范围。
  ///
  /// 起点落在某节中间时记到这一节；落在课间或午休这类空档里时记到下一节。
  /// 终点取「开始时刻早于终点」的最后一节。结果只供不接受任意时刻的链路
  /// 使用，课表本身按真实钟点摆放。
  static ({int startSection, int sectionCount}) rangeFor(
    int startMinute,
    int endMinute,
  ) {
    final last = lastTimedIndex;
    if (last < 0) return (startSection: 0, sectionCount: 1);
    var start = last;
    for (var index = 0; index <= last; index++) {
      final end = endMinuteOf(index);
      if (end != null && end > startMinute) {
        start = index;
        break;
      }
    }
    var finish = start;
    for (var index = start; index <= last; index++) {
      final begin = startMinuteOf(index);
      if (begin != null && begin < endMinute) {
        finish = index;
      }
    }
    if (finish < start) finish = start;
    return (startSection: start, sectionCount: finish - start + 1);
  }

  /// 覆盖 [minute] 的节次下标：落在节内取该节，落在课间或午休取下一节。
  static int sectionAtMinute(int minute) =>
      rangeFor(minute, minute + 1).startSection;

  /// 在 [minute] 结束的节次下标：`09:35` 取第 1 节，某一节中间取该节。
  static int sectionEndingAt(int minute) {
    if (minute <= 0) return 0;
    return rangeFor(minute - 1, minute).startSection;
  }

  /// 某节上课时刻的文本，例：`08:00`；无钟点返回空串。
  static String startText(int sectionIndex) {
    final start = startMinuteOf(sectionIndex);
    return start == null ? '' : formatMinute(start);
  }

  /// 某节下课时刻的文本，例：`08:45`；无钟点返回空串。
  static String endText(int sectionIndex) {
    final end = endMinuteOf(sectionIndex);
    return end == null ? '' : formatMinute(end);
  }

  /// 节次区间文本，例：`第 3-5 节`；单节为 `第 3 节`。
  static String rangeText(int startSection, int sectionCount) {
    if (!hasClock(startSection)) return onlineLabel;
    if (sectionCount <= 1) return '第 ${startSection + 1} 节';
    final end = startSection + sectionCount - 1;
    return '第 ${startSection + 1}-${end + 1} 节';
  }

  /// 钟点区间文本，例：`10:05-11:40`。
  static String clockText(int startMinute, int endMinute) =>
      '${formatMinute(startMinute)}-${formatMinute(endMinute)}';

  /// 时长文本，例：45 → `45 分钟`，105 → `1 小时 45 分`。
  static String durationText(int minutes) {
    if (minutes <= 0) return '0 分钟';
    if (minutes < 60) return '$minutes 分钟';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours 小时' : '$hours 小时 $rest 分';
  }

  /// 距零点分钟数格式化为 `HH:mm`。
  static String formatMinute(int minute) {
    final hour = (minute ~/ 60) % 24;
    final rest = minute % 60;
    return '${hour.toString().padLeft(2, '0')}:'
        '${rest.toString().padLeft(2, '0')}';
  }

  static int? _parse(String text) {
    final parts = text.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return hour * 60 + minute;
  }
}
