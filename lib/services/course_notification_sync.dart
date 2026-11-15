import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../repositories/schedule_repository.dart';
import '../repositories/settings_repository.dart';

/// 通知 Android 原生层刷新课程实时通知。
///
/// 通知的文案、倒计时和课程切换全部由原生层读取本地课表快照后计算，
/// 因此 App 退到后台或被系统杀掉后，现有 WidgetScheduler 仍能在上课 /
/// 下课边界刷新通知。
class CourseNotificationSync {
  CourseNotificationSync({
    required ScheduleRepository schedule,
    required SettingsRepository settings,
  }) : _schedule = schedule,
       _settings = settings {
    _schedule.addListener(_onChanged);
    _settings.addListener(_onChanged);
  }

  static const MethodChannel _channel = MethodChannel(
    'njust_schedule/course_notification',
  );

  final ScheduleRepository _schedule;
  final SettingsRepository _settings;
  Timer? _debounce;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _onChanged() {
    if (!_supported) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(sync());
    });
  }

  Future<void> sync() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('refresh');
    } catch (_) {
      // 旧版本或通知权限被系统收回时不影响 App 主流程。
    }
  }

  Future<bool> showDeveloperPreview() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('showDeveloperPreview') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, Object?>> status() async {
    if (!_supported) return const {};
    try {
      final raw = await _channel.invokeMethod<Object?>('status');
      if (raw is! Map) return const {};
      return {
        for (final entry in raw.entries) entry.key.toString(): entry.value,
      };
    } catch (_) {
      return const {};
    }
  }

  Future<bool> openPromotedSettings() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('openPromotedSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _debounce?.cancel();
    _schedule.removeListener(_onChanged);
    _settings.removeListener(_onChanged);
  }
}
