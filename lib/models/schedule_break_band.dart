/// 课表里「午休 / 晚休」格子的显示策略与尺寸。
///
/// 长空档（午休 12:15-14:00、晚休 18:15-19:00）默认会被压成 0 高度，考试这类
/// 带真实钟点的条目落进去时才会撑开一段没有标注的空白。改成独立格子之后，
/// 是否常驻与常驻时的高度都由用户决定。
library;

/// 课表里「午休 / 晚休」格子的显示方式。
enum ScheduleBreakBandDisplay {
  /// 总是显示：没有安排时也留一条细格子把长空档标出来。
  always,

  /// 有安排时显示：没安排时不占高度，有考试落在里面才出现格子。
  whenOccupied;

  /// 存档值（存 [name]，读回时未知值一律回落到 [always]）。
  String get storageValue => name;

  /// 设置页上的短标签。
  String get label => switch (this) {
    always => '总是显示',
    whenOccupied => '有安排时显示',
  };

  /// 设置页上的说明：只说清「占不占空间」，不替用户预判观感。
  String get description => switch (this) {
    always => '始终显示午休与晚休，这可能会占据一定空间。',
    whenOccupied => '仅在午休与晚休存在安排时显示，未占用时不占据空间。',
  };

  /// 从存档值还原；未知 / 空值回落到 [always]。
  static ScheduleBreakBandDisplay fromStorage(String? value) {
    for (final display in values) {
      if (display.name == value) return display;
    }
    return always;
  }
}

/// 空档格子的尺寸，单位是「节高」。
///
/// 这些数字直接决定课表被占掉多少：格子每高 0.1 节，其余各节就少分到一点。
abstract final class ScheduleBreakBandMetrics {
  /// 没有安排时的默认格子高度：半个小格，能放下「午休」两个字。
  static const double emptyUnits = 0.5;

  /// 每个半格（上半 / 下半）放一张卡片需要的高度——与课程卡片的最小高度
  /// （0.8 节）对齐，落在格子里的块才看得清标题。
  static const double slotUnits = 0.8;

  /// 有安排时格子上下各留的一点呼吸空间。
  static const double paddingUnits = 0.07;

  /// 没有安排时的高度允许范围与步进。
  static const double minEmptyUnits = 0.25;
  static const double maxEmptyUnits = 1.0;
  static const double emptyUnitStep = 0.05;

  /// 滑杆可能带浮点误差，先归一到合法区间与步进再比较、再存档。
  static double clampEmptyUnits(double value) {
    final stepped = (value / emptyUnitStep).round() * emptyUnitStep;
    return stepped.clamp(minEmptyUnits, maxEmptyUnits).toDouble();
  }
}
