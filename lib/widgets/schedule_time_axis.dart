import 'dart:math' as math;

import '../data/schedule_time_format.dart';
import '../models/schedule_break_band.dart';

export '../data/schedule_time_format.dart';
export '../models/schedule_break_band.dart';

/// 相邻两节之间的长空档（午休、晚休），可以画成一个带标题的独立格子。
///
/// 以前这类空档在视觉上是 0 高度，只有考试落进去时才把 12:15 下方撑开一段
/// 没有任何标注的空白。现在它有自己的格子：标题写在时间栏，格子里按
/// 「13:00 前贴上半格、13:00 后贴下半格」摆放安排。
class ScheduleBreakBand {
  const ScheduleBreakBand({
    required this.afterSection,
    required this.startMinute,
    required this.endMinute,
    required this.label,
  });

  /// 插在第几节之后：[gapUnits] 里与它对应的下标。
  final int afterSection;

  /// 空档起止（距零点分钟数），例如午休 735 → 840。
  final int startMinute;
  final int endMinute;

  /// 时间栏上的标题：午休 / 晚休 / 休息。
  final String label;

  int get minutes => endMinute - startMinute;

  /// 上下半格的分界：取空档中点最近的整点（午休 → 13:00）。
  ///
  /// 整点贴边时（晚休 18:15-19:00 的中点离 19:00 太近）退回中点，免得某一
  /// 半只剩几分钟的空间。
  int get splitMinute {
    final middle = (startMinute + endMinute) ~/ 2;
    final hour = ((middle + 30) / 60).floor() * 60;
    final usable = hour > startMinute + 15 && hour < endMinute - 15;
    return usable ? hour : middle;
  }

  /// 与这段空档有真正的交集才算落进去：端点相接（12:15 结束、14:00 开始）
  /// 不算。
  bool intersects(int start, int end) => start < endMinute && end > startMinute;
}

/// 找出所有长空档（相邻两节之间超过 20 分钟）并起名。
///
/// 20 分钟是「课间」与「午休 / 晚休」的分界：5、15 分钟的课间不画格子，
/// 否则课表会被一堆细条撕碎。
List<ScheduleBreakBand> breakBandsBetweenSections(
  List<String> times,
  List<String> endTimes,
) {
  final bands = <ScheduleBreakBand>[];
  for (var index = 0; index + 1 < times.length; index++) {
    final end = index < endTimes.length
        ? parseClockMinutes(endTimes[index])
        : null;
    final start = parseClockMinutes(times[index + 1]);
    if (end == null || start == null || start <= end || start - end <= 20) {
      continue;
    }
    bands.add(
      ScheduleBreakBand(
        afterSection: index,
        startMinute: end,
        endMinute: start,
        label: _breakBandLabel(end, start),
      ),
    );
  }
  return bands;
}

/// 空档标题按与午/晚休时段的重叠分钟数判定。
///
/// 旧的宽松阈值（起点 < 15:00 且终点 > 11:00）会把 10:00–11:30 这种普通长课间
/// 也标成「午休」；自定义时间表里很容易踩到。重叠满半小时才算，短交叉归「休息」。
String _breakBandLabel(int startMinute, int endMinute) {
  const lunchStart = 12 * 60 + 15;
  const lunchEnd = 14 * 60;
  const eveningStart = 18 * 60 + 15;
  const eveningEnd = 19 * 60;
  const minOverlap = 30;
  if (_overlapMinutes(startMinute, endMinute, lunchStart, lunchEnd) >=
      minOverlap) {
    return '午休';
  }
  if (_overlapMinutes(startMinute, endMinute, eveningStart, eveningEnd) >=
      minOverlap) {
    return '晚休';
  }
  return '休息';
}

int _overlapMinutes(int aStart, int aEnd, int bStart, int bEnd) {
  final start = aStart > bStart ? aStart : bStart;
  final end = aEnd < bEnd ? aEnd : bEnd;
  return end > start ? end - start : 0;
}

/// 每个空档格子要占几行：有 13:00 之后的安排时两行（它得落在下半格里），
/// 只有上半格有安排时一行（那张卡片能用满整格），没有任何安排时 0 行。
List<int> breakBandRows(
  List<ScheduleBreakBand> bands,
  List<({int start, int end})> anchoredSpans,
) {
  final rows = <int>[];
  for (final band in bands) {
    var upper = false;
    var lower = false;
    for (final span in anchoredSpans) {
      if (!band.intersects(span.start, span.end)) continue;
      if (span.start < band.splitMinute) upper = true;
      if (span.end > band.splitMinute) lower = true;
    }
    // 有 13:00 之后的安排时格子必须分成上下两行：它要落在下半格里，
    // 上半格即使空着也得留出来，否则「午饭后有事」这件事看不出来。
    if (lower) {
      rows.add(2);
    } else {
      rows.add(upper ? 1 : 0);
    }
  }
  return rows;
}

