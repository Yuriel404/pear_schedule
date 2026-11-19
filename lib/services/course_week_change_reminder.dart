import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/course_adjustment_resolver.dart';
import '../models/course_week_change.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/settings_repository.dart';
import 'course_week_change_copy.dart';
import 'course_week_diff_service.dart';
import 'notification_service.dart';
import 'preferences_service.dart';

/// 周次变化提醒的编排层。
///
/// 判定在 [CourseWeekDiffService]（纯函数），措辞在 `course_week_change_copy.dart`
/// （纯函数），这里只做三件事：算周次、比指纹、投递。
///
/// ## 开关的边界
/// 关闭时**不计算**：不读课表、不套本地调整、不显示卡片、不发通知，并撤下
/// 已发出的通知。指纹保留，重开时不会把旧变化再推一遍。
///
/// ## 为什么不在这里判周次之外的东西
/// 误报「已结课」是这个功能唯一的致命伤，而所有「该不该说话」的规则都已经
/// 收敛到 diff 的 `reliability` 里。这里再补一条 if，就会出现两套可信度口径。
class CourseWeekChangeReminder extends ChangeNotifier {
  CourseWeekChangeReminder({
    required ScheduleRepository schedule,
    required SettingsRepository settings,
    required AppNotificationService notifications,
    required PreferencesService storage,
    DateTime Function()? now,
    CourseWeekDiffService diffService = const CourseWeekDiffService(),
  }) : _schedule = schedule,
       _settings = settings,
       _notifications = notifications,
       _storage = storage,
       _now = now ?? DateTime.now,
       _diffService = diffService {
    _schedule.addListener(_handleScheduleChanged);
    _settings.addListener(_handleSettingsChanged);
  }

  /// 已经播报过什么。`{semester, w, b, items}` 全同才算重复。
  static const String seenKey = 'week_change_seen_v1';

  /// 用户点过「知道了」的那一次变化。指纹变了（教务又改了课表）卡片会再出现。
  static const String dismissedKey = 'week_change_dismissed_v1';

  final ScheduleRepository _schedule;
  final SettingsRepository _settings;
  final AppNotificationService _notifications;
  final PreferencesService _storage;
  final DateTime Function() _now;
  final CourseWeekDiffService _diffService;

  CourseWeekDiff? _diff;
  CourseWeekDiff? get diff => _diff;

  bool _enabled = false;
  bool get isEnabled => _enabled;

  /// 卡片要不要出现。
  ///
  /// 只在「有变化」或「数据不可用且用户能修」时出现。**无变化不出现**：
  /// 一条天天挂在课表顶上、写着「本周没有变化」的横幅，用户三天就会想关掉它。
  /// 用户想知道「有没有变化」时，设置页的状态行给结论。
  ///
  /// 目标周整周没课（`targetEmpty`）算「有话说」：上一周有课、下一周没有，
  /// 这就是一句准确的事实——下周没有排课。**不推通知**，也不猜「是不是
  /// 没同步」（课表是一次性拉回来的，没有课就是没有课）。
  bool get showCard {
    final diff = _diff;
    if (diff == null || !_enabled) return false;
    // 课表还没恢复出来时不要急着下结论：冷启动的空集合是加载中，不是事实。
    if (!_schedule.hasScheduleCache) return false;
    if (_dismissedFingerprint != null && _dismissedFingerprint == _fingerprintOf(diff)) {
      return false;
    }
    if (diff.hasChanges) return true;
    // 没设开学日期是用户自己能修的一步；目标周整周没课则是一句事实陈述。
    return diff.reliability == CourseWeekReliability.noSemester ||
        diff.reliability == CourseWeekReliability.targetEmpty;
  }

  String? _dismissedFingerprint;
  bool _cancelRequested = false;
  bool _dismissedRestored = false;
  Timer? _debounce;

  /// 课表变了：重算并允许在窗口内补发通知。
  void _handleScheduleChanged() => _scheduleRefresh(fromSettings: false);

