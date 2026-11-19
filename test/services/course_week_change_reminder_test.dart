import 'dart:convert';

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/repositories/schedule_repository.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/course_week_change_copy.dart';
import 'package:njust_schedule/services/course_week_change_reminder.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/notification_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 学期第 1 周周一。
final _semesterStart = DateTime(2026, 9, 7);

/// 目标周（第 12 周）周日晚 20:00：距第 12 周周一还有 4 小时，在播报窗口内。
final _sundayNight = DateTime(2026, 11, 22, 20);

CourseBlockData _course({
  required String title,
  required List<int> weeks,
  String location = '教三201',
}) {
  return CourseBlockData(
    title: title,
    location: location,
    teacher: '刘老师',
    dayIndex: 0,
    startSection: 0,
    sectionCount: 2,
    color: const Color(0xFF8FD3C7),
    activeWeeks: weeks,
  );
}

void main() {
  late _FakeStorage storage;
  late LocalSettingsRepository settings;
  late LocalScheduleRepository schedule;
  late _FakeNotifications notifications;

  Future<void> seed(List<CourseBlockData> courses) async {
    await storage.setString(
      'online_courses',
      jsonEncode([for (final course in courses) course.toJson()]),
    );
    await schedule.restore();
  }

  CourseWeekChangeReminder build({DateTime? now}) {
    return CourseWeekChangeReminder(
      schedule: schedule,
      settings: settings,
      notifications: notifications,
      storage: storage,
      now: () => now ?? _sundayNight,
    );
  }

  setUp(() async {
    storage = _FakeStorage();
    await storage.open();
    settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    schedule = LocalScheduleRepository(_FakeApi(), storage);
    notifications = _FakeNotifications();
    await settings.setSemesterStartDate(_semesterStart);
    await storage.setString(
      LocalScheduleRepository.semesterStorageKey,
      '2026-2027-1',
    );
  });

  test('开关关闭：不计算、不显示，并撤下已发出的通知', () async {
    await seed([_course(title: '高等数学', weeks: [11, 12])]);
    final reminder = build();

    await reminder.refresh();

    expect(reminder.diff, isNull);
    expect(reminder.showCard, isFalse);
    expect(notifications.cancelCalls, 1);
    expect(notifications.sent, isEmpty);

    reminder.dispose();
  });

  test('窗口内：有变化发一条，重复刷新不重复发', () async {
    await seed([
      _course(title: '公共课', weeks: [11, 12]),
      _course(title: '结课课', weeks: [11]),
      _course(title: '新增课', weeks: [12]),
    ]);
    await settings.setWeekChangeReminderEnabled(true);
    final reminder = build();

    await reminder.refresh();

    expect(reminder.diff, isNotNull);
    expect(reminder.diff!.added.single.title, '新增课');
    expect(reminder.diff!.removed.single.title, '结课课');
    expect(reminder.showCard, isTrue);
    expect(notifications.sent.length, 1);
    expect(notifications.sent.single, '新开课 新增课；结课课 已结课');

    // 同一次变化再算一次：指纹相同，不再打扰。
    await reminder.refresh();
    expect(notifications.sent.length, 1);

    reminder.dispose();
  });

  test('指纹被清掉（例如换了学期）后会重新播报', () async {
    await seed([
      _course(title: '公共课', weeks: [11, 12]),
      _course(title: '新增课', weeks: [12]),
    ]);
    await settings.setWeekChangeReminderEnabled(true);
    final reminder = build();

    await reminder.refresh();
    expect(notifications.sent.length, 1);

    await storage.remove(CourseWeekChangeReminder.seenKey);
    await reminder.refresh();
    expect(notifications.sent.length, 2);

    reminder.dispose();
  });

  test('周中（距目标周超过 24 小时）只显示卡片，不发通知', () async {
    await seed([
      _course(title: '公共课', weeks: [11, 12]),
      _course(title: '新增课', weeks: [12]),
    ]);
    await settings.setWeekChangeReminderEnabled(true);
    final reminder = build(now: DateTime(2026, 11, 18, 10));

    await reminder.refresh();

    expect(reminder.diff!.added.single.title, '新增课');
    expect(reminder.showCard, isTrue);
    expect(notifications.sent, isEmpty);

    reminder.dispose();
  });

  test('关掉系统通知后不推送，但卡片照常显示', () async {
    await seed([
      _course(title: '公共课', weeks: [11, 12]),
      _course(title: '新增课', weeks: [12]),
    ]);
    await settings.setWeekChangeReminderEnabled(true);
    await settings.setWeekChangeSystemNotification(false);
    final reminder = build();

    await reminder.refresh();

    expect(notifications.sent, isEmpty);
    expect(reminder.showCard, isTrue);

    reminder.dispose();
  });

  test('点过「知道了」后卡片消失，数据不可信时不显示卡片', () async {
    await seed([
      _course(title: '公共课', weeks: [11, 12]),
      _course(title: '新增课', weeks: [12]),
    ]);
    await settings.setWeekChangeReminderEnabled(true);
    final reminder = build();

    await reminder.refresh();
    expect(reminder.showCard, isTrue);
    await reminder.dismissCard();
    expect(reminder.showCard, isFalse);

    // 新实例读回「知道了」记录：重启后不该又冒出来。
    final reopened = build();
    await reopened.refresh();
    expect(reopened.showCard, isFalse);

    reminder.dispose();
    reopened.dispose();
  });

  test('没有学期开始日期：给出可用性说明，不猜周次', () async {
    await seed([_course(title: '高等数学', weeks: [1, 2])]);
    await settings.clearSemesterStartDate();
    await settings.setWeekChangeReminderEnabled(true);
    final reminder = build();

    await reminder.refresh();

    expect(reminder.diff!.reliability.name, 'noSemester');
    expect(reminder.showCard, isTrue);
    expect(notifications.sent, isEmpty);

    reminder.dispose();
  });

  test('上一周有课、下一周整周没课：提示「下周没有排课」，不发通知', () async {
    // 第 11 周是这门课的最后一周，目标周（第 12 周）整周空着。
    await seed([_course(title: '高等数学', weeks: [11])]);
    await settings.setWeekChangeReminderEnabled(true);
    final reminder = build();

    await reminder.refresh();

    expect(reminder.diff!.reliability.name, 'targetEmpty');
    expect(reminder.showCard, isTrue);
    expect(weekChangeCardHeadline(reminder.diff!), '下周没有排课');
    // 只是陈述事实，不值得占用通知栏。
    expect(notifications.sent, isEmpty);

    reminder.dispose();
  });

  test('连续两周都没课：没有可对比的内容，不显示卡片', () async {
    // 第 10 周之后整学期都没课：第 11、12 周都空着。
    await seed([_course(title: '高等数学', weeks: [10])]);
    await settings.setWeekChangeReminderEnabled(true);
    final reminder = build();

    await reminder.refresh();

    expect(reminder.diff!.reliability.name, 'baselineEmpty');
    expect(reminder.showCard, isFalse);
    expect(notifications.sent, isEmpty);

    reminder.dispose();
  });

  test('周次换算不夹取：开学前是 0 周而不是第 1 周', () {
    expect(weekOfDate(_semesterStart, DateTime(2026, 9, 2)), 0);
    expect(weekOfDate(_semesterStart, DateTime(2026, 9, 7)), 1);
    expect(weekOfDate(_semesterStart, _sundayNight), 11);
    expect(weekOfDate(_semesterStart, DateTime(2026, 11, 23)), 12);
  });
}

class _FakeNotifications extends AppNotificationService {
  final List<String> sent = [];
  int cancelCalls = 0;

  @override
  Future<bool> notifyWeekChange({
    required String title,
    required String body,
  }) async {
    sent.add(body);
    return true;
  }

  @override
  Future<void> cancelWeekChange() async {
    cancelCalls += 1;
  }
}

class _FakeApi extends NjustJwcService {}

class _FakeStorage implements PreferencesService {
  final Map<String, Object?> _values = {};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  double? getDouble(String key) => _values[key] as double?;

  @override
  Future<bool> setString(String key, String value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }
}
