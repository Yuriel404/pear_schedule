import 'package:flutter/foundation.dart';

import '../models/agenda_entry.dart';
import 'agenda_reminder_plan.dart';

/// 平台通知能力的最小接口。
///
/// 排程逻辑只依赖它，所以在单元测试里换成假实现就能验证「排了几条、排在哪、
/// 有没有超额」，不必真的去动系统通知队列。
abstract class AgendaReminderGateway {
  /// 本平台是否支持定时通知（Web 与 Windows 为 false）。
  bool get isSupported;

  /// 初始化平台通道；返回 false 表示本平台不可用（Web / 桌面降级）。
  Future<bool> ensureReady();

  /// Android 14+ 是否允许精确闹钟。其它平台恒为 true。
  Future<bool> exactAlarmsAllowed();

  /// 申请精确闹钟权限（会跳系统设置）。其它平台恒为 true。
  Future<bool> requestExactAlarms();

  /// 挂起一条通知。同 id 重复调用等价于覆盖。
  Future<void> schedule(PlannedReminder reminder, {required bool exact});

  /// 撤销一条通知。
  Future<void> cancel(int notificationId);

  /// 当前已挂起的通知 id。用于差量对账。
  Future<Set<int>> pendingIds();

  /// 撤销全部日程提醒。只动本模块 id 区间内的通知，不影响考试与成绩通知。
  Future<void> cancelAll();
}

/// 日程提醒排程器。
///
/// 每次对账都做三件事：算出应排的集合、撤掉不该在的、补上缺的。调用时机为
/// 启动完成、账号切换、条目增删改、勾选完成，以及 App 回到前台。
class AgendaReminderScheduler {
  AgendaReminderScheduler({
    required AgendaReminderGateway gateway,
    DateTime Function()? now,
    this.capacity = agendaReminderCapacity,
    this.window = agendaReminderWindow,
  }) : _gateway = gateway,
       _now = now ?? DateTime.now;

  final AgendaReminderGateway _gateway;
  final DateTime Function() _now;

  /// 单次最多挂起的条数。
  final int capacity;

  /// 滚动窗口长度。
  final Duration window;

  /// 精确闹钟被系统拒绝：界面上要提示风险（提醒可能延迟十几分钟）。
  final ValueNotifier<bool> exactAlarmsBlocked = ValueNotifier<bool>(false);

  /// 最近一次排程结果，供诊断与测试查看。
  AgendaReminderPlan lastPlan = const AgendaReminderPlan(
    reminders: [],
    candidates: 0,
    truncated: false,
  );

  Future<bool> ensureReady() => _gateway.ensureReady();

  /// 本平台是否支持定时提醒。
  bool get isSupported => _gateway.isSupported;

  /// 申请精确闹钟权限，成功后解除降级提示。
  Future<bool> requestExactAlarms() async {
    final granted = await _gateway.requestExactAlarms();
    exactAlarmsBlocked.value = !granted;
    return granted;
  }

  /// 重新对账。[entries] 传当前分区的全部条目。
  Future<AgendaReminderPlan> reschedule(
    Iterable<AgendaEntry> entries, {
    DateTime? at,
  }) async {
    if (!await _gateway.ensureReady()) {
      lastPlan = const AgendaReminderPlan(
        reminders: [],
        candidates: 0,
        truncated: false,
      );
      return lastPlan;
    }
    final now = at ?? _now();
    final plan = buildAgendaReminderPlan(
      entries: entries,
      now: now,
      window: window,
      limit: capacity,
    );
    lastPlan = plan;

    final exact = await _gateway.exactAlarmsAllowed();
    exactAlarmsBlocked.value = !exact;

    final desired = {
      for (final reminder in plan.reminders) reminder.notificationId,
    };
    final pending = await _gateway.pendingIds();
    // 只撤本模块区间内的：固定 id 的考试 / 成绩通知不归这里管。
    for (final id in pending) {
      if (id < agendaReminderNotificationIdBase) continue;
      if (desired.contains(id)) continue;
      await _gateway.cancel(id);
    }
    for (final reminder in plan.reminders) {
      await _gateway.schedule(reminder, exact: exact);
    }
    return plan;
  }

  /// 切换账号或退出演示时调用：先撤光，再按新分区重排。
  Future<void> reset() async {
    await _gateway.ensureReady();
    await _gateway.cancelAll();
    lastPlan = const AgendaReminderPlan(
      reminders: [],
      candidates: 0,
      truncated: false,
    );
  }

  void dispose() {
    exactAlarmsBlocked.dispose();
  }
}
