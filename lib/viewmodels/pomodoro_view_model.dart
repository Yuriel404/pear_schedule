import 'dart:async';

import '../models/pomodoro.dart';
import '../repositories/pomodoro_repository.dart';
import 'view_model.dart';

/// 番茄钟的计时状态。
///
/// 计时以「截止时刻」为准，不以每秒自减的计数为准：应用切到后台时定时器
/// 会被系统暂停，回到前台后按截止时刻重算剩余时间，倒计时不会停在离开时的
/// 数值。`sync()` 同时供定时器与应用恢复事件调用。
class PomodoroViewModel extends ViewModel {
  PomodoroViewModel(
    this._repository, {
    DateTime Function()? now,
    bool autoTick = true,
    this.onPhaseCompleted,
  }) : _now = now ?? DateTime.now,
       _autoTick = autoTick,
       super(const []) {
    final settings = _repository.settings;
    _focusMinutes = settings.focusMinutes;
    _breakMinutes = settings.breakMinutes;
    _autoStartNext = settings.autoStartNext;
    _completedFocusDate = _repository.completedFocusDate;
    _completedFocusCount = _countForToday();
    _remaining = _phaseDuration(_phase);
  }

  /// 一个阶段结束时回调，参数是刚结束的阶段。
  ///
  /// 系统通知由装配层在回调里发出；页面在前台时由页面自己提示，
  /// 避免同一件事同时出现两处提醒（见 [pageVisible]）。
  final void Function(PomodoroPhase finished)? onPhaseCompleted;

  final PomodoroRepository _repository;
  final DateTime Function() _now;

  /// 是否使用真实定时器。测试注入 false 后只通过 [sync] 推进时间。
  final bool _autoTick;
  Timer? _ticker;

  PomodoroPhase _phase = PomodoroPhase.focus;
  PomodoroStatus _status = PomodoroStatus.idle;
  Duration _remaining = Duration.zero;
  DateTime? _deadline;

  int _focusMinutes = PomodoroLimits.defaultFocusMinutes;
  int _breakMinutes = PomodoroLimits.defaultBreakMinutes;
  bool _autoStartNext = false;

  int _completedFocusCount = 0;
  DateTime? _completedFocusDate;

  bool _pageVisible = false;
  int _completionSerial = 0;
  PomodoroPhase? _lastFinishedPhase;

  PomodoroPhase get phase => _phase;
  PomodoroStatus get status => _status;
  Duration get remaining => _remaining;
  String get clockText => formatPomodoroClock(_remaining);

  int get focusMinutes => _focusMinutes;
  int get breakMinutes => _breakMinutes;
  bool get autoStartNext => _autoStartNext;

  /// 今日已完成的专注个数。
  int get completedFocusCount => _completedFocusCount;

  /// 每完成一个阶段加一。界面用它区分「这一次完成」与普通重建。
  int get completionSerial => _completionSerial;

  /// 最近一次结束的阶段；尚未完成过任何阶段时为 null。
  PomodoroPhase? get lastFinishedPhase => _lastFinishedPhase;

  /// 番茄钟页面是否可见。装配层据此决定是否发系统通知。
  bool get pageVisible => _pageVisible;

  /// 时长是否可改。计时进行中（含暂停）改时长会让剩余时间与刻度对不上。
  bool get canEditDurations => _status == PomodoroStatus.idle;

  /// 当前阶段的总时长。
  Duration get phaseDuration => _phaseDuration(_phase);

