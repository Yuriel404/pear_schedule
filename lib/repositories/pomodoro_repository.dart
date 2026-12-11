import '../models/pomodoro.dart';
import '../services/preferences_service.dart';

/// 番茄钟设置与今日专注数的存档。
///
/// 与其它仓储一样，键名与默认值只写在实现里；界面与 ViewModel 只认
/// [PomodoroSettings]。计时过程（剩余时间、当前阶段）不落盘：番茄钟按
/// 阶段使用，跨启动恢复一个走到一半的倒计时没有意义。
abstract class PomodoroRepository {
  PomodoroSettings get settings;

  /// 今日已完成的专注个数。
  int get completedFocusCount;

  /// [completedFocusCount] 对应的日期；与今日不同时界面按 0 处理。
  DateTime? get completedFocusDate;

  Future<void> saveSettings(PomodoroSettings settings);

  Future<void> saveCompletedFocus({required int count, required DateTime date});
}

class LocalPomodoroRepository implements PomodoroRepository {
  LocalPomodoroRepository(this._storage);

  final PreferencesService _storage;

  static const String focusMinutesKey = 'pomodoro_focus_minutes';
  static const String breakMinutesKey = 'pomodoro_break_minutes';
  static const String autoStartNextKey = 'pomodoro_auto_start_next';
  static const String focusCountKey = 'pomodoro_focus_count';
  static const String focusDateKey = 'pomodoro_focus_date';

  @override
  late final PomodoroSettings settings = PomodoroSettings(
    focusMinutes: PomodoroLimits.clampFocusMinutes(
      _readInt(focusMinutesKey, PomodoroLimits.defaultFocusMinutes),
    ),
    breakMinutes: PomodoroLimits.clampBreakMinutes(
      _readInt(breakMinutesKey, PomodoroLimits.defaultBreakMinutes),
    ),
    autoStartNext: _storage.getBool(autoStartNextKey) ?? false,
  );

  @override
  int get completedFocusCount => _readInt(focusCountKey, 0);

  @override
  DateTime? get completedFocusDate {
    final raw = _storage.getString(focusDateKey);
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  @override
  Future<void> saveSettings(PomodoroSettings settings) async {
    await _storage.setDouble(
      focusMinutesKey,
      PomodoroLimits.clampFocusMinutes(settings.focusMinutes).toDouble(),
    );
    await _storage.setDouble(
      breakMinutesKey,
      PomodoroLimits.clampBreakMinutes(settings.breakMinutes).toDouble(),
    );
    await _storage.setBool(autoStartNextKey, settings.autoStartNext);
  }

  @override
  Future<void> saveCompletedFocus({
    required int count,
    required DateTime date,
  }) async {
    await _storage.setDouble(focusCountKey, count.toDouble());
    await _storage.setString(focusDateKey, _encodeDate(date));
  }

  int _readInt(String key, int fallback) {
    final value = _storage.getDouble(key);
    return value == null ? fallback : value.round();
  }
}

String _encodeDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}
