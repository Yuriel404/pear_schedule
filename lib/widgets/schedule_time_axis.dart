import 'dart:math' as math;

import '../data/schedule_time_format.dart';

export '../data/schedule_time_format.dart';

/// 空档被占用时展开多少节高：一张卡片至少要有这么高才看得清标题，
/// 见 `courseHeight` 里的最小高度。
const double _occupiedGapUnits = 0.8;

/// 相邻两节之间「空档」要留多少节高（长度与 [times] 对齐，最后一项为 0）。
///
/// 默认**全留 0**：课表每一节等高，留白会把整周等比压矮，没有东西要落在
/// 空档里的时候那纯属白白牺牲可读性。
///
/// 只有当一个空档真的被 [anchoredSpans]（带真实起止钟点的条目，如考试）占用
/// 时才展开一段：5 分钟、15 分钟的正常课间仍然不动，午休 / 晚休这类长空档
/// 展开成一张卡片高，落在里面的块才有地方待。
///
/// [anchoredSpans] 只该传**当前正在展示的那一周**的条目：别的周有考试不该
/// 影响这一周的布局。
List<double> gapUnitsBetweenSections(
  List<String> times,
  List<String> endTimes, {
  List<({int start, int end})> anchoredSpans = const [],
}) {
  final result = List<double>.filled(times.length, 0);
  if (anchoredSpans.isEmpty) {
    return result;
  }
  for (var index = 0; index + 1 < times.length; index++) {
    final end = index < endTimes.length
        ? parseClockMinutes(endTimes[index])
        : null;
    final start = parseClockMinutes(times[index + 1]);
    if (end == null || start == null || start <= end || start - end <= 20) {
      continue;
    }
    // 与空档有真正的交集才算占用：端点相接（13:00 结束、14:00 开始）不算，
    // 落在空档里的块被完全包住也算。
    final occupied = anchoredSpans.any(
      (span) => span.start < start && span.end > end,
    );
    if (occupied) {
      result[index] = _occupiedGapUnits;
    }
  }
  return result;
}

/// 课表纵向的「时钟 → 像素」映射。
///
/// 课表每一节等高，节与节之间的空档（午休、晚休）在视觉上被压成 0 高度，
/// 因此纵向**不是**线性时间轴：只能在相邻两节的边界之间做线性插值。
///
/// 存在的理由：考试这类时段不落在整节上（13:30~15:30 不对应任何上课节次），
/// 折到「包含起始时刻的那一节」会把它画进 14:00 的格子里，既盖住真正在
/// 14:00 上的课，也让格子上的位置撒谎。有了这个映射就能按真实钟点摆放。
class ScheduleTimeAxis {
  ScheduleTimeAxis._(this._minutes, this._offsets);

  factory ScheduleTimeAxis.build({
    required List<String> times,
    required List<String> endTimes,
    required List<double> sectionUnits,
    required double rowHeight,
    required double headerHeight,
    List<double> gapUnits = const [],
  }) {
    final minutes = <int>[];
    final offsets = <double>[];
    var top = headerHeight;
    for (var index = 0; index < times.length; index++) {
      final units = index < sectionUnits.length ? sectionUnits[index] : 1.0;
      final height = units * rowHeight;
      final start = parseClockMinutes(times[index]);
      final end = index < endTimes.length
          ? parseClockMinutes(endTimes[index])
          : null;
      if (start != null && end != null && end > start) {
        minutes.add(start);
        offsets.add(top);
        minutes.add(end);
        offsets.add(top + height);
      }
      top += height;
      // 空档（午休 / 晚休）留的那点高度：它让 12:15 与 14:00 不再是同一个
      // 像素，中间那段时刻才有落点可以插值。
      if (index < gapUnits.length) {
        top += gapUnits[index] * rowHeight;
      }
    }
    return ScheduleTimeAxis._(minutes, offsets);
  }

  final List<int> _minutes;
  final List<double> _offsets;

  /// 至少要有两节带真实时间，才能插值。
  bool get isUsable => _minutes.length >= 2;

  int get firstMinute => _minutes.first;
  int get lastMinute => _minutes.last;

  double get firstOffset => _offsets.first;
  double get lastOffset => _offsets.last;

  /// 分钟 → 纵向像素（含表头）。早于第一节 / 晚于最后一节时夹到端点：
  /// 考试可能排在早晚自习那类没有时间锚点的时段里，不能因此丢掉整块。
  double yForMinute(int minute) {
    if (minute <= _minutes.first) {
      return _offsets.first;
    }
    if (minute >= _minutes.last) {
      return _offsets.last;
    }
    for (var index = 0; index + 1 < _minutes.length; index++) {
      final left = _minutes[index];
      final right = _minutes[index + 1];
      if (minute < left || minute > right) {
        continue;
      }
      if (right == left) {
        return _offsets[index];
      }
      final fraction = (minute - left) / (right - left);
      return _offsets[index] +
          (_offsets[index + 1] - _offsets[index]) * fraction;
    }
    return _offsets.last;
  }

  /// 起止钟点换成「占多少节高度」。用于自适应行高的输入排版算量。
  ///
  /// 结果与 [rowHeight] 无关（跨度与行高等比缩放），所以自适应行高还没算
  /// 出来时可以用基准行高先建轴。
  double unitsBetween(int startMinute, int endMinute, double rowHeight) {
    if (rowHeight <= 0) {
      return 0;
    }
    final span = yForMinute(endMinute) - yForMinute(startMinute);
    return span <= 0 ? 0 : math.max(span / rowHeight, 0);
  }
}
