import 'package:flutter/foundation.dart';

import '../models/agenda_entry.dart';
import 'agenda_reminder_plan.dart';
import 'agenda_reminder_scheduler.dart';
import 'diagnostic_log.dart';
import 'notification_service.dart';

/// 用系统通知实现 [AgendaReminderGateway]。
///
/// Web 与 Windows 走 no-op：Web 没有后台调度，Windows 的本地通知在应用退出后
/// 不可靠，两者都不排程，也不报错，界面上的提醒开关照常显示（点了会立即提示
/// 本平台不支持，而不是静默失败）。
class PluginAgendaReminderGateway implements AgendaReminderGateway {
  PluginAgendaReminderGateway({
    required AppNotificationService notifications,
    DiagnosticLog? diagnostics,
    bool? supportedOverride,
  }) : _notifications = notifications,
       _diagnostics = diagnostics,
       _supported = supportedOverride ?? _platformSupportsScheduling();

  final AppNotificationService _notifications;
  final DiagnosticLog? _diagnostics;
  final bool _supported;

  static bool _platformSupportsScheduling() {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  @override
  bool get isSupported => _supported;

  @override
  Future<bool> ensureReady() async {
    if (!_supported) return false;
    return _notifications.available;
  }

  @override
  Future<bool> exactAlarmsAllowed() async {
    if (!_supported) return false;
    return _notifications.exactAlarmsAllowed();
  }

  @override
  Future<bool> requestExactAlarms() async {
    if (!_supported) return false;
    return _notifications.requestExactAlarmsPermission();
  }

  @override
  Future<void> schedule(PlannedReminder reminder, {required bool exact}) async {
    if (!_supported) return;
    final ok = await _notifications.scheduleNotification(
      id: reminder.notificationId,
      when: reminder.triggerAt,
      title: reminder.title,
      body: reminder.body,
      payload: reminder.payload,
      exact: exact,
    );
    if (!ok) {
      _diagnostics?.addAction(
        '排程日程提醒',
        detail: '${reminder.entryId} 未排上',
        isError: false,
      );
    }
  }

  @override
  Future<void> cancel(int notificationId) async {
    if (!_supported) return;
    await _notifications.cancelNotification(notificationId);
  }

  @override
  Future<Set<int>> pendingIds() async {
    if (!_supported) return const {};
    return _notifications.pendingNotificationIds();
  }

  @override
  Future<void> cancelAll() async {
    if (!_supported) return;
    final pending = await _notifications.pendingNotificationIds();
    for (final id in pending) {
      if (id < agendaReminderNotificationIdBase) continue;
      await _notifications.cancelNotification(id);
    }
  }
}

/// 进程内记账用的假实现，给测试与「本平台不支持」时使用。
class InMemoryAgendaReminderGateway implements AgendaReminderGateway {
  InMemoryAgendaReminderGateway({
    this.supported = true,
    this.exactAllowed = true,
  });

  final bool supported;
  bool exactAllowed;

  /// 已挂起的提醒，按通知 id 索引。
  final Map<int, PlannedReminder> scheduled = {};

  /// 每条提醒排程时用的模式：true 为精确闹钟。
  final Map<int, bool> exactModes = {};

  /// 是否调用过 [cancelAll]。
  bool cancelledAll = false;

  /// 系统对精确闹钟的授权结果，[requestExactAlarms] 返回它。
  bool exactGrantedOnRequest = true;

  @override
  bool get isSupported => supported;

  @override
  Future<bool> ensureReady() async => supported;

  @override
  Future<bool> exactAlarmsAllowed() async => exactAllowed;

  @override
  Future<bool> requestExactAlarms() async {
    exactAllowed = exactGrantedOnRequest;
    return exactGrantedOnRequest;
  }

  @override
  Future<void> schedule(PlannedReminder reminder, {required bool exact}) async {
    scheduled[reminder.notificationId] = reminder;
    exactModes[reminder.notificationId] = exact;
  }

  @override
  Future<void> cancel(int notificationId) async {
    scheduled.remove(notificationId);
    exactModes.remove(notificationId);
  }

  @override
  Future<Set<int>> pendingIds() async => scheduled.keys.toSet();

  @override
  Future<void> cancelAll() async {
    cancelledAll = true;
    scheduled.removeWhere(
      (id, _) => id >= agendaReminderNotificationIdBase,
    );
    exactModes.removeWhere(
      (id, _) => id >= agendaReminderNotificationIdBase,
    );
  }
}

/// 把当前分区的条目交给排程器的一次性封装，避免调用点重复写参数。
Future<AgendaReminderPlan> rescheduleAgendaReminders({
  required AgendaReminderScheduler scheduler,
  required Iterable<AgendaEntry> entries,
}) {
  return scheduler.reschedule(entries);
}
