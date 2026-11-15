import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/schedule_data.dart';
import '../data/course_abbreviations.dart';
import '../models/course_block_data.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/settings_repository.dart';
import 'preferences_service.dart';

/// 把课表展开成「日期 → 当天课程」，写入 shared_preferences，供桌面小组件读取。
///
/// 小组件是原生实现的（Android AppWidget / iOS WidgetKit），不能直接跑 Dart：
/// 它在 App 没打开时也要能按时间切换显示。因此这里预先把未来几周每一天的
/// 课程与起止时间算好，原生只做「今天是哪天、现在几点、取对应条目」。
///
/// 只在 Android 写入：其它平台没有对应的小组件实现，没必要占 localStorage
/// 或 plist 的空间。将来补 iOS 时把平台判断放开即可。
class TodayWidgetSync {
  TodayWidgetSync({
    required ScheduleRepository schedule,
    required SettingsRepository settings,
    required PreferencesService storage,
  }) : _schedule = schedule,
       _settings = settings,
       _storage = storage {
    // 课表或开学日期变化后防抖写入：同步过程中这两个仓库会连续 notify，
    // 每次都写一遍 JSON 没有意义，也容易和渲染抢时间。
    _schedule.addListener(_onChanged);
    _settings.addListener(_onChanged);
  }

  /// shared_preferences 的键；Android 侧读取时实际文件名是
  /// `FlutterSharedPreferences`，键名带 `flutter.` 前缀。
  static const String storageKey = 'widget_schedule_v1';

  static const MethodChannel _channel = MethodChannel(
    'njust_schedule/today_widget',
  );

  /// 小组件支持向回切换 8 周、向未来查看 30 周。
  static const int _weeksBehind = 8;
  static const int _weeksAhead = 30;

  final ScheduleRepository _schedule;
  final SettingsRepository _settings;
  final PreferencesService _storage;

  Timer? _debounce;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _onChanged() {
    if (!_supported) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => unawaited(sync()));
  }

  /// 立即生成并写入一次（供启动或调试时主动调用）。
  Future<void> sync() async {
    if (!_supported) return;
    final start = _settings.semesterStartDate;
    final useAbbreviations = _settings.useCourseAbbreviations;
    final courses = _schedule.scheduleCourses;
    final days = <Map<String, Object?>>[];
    if (start != null && courses.isNotEmpty) {
      final firstWeekMonday = DateTime(start.year, start.month, start.day);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final currentWeek = today.difference(firstWeekMonday).inDays ~/ 7 + 1;
      final firstWeek = currentWeek - _weeksBehind < 1
          ? 1
          : currentWeek - _weeksBehind;
      for (var week = firstWeek; week <= currentWeek + _weeksAhead; week++) {
        for (var day = 0; day < 7; day++) {
          final date = firstWeekMonday.add(
            Duration(days: (week - 1) * 7 + day),
          );
          final list =
              courses
                  .where(
                    (course) =>
                        course.dayIndex == day &&
                        course.activeWeeks.contains(week),
                  )
                  .toList()
                ..sort((left, right) {
                  final bySection = left.startSection.compareTo(
                    right.startSection,
                  );
                  return bySection != 0
                      ? bySection
                      : left.title.compareTo(right.title);
                });
          if (list.isEmpty) continue;
          final items = [
            for (final course in list)
              ?_courseJson(course, useAbbreviations: useAbbreviations),
          ];
          if (items.isEmpty) continue;
          days.add({'date': _dateKey(date), 'courses': items});
        }
      }
    }
    final payload = jsonEncode({
      'v': 1,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      // 小组件据此区分「没设开学日期」与「没同步课表」：前者日期算不出来，
      // 只能提示用户去设置，后者才是打开 App 同步一次。
      'term': _schedule.semesterName ?? '',
      'hasStartDate': start != null,
      'startDate': start == null ? '' : _dateKey(start),
      'days': days,
    });
    await _storage.setString(storageKey, payload);
    unawaited(_refreshNative());
  }

  Map<String, Object?>? _courseJson(
    CourseBlockData course, {
    required bool useAbbreviations,
  }) {
    final startIndex = course.startSection;
    if (startIndex < 0 || startIndex >= scheduleTimes.length) return null;
    final endIndex = course.startSection + course.sectionCount - 1;
    final start = scheduleTimes[startIndex];
    final end = endIndex >= 0 && endIndex < scheduleEndTimes.length
        ? scheduleEndTimes[endIndex]
        : start;
    return {
      'id': course.id,
      'title': courseDisplayName(
        course.title,
        useAbbreviations: useAbbreviations,
      ),
      'location': course.location,
      'teacher': course.teacher,
      'start': start,
      'end': end,
      'online': start == '网课' || end == '网课',
      'startSection': course.startSection,
      'sectionCount': course.sectionCount,
      'color': course.color.toARGB32(),
    };
  }

  Future<void> _refreshNative() async {
    try {
      await _channel.invokeMethod<void>('refresh');
    } catch (_) {
      // 原生实现缺失（旧版本、非 Android）不影响写入，小组件下次自己刷新。
    }
  }

  static String _dateKey(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  void dispose() {
    _debounce?.cancel();
    _schedule.removeListener(_onChanged);
    _settings.removeListener(_onChanged);
  }
}