/// 每个空档格子要留多少节高（与 [bands] 等长）。
///
/// [display] 决定没有安排时是否仍留一条细条；[emptyUnits] 是那条细条的高度
/// （设置里可调，默认半节）。有安排时按半格数长高，但不会比细条更矮——
/// 否则排上考试反而会把格子压小，观感上像是"内容把格子挤瘦了"。
///
/// [anchoredSpans] 只该传**当前正在展示的那一周**的条目：别的周有考试不该
/// 影响这一周的布局。
List<double> breakBandUnits(
  List<ScheduleBreakBand> bands, {
  required ScheduleBreakBandDisplay display,
  double emptyUnits = ScheduleBreakBandMetrics.emptyUnits,
  List<({int start, int end})> anchoredSpans = const [],
}) {
  final empty = ScheduleBreakBandMetrics.clampEmptyUnits(emptyUnits);
  final rows = breakBandRows(bands, anchoredSpans);
  return [
    for (var index = 0; index < bands.length; index++)
      if (rows[index] > 0)
        math.max(
          rows[index] * ScheduleBreakBandMetrics.slotUnits +
              ScheduleBreakBandMetrics.paddingUnits * 2,
          empty,
        )
      else
        (display == ScheduleBreakBandDisplay.always ? empty : 0),
  ];
}

/// 空档格子里一个半格（或整格）的纵向范围，单位是像素。
class ScheduleBandSlot {
  const ScheduleBandSlot({required this.top, required this.height});

  final double top;
  final double height;
}

/// 空档格子在课表里的像素几何。
class ScheduleBreakBandLayout {
  const ScheduleBreakBandLayout({
    required this.band,
    required this.top,
    required this.height,
    required this.rows,
    required this.rowHeight,
  });

  final ScheduleBreakBand band;

  /// 格子顶边（已含表头）。
  final double top;

  /// 格子高度。
  final double height;

  /// 0 = 没有安排（只有细条）；1 / 2 = 有安排的半格数。
  final int rows;

  /// 当前行高，用来把内边距折算成像素。
  final double rowHeight;

  bool get isEmpty => rows == 0;

  int get gapIndex => band.afterSection;

  double get _padding => math.min(rowHeight * 0.06, height * 0.16);

  /// 这条安排落在哪一行、跨几行。
  ///
  /// 13:00（[ScheduleBreakBand.splitMinute]）之前开始 → 上半格；之后开始 →
  /// 下半格；跨过分界 → 占满整格。整个格子只有一行时，它占满这一行。
  ({int row, int span}) assign(int startMinute, int endMinute) {
    final upper = startMinute < band.splitMinute;
    final crosses = upper && endMinute > band.splitMinute;
    if (rows <= 1) {
      return (row: 0, span: 1);
    }
    if (crosses) {
      return (row: 0, span: rows);
    }
    return (row: upper ? 0 : 1, span: 1);
  }

  /// 第 [row] 行（0 = 上半格，1 = 下半格）的纵向范围，[span] 表示跨几行。
  ScheduleBandSlot slot(int row, {int span = 1}) {
    final usable = math.max(height - _padding * 2, 0.0);
    final rowPixels = rows <= 0 ? usable : usable / rows;
    return ScheduleBandSlot(
      top: top + _padding + row * rowPixels,
      height: rowPixels * span,
    );
  }
}

/// 由留白数组还原出所有空档格子的像素几何（含表头偏移）。
///
/// 与网格里的 `sectionTop` 用同一套口径：先累加本节高度，再加上本节之后的
/// 留白。`rowHeight` 还没定下来时（自适应行高的输入算量）可以先用基准行高，
/// 结论只跟「占几节」有关，与行高等比缩放无关。
List<ScheduleBreakBandLayout> buildBreakBandLayouts({
  required List<String> times,
  required List<String> endTimes,
  required List<double> sectionUnits,
  required List<double> gapUnits,
  required List<({int start, int end})> anchoredSpans,
  required double rowHeight,
  required double headerHeight,
}) {
  final bands = breakBandsBetweenSections(times, endTimes);
  final rows = breakBandRows(bands, anchoredSpans);
  final layouts = <ScheduleBreakBandLayout>[];
  var top = headerHeight;
  for (var index = 0; index < times.length; index++) {
    final units = index < sectionUnits.length ? sectionUnits[index] : 1.0;
    top += units * rowHeight;
    final gap = index < gapUnits.length ? gapUnits[index] : 0;
    if (gap > 0) {
      final bandIndex = bands.indexWhere((band) => band.afterSection == index);
      if (bandIndex >= 0) {
        final band = bands[bandIndex];
        layouts.add(
          ScheduleBreakBandLayout(
            band: band,
            top: top,
            height: gap * rowHeight,
            rows: rows[bandIndex],
            rowHeight: rowHeight,
          ),
        );
      }
    }
    top += gap * rowHeight;
  }
  return layouts;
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