  /// 当前阶段已走过的比例，取值 0 到 1。
  double get progress {
    final total = phaseDuration.inMilliseconds;
    if (total <= 0) return 0;
    final elapsed = total - _remaining.inMilliseconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  /// 开始或继续倒计时。
  void start() {
    if (_status == PomodoroStatus.running) return;
    if (_status == PomodoroStatus.idle || _remaining <= Duration.zero) {
      _remaining = _phaseDuration(_phase);
    }
    _status = PomodoroStatus.running;
    _deadline = _now().add(_remaining);
    _ensureTicker();
    notifyListeners();
  }

  /// 暂停倒计时，保留剩余时间。
  void pause() {
    if (_status != PomodoroStatus.running) return;
    final deadline = _deadline;
    final left = deadline == null ? _remaining : deadline.difference(_now());
    if (left <= Duration.zero) {
      // 暂停时已经到点：按阶段结束处理，不要留下 00:00 的暂停态。
      _completeCurrentPhase();
      return;
    }
    _remaining = left;
    _deadline = null;
    _status = PomodoroStatus.paused;
    _stopTicker();
    notifyListeners();
  }

  /// 停止计时并回到专注阶段的起点。
  void reset() {
    _phase = PomodoroPhase.focus;
    _status = PomodoroStatus.idle;
    _deadline = null;
    _remaining = _phaseDuration(PomodoroPhase.focus);
    _stopTicker();
    notifyListeners();
  }

  /// 按当前时刻重算剩余时间；到点则切换到下一阶段。
  ///
  /// 定时器每秒调用一次，页面在应用回到前台时也调用一次。
  void sync() {
    if (_status != PomodoroStatus.running) return;
    final deadline = _deadline;
    if (deadline == null) return;
    final left = deadline.difference(_now());
    if (left <= Duration.zero) {
      _completeCurrentPhase();
      return;
    }
    _ensureTicker();
    if (left.inMilliseconds == _remaining.inMilliseconds) return;
    _remaining = left;
    notifyListeners();
  }

  void setFocusMinutes(int minutes) {
    if (!canEditDurations) return;
    final value = PomodoroLimits.clampFocusMinutes(minutes);
    if (value == _focusMinutes) return;
    _focusMinutes = value;
    if (_phase == PomodoroPhase.focus) {
      _remaining = _phaseDuration(_phase);
    }
    _persistSettings();
    notifyListeners();
  }

  void setBreakMinutes(int minutes) {
    if (!canEditDurations) return;
    final value = PomodoroLimits.clampBreakMinutes(minutes);
    if (value == _breakMinutes) return;
    _breakMinutes = value;
    if (_phase == PomodoroPhase.breakTime) {
      _remaining = _phaseDuration(_phase);
    }
    _persistSettings();
    notifyListeners();
  }

  void setAutoStartNext(bool enabled) {
    if (enabled == _autoStartNext) return;
    _autoStartNext = enabled;
    _persistSettings();
    notifyListeners();
  }

  /// 页面进入 / 离开时由页面调用。
  void setPageVisible(bool visible) {
    _pageVisible = visible;
  }

  void _completeCurrentPhase() {
    final finished = _phase;
    if (finished == PomodoroPhase.focus) {
      final today = _now();
      if (_completedFocusDate == null ||
          !_isSameDay(_completedFocusDate!, today)) {
        _completedFocusCount = 0;
      }
      _completedFocusDate = today;
      _completedFocusCount += 1;
      unawaited(
        _repository.saveCompletedFocus(
          count: _completedFocusCount,
          date: today,
        ),
      );
    }

    final next = finished.next;
    _phase = next;
    _remaining = _phaseDuration(next);
    _deadline = null;
    if (_autoStartNext) {
      _status = PomodoroStatus.running;
      _deadline = _now().add(_remaining);
      _ensureTicker();
    } else {
      _status = PomodoroStatus.idle;
      _stopTicker();
    }

    _lastFinishedPhase = finished;
    _completionSerial += 1;
    notifyListeners();
    onPhaseCompleted?.call(finished);
  }

  int _countForToday() {
    final date = _completedFocusDate;
    if (date == null || !_isSameDay(date, _now())) return 0;
    return _repository.completedFocusCount;
  }

  Duration _phaseDuration(PomodoroPhase phase) => Duration(
    minutes: phase == PomodoroPhase.focus ? _focusMinutes : _breakMinutes,
  );

  void _persistSettings() {
    unawaited(
      _repository.saveSettings(
        PomodoroSettings(
          focusMinutes: _focusMinutes,
          breakMinutes: _breakMinutes,
          autoStartNext: _autoStartNext,
        ),
      ),
    );
  }

  /// 只在倒计时运行时保留定时器：闲置时不做每秒唤醒。
  void _ensureTicker() {
    if (!_autoTick || _ticker != null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => sync());
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    _stopTicker();
    super.dispose();
  }
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
