import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/settings_repository.dart';

/// 把当前 / 下一节课程同步给 iOS 实时活动。
///
/// 灵动岛和锁屏卡片本身由 WidgetKit 渲染，Dart 只负责在课表或设置变化时
/// 提供一份很小的状态快照。iOS 16.1 以下、模拟器或未授权时原生端会安全忽略。
class CourseLiveActivitySync {
  CourseLiveActivitySync({
    required ScheduleRepository schedule,
    required SettingsRepository settings,
  }) : _schedule = schedule,
       _settings = settings {
    _schedule.addListener(_onChanged);
    _settings.addListener(_onChanged);
  }

  static const MethodChannel _channel = MethodChannel(
    'njust_schedule/live_activity',
  );

  final ScheduleRepository _schedule;
  final SettingsRepository _settings;
  Timer? _debounce;

  bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void _onChanged() {
    if (!_supported) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      unawaited(sync());
    });
  }

  Future<void> sync() async {
    if (!_supported) return;
    if (!_settings.liveActivityEnabled) {
      await _invokeSafely('end');
      return;
    }
    final now = DateTime.now();
    final state = _resolveState(now);
    if (state == null) {
      await _invokeSafely('end');
      return;
    }
    await _invokeSafely('update', state);
  }

  Future<void> _invokeSafely(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {
      // 平台不支持、用户关闭实时活动、extension 未安装都不影响 App 自身。
    }
  }

  Map<String, Object?>? _resolveState(DateTime now) {
    final start = _settings.semesterStartDate;
    if (start == null) return null;
    final firstDay = DateTime(start.year, start.month, start.day);
    final today = DateTime(now.year, now.month, now.day);
    final week = today.difference(firstDay).inDays ~/ 7 + 1;
    if (week < 1) return null;
    final dayIndex = now.weekday - 1;
    final courses =
        _schedule.scheduleCourses
            .where(
              (course) =>
                  course.dayIndex == dayIndex &&
                  (course.activeWeeks.isEmpty ||
                      course.activeWeeks.contains(week)) &&
                  _startOf(course, today) != null &&
                  _endOf(course, today) != null,
            )
            .toList()
          ..sort((left, right) {
            final leftStart = _startOf(left, today)!;
            final rightStart = _startOf(right, today)!;
            return leftStart.compareTo(rightStart);
          });
    final current = courses.where((course) {
      final begin = _startOf(course, today)!;
      final end = _endOf(course, today)!;
      return !now.isBefore(begin) && now.isBefore(end);
    }).firstOrNull;
    final next = courses
        .where((course) => _startOf(course, today)!.isAfter(now))
        .firstOrNull;

    if (current == null) {
      if (next == null ||
          _startOf(next, today)!.difference(now).inMinutes > 60) {
        return null;
      }
      return _payload(
        state: 'upcoming',
        course: next,
        now: now,
        today: today,
        nextCourse: null,
      );
    }
    return _payload(
      state: 'active',
      course: current,
      now: now,
      today: today,
      nextCourse: next,
    );
  }

  Map<String, Object?> _payload({
    required String state,
    required CourseBlockData course,
    required DateTime now,
    required DateTime today,
    required CourseBlockData? nextCourse,
  }) {
    final begin = _startOf(course, today)!;
    final end = _endOf(course, today)!;
    return {
      'state': state,
      'title': course.title,
      'location': course.location.isEmpty ? '地点待定' : course.location,
      'teacher': course.teacher.isEmpty ? '' : course.teacher,
      'start': scheduleTimes[course.startSection],
      'end':
          scheduleEndTimes[(course.startSection + course.sectionCount - 1)
              .clamp(0, scheduleEndTimes.length - 1)
              .toInt()],
      'startMillis': begin.millisecondsSinceEpoch,
      'endMillis': end.millisecondsSinceEpoch,
      'nowMillis': now.millisecondsSinceEpoch,
      'staleMillis': end.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
      'nextTitle': nextCourse?.title ?? '',
      'nextStart': nextCourse == null
          ? ''
          : scheduleTimes[nextCourse.startSection],
      'nextLocation': nextCourse?.location ?? '',
    };
  }

  static DateTime? _startOf(CourseBlockData course, DateTime day) {
    if (course.startSection < 0 ||
        course.startSection >= scheduleTimes.length) {
      return null;
    }
    final clock = _parseClock(scheduleTimes[course.startSection]);
    if (clock == null) return null;
    return DateTime(day.year, day.month, day.day, clock.$1, clock.$2);
  }

  static DateTime? _endOf(CourseBlockData course, DateTime day) {
    final index = course.startSection + course.sectionCount - 1;
    if (index < 0 || index >= scheduleEndTimes.length) return null;
    final clock = _parseClock(scheduleEndTimes[index]);
    if (clock == null) return null;
    return DateTime(day.year, day.month, day.day, clock.$1, clock.$2);
  }

  static (int, int)? _parseClock(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) return null;
    return (hour, minute);
  }

  void dispose() {
    _debounce?.cancel();
    _schedule.removeListener(_onChanged);
    _settings.removeListener(_onChanged);
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