  /// 设置变了：重算但**不补发**通知。
  ///
  /// 关→开的那一刻如果立刻弹一条，用户会以为功能在骚扰；变化本身在卡片里
  /// 看得到，通知等下一个窗口（或下次课表变动）再说。
  void _handleSettingsChanged() => _scheduleRefresh(fromSettings: true);

  void _scheduleRefresh({required bool fromSettings}) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(refresh(allowNotification: !fromSettings));
    });
  }

  /// 重算一次。失败不抛异常：提醒是锦上添花，不能挡主流程。
  Future<void> refresh({bool allowNotification = true}) async {
    if (!_dismissedRestored) {
      _dismissedRestored = true;
      await restoreDismissed();
    }
    _enabled = _settings.weekChangeReminderEnabled;
    if (!_enabled) {
      _diff = null;
      notifyListeners();
      await _cancelNotificationIfNeeded();
      return;
    }
    _cancelRequested = false;

    final start = _settings.semesterStartDate;
    if (start == null) {
      _diff = _failed(
        CourseWeekReliability.noSemester,
        targetWeek: 0,
        baselineWeek: 0,
      );
      notifyListeners();
      return;
    }

    final now = _now();
    final currentWeek = weekOfDate(start, now);
    final targetWeek = currentWeek + 1;
    final baselineWeek =
        targetWeek - _settings.weekChangeBaseline.offset;

    final diff = _diffService.compute(
      courses: _schedule.scheduleCourses,
      targetWeek: targetWeek,
      baselineWeek: baselineWeek,
      baseline: _settings.weekChangeBaseline,
      resolver: CourseAdjustmentResolver(
        (course) => _schedule.adjustmentsFor(course),
      ),
    );
    _diff = diff;
    notifyListeners();

    if (allowNotification) {
      await _maybeNotify(diff, start: start, now: now);
    }
  }

  /// 用户点「知道了」：本次变化不再显示卡片（通知已在窗口内发过）。
  ///
  /// **不能只对「有变化」生效**：「下周没有排课」「还没设开学日期」这两类
  /// 卡片也带关闭按钮，点下去必须有反应，否则用户会以为按钮坏了。
  /// 指纹由周次 + 变化项组成，没有变化项时就是 `周次-基准周-`，本周内稳定、
  /// 换周自动失效。
  Future<void> dismissCard() async {
    final diff = _diff;
    if (diff == null || !_enabled) return;
    final fingerprint = _fingerprintOf(diff);
    _dismissedFingerprint = fingerprint;
    notifyListeners();
    final prefs = await _storage.open();
    await prefs.setString(
      dismissedKey,
      jsonEncode({
        'week': diff.targetWeek,
        'fingerprint': fingerprint,
      }),
    );
  }

  /// 恢复「知道了」记录；随 [refresh] 一起调用，避免构造期碰 IO。
  Future<void> restoreDismissed() async {
    final prefs = await _storage.open();
    final raw = prefs.getString(dismissedKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['fingerprint'] is String) {
        _dismissedFingerprint = decoded['fingerprint'] as String;
      }
    } catch (_) {
      // 存档损坏就当没点过，卡片多显示一次不影响正确性。
    }
  }

  Future<void> _cancelNotificationIfNeeded() async {
    if (_cancelRequested) return;
    _cancelRequested = true;
    await _notifications.cancelWeekChange();
  }

  Future<void> _maybeNotify(
    CourseWeekDiff diff, {
    required DateTime start,
    required DateTime now,
  }) async {
    if (!_settings.weekChangeSystemNotification) return;
    if (!diff.isReliable || diff.isEmpty) return;
    if (!_insideWindow(diff.targetWeek, start: start, now: now)) return;

    final seen = await _readSeen();
    final semester = _schedule.semesterName ?? '';
    final items = diff.fingerprintItems;

    // 换了学期：把旧指纹作废、只记基线。跨学期对比出来的「新增 30 门」
    // 没有任何意义，也不该推给用户。
    if (seen != null && seen.semester != semester) {
      await _writeSeen(semester: semester, diff: diff, items: items);
      return;
    }
    if (seen != null &&
        seen.targetWeek == diff.targetWeek &&
        seen.baselineWeek == diff.baselineWeek &&
        listEquals(seen.items, items)) {
      return;
    }

    final body = weekChangeSummary(diff);
    if (body.isEmpty) return;
    final delivered = await _notifications.notifyWeekChange(
      title: weekChangeNotificationTitle(),
      body: body,
    );
    // 只有真的送达才记账：权限被拒时下次进窗口还能补上。
    if (delivered) {
      await _writeSeen(semester: semester, diff: diff, items: items);
    }
  }

  /// 只在目标周开始前 24 小时内发通知（即周日起）。
  ///
  /// 周中每天推一条「下周有新开课」，第三天就变成噪声。
  static bool _insideWindow(
    int targetWeek, {
    required DateTime start,
    required DateTime now,
  }) {
    final monday = DateTime(start.year, start.month, start.day).add(
      Duration(days: (targetWeek - 1) * 7),
    );
    final minutes = monday.difference(now).inMinutes;
    return minutes >= 0 && minutes <= 24 * 60;
  }

  Future<_SeenRecord?> _readSeen() async {
    final prefs = await _storage.open();
    final raw = prefs.getString(seenKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return _SeenRecord.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeSeen({
    required String semester,
    required CourseWeekDiff diff,
    required List<String> items,
  }) async {
    final prefs = await _storage.open();
    await prefs.setString(
      seenKey,
      jsonEncode({
        'semester': semester,
        'w': diff.targetWeek,
        'b': diff.baselineWeek,
        'items': items,
      }),
    );
  }

  static String _fingerprintOf(CourseWeekDiff diff) =>
      '${diff.targetWeek}-${diff.baselineWeek}-${diff.fingerprintItems.join(';')}';

  static CourseWeekDiff _failed(
    CourseWeekReliability reliability, {
    required int targetWeek,
    required int baselineWeek,
  }) {
    return CourseWeekDiff(
      targetWeek: targetWeek,
      baselineWeek: baselineWeek,
      baseline: CourseWeekBaseline.current,
      reliability: reliability,
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _schedule.removeListener(_handleScheduleChanged);
    _settings.removeListener(_handleSettingsChanged);
    super.dispose();
  }
}

/// 今天所在教学周。
///
/// **不能复用** `ClassroomScheduleViewModel._weekOfDate`：那个把结果 clamp 到
/// 1–25，开学前会被算成第 1 周，于是「开学前一周」也会去发提醒。这里保留
/// 负数与超界值，交给 diff 的闸门判断。
int weekOfDate(DateTime semesterStart, DateTime day) {
  final start = DateTime(
    semesterStart.year,
    semesterStart.month,
    semesterStart.day,
  );
  final target = DateTime(day.year, day.month, day.day);
  return (target.difference(start).inDays / 7).floor() + 1;
}

class _SeenRecord {
  const _SeenRecord({
    required this.semester,
    required this.targetWeek,
    required this.baselineWeek,
    required this.items,
  });

  final String semester;
  final int targetWeek;
  final int baselineWeek;
  final List<String> items;

  static _SeenRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final semester = raw['semester']?.toString() ?? '';
    final target = (raw['w'] as num?)?.toInt();
    final baseline = (raw['b'] as num?)?.toInt();
    if (target == null || baseline == null) return null;
    final items = <String>[];
    if (raw['items'] is List) {
      for (final item in raw['items'] as List) {
        items.add(item.toString());
      }
    }
    return _SeenRecord(
      semester: semester,
      targetWeek: target,
      baselineWeek: baseline,
      items: items,
    );
  }
}
