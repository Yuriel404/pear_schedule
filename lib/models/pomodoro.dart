/// 番茄钟的阶段。
enum PomodoroPhase {
  /// 专注。
  focus,

  /// 短休息。
  breakTime;

  /// 阶段名称。用于页面标题、按钮与阶段标签，不写进存档。
  String get label => switch (this) {
    PomodoroPhase.focus => '专注',
    PomodoroPhase.breakTime => '短休息',
  };

  /// 本阶段结束后进入的阶段。
  PomodoroPhase get next => this == PomodoroPhase.focus
      ? PomodoroPhase.breakTime
      : PomodoroPhase.focus;
}

/// 计时器的运行状态。
enum PomodoroStatus {
  /// 未开始，或上一阶段结束后等待用户开始下一阶段。
  idle,

  /// 正在倒计时。
  running,

  /// 已暂停，剩余时间保留。
  paused,
}

/// 时长范围与默认值。
///
/// 滑杆、仓储的取值校验与界面文案共用这里的常量，避免三处各写一组数字。
abstract final class PomodoroLimits {
  static const int defaultFocusMinutes = 25;
  static const int defaultBreakMinutes = 5;

  static const int minFocusMinutes = 5;
  static const int maxFocusMinutes = 60;
  static const int focusStepMinutes = 5;

  static const int minBreakMinutes = 1;
  static const int maxBreakMinutes = 30;

  static int clampFocusMinutes(int value) =>
      value.clamp(minFocusMinutes, maxFocusMinutes);

  static int clampBreakMinutes(int value) =>
      value.clamp(minBreakMinutes, maxBreakMinutes);

  /// 专注时长的滑杆分段数。
  static int get focusDivisions =>
      (maxFocusMinutes - minFocusMinutes) ~/ focusStepMinutes;

  /// 休息时长的滑杆分段数（每分钟一档）。
  static int get breakDivisions => maxBreakMinutes - minBreakMinutes;
}

/// 番茄钟的可配置项。
///
/// 只包含用户设置，不包含计时过程：剩余时间与阶段属于运行时状态，
/// 关掉页面即丢弃，不写进存档。
class PomodoroSettings {
  const PomodoroSettings({
    this.focusMinutes = PomodoroLimits.defaultFocusMinutes,
    this.breakMinutes = PomodoroLimits.defaultBreakMinutes,
    this.autoStartNext = false,
  });

  final int focusMinutes;
  final int breakMinutes;

  /// 阶段结束后是否自动开始下一阶段。
  final bool autoStartNext;

  PomodoroSettings copyWith({
    int? focusMinutes,
    int? breakMinutes,
    bool? autoStartNext,
  }) {
    return PomodoroSettings(
      focusMinutes: focusMinutes ?? this.focusMinutes,
      breakMinutes: breakMinutes ?? this.breakMinutes,
      autoStartNext: autoStartNext ?? this.autoStartNext,
    );
  }
}

/// 倒计时文本：`25:00`、`05:09`。
///
/// 秒数向上取整：刚点开始时剩余时间略小于整分钟，向下取整会立刻显示
/// `24:59`，看起来像少了一秒。
String formatPomodoroClock(Duration remaining) {
  final totalSeconds = remaining.inMilliseconds <= 0
      ? 0
      : (remaining.inMilliseconds / 1000).ceil();
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}
