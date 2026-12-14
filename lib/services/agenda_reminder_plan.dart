import '../models/agenda_entry.dart';

/// 一条待排程的提醒。
///
/// 这是纯数据，不含任何平台对象：只描述「什么时候、弹哪条、带什么 payload」。
/// 平台层负责把它交给系统通知队列。
class PlannedReminder {
  const PlannedReminder({
    required this.entryId,
    required this.minutesBefore,
    required this.triggerAt,
    required this.notificationId,
    required this.title,
    required this.body,
    required this.payload,
  });

  final String entryId;

  /// 提前分钟数，0 表示准点。
  final int minutesBefore;

  final DateTime triggerAt;

  /// 提交给系统的通知 id，稳定且唯一。
  final int notificationId;

  final String title;
  final String body;

  /// 点击通知时的深链载荷，格式 `agenda:<entryId>`。
  final String payload;

  @override
  String toString() =>
      'PlannedReminder($entryId, -$minutesBefore, $triggerAt, $notificationId)';
}

/// 一次排程计算的结果。
class AgendaReminderPlan {
  const AgendaReminderPlan({
    required this.reminders,
    required this.candidates,
    required this.truncated,
  });

  /// 实际要排的提醒，按触发时间升序。
  final List<PlannedReminder> reminders;

  /// 窗口内合法但未来得及排的候选总数（含被截断的）。
  final int candidates;

  /// 是否因为条数上限被截断。
  final bool truncated;

  bool get isEmpty => reminders.isEmpty;
}

/// 单个 App 允许挂起的本地通知上限。
///
/// iOS 的 `UNUserNotificationCenter` 一条 App 只能挂 64 条，超出部分会被系统
/// 直接丢弃且不报错。这里留 8 条余量给即时通知（考试、成绩、课表变化）。
const int agendaReminderCapacity = 56;

/// 滚动窗口：只排未来 7 天。
const Duration agendaReminderWindow = Duration(days: 7);

/// 计算排程计划。
///
/// 规则：
/// 1. 只考虑未软删除、未完成、且配了提醒的条目。
/// 2. 只有「有确定时刻」的条目能算触发点：全天日程与没有截止时刻的待办跳过。
/// 3. 触发时刻必须严格晚于 [now]，且不超出 [now] + [window]。
/// 4. 按触发时刻升序，取前 [limit] 条；超出部分记为截断，等下次重排补上。
AgendaReminderPlan buildAgendaReminderPlan({
  required Iterable<AgendaEntry> entries,
  required DateTime now,
  Duration window = agendaReminderWindow,
  int limit = agendaReminderCapacity,
}) {
  final horizon = now.add(window);
  final candidates = <PlannedReminder>[];

  for (final entry in entries) {
    if (entry.isDeleted) continue;
    if (entry.isTodo && entry.done) continue;
    if (entry.reminderOffsets.isEmpty) continue;
    final anchor = _anchorOf(entry);
    if (anchor == null) continue;

    for (final minutesBefore in entry.reminderOffsets) {
      final trigger = anchor.subtract(Duration(minutes: minutesBefore));
      if (!trigger.isAfter(now)) continue;
      if (trigger.isAfter(horizon)) continue;
      candidates.add(
        PlannedReminder(
          entryId: entry.id,
          minutesBefore: minutesBefore,
          triggerAt: trigger,
          notificationId: agendaReminderNotificationId(
            entry.id,
            minutesBefore,
          ),
          title: entry.title,
          body: _bodyOf(entry, anchor, minutesBefore),
          payload: agendaReminderPayload(entry.id),
        ),
      );
    }
  }

  candidates.sort((left, right) {
    final byTime = left.triggerAt.compareTo(right.triggerAt);
    if (byTime != 0) return byTime;
    final byEntry = left.entryId.compareTo(right.entryId);
    if (byEntry != 0) return byEntry;
    return left.minutesBefore.compareTo(right.minutesBefore);
  });

  final limited = candidates.length > limit
      ? candidates.sublist(0, limit)
      : candidates;

  return AgendaReminderPlan(
    reminders: List.unmodifiable(limited),
    candidates: candidates.length,
    truncated: candidates.length > limit,
  );
}

/// 条目的时间锚点：日期加开始时刻。没有确定时刻的条目返回 null。
DateTime? _anchorOf(AgendaEntry entry) {
  final date = entry.date;
  final minute = entry.startMinute;
  if (date == null || minute == null) return null;
  if (entry.isEvent && entry.allDay) return null;
  return DateTime(
    date.year,
    date.month,
    date.day,
  ).add(Duration(minutes: minute));
}

String _bodyOf(AgendaEntry entry, DateTime anchor, int minutesBefore) {
  final clock = _clockText(anchor);
  final head = switch (minutesBefore) {
    0 => '$clock 开始',
    1440 => '明天 $clock',
    _ => '$clock 开始，还有${_minutesText(minutesBefore)}',
  };
  final location = entry.location.trim();
  if (location.isEmpty) return head;
  return '$head  $location';
}

String _minutesText(int minutes) {
  if (minutes % 60 == 0) return ' ${minutes ~/ 60} 小时';
  return ' $minutes 分钟';
}

String _clockText(DateTime value) {
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// 通知深链载荷。
String agendaReminderPayload(String entryId) => 'agenda:$entryId';

/// 从载荷里取出条目 id；不是日程提醒则返回 null。
String? agendaEntryIdFromPayload(String? payload) {
  final text = payload?.trim() ?? '';
  if (!text.startsWith('agenda:')) return null;
  final id = text.substring('agenda:'.length).trim();
  return id.isEmpty ? null : id;
}

/// 日程提醒通知 id 的起始值。低于它的 id 保留给考试、成绩等固定通知，
/// 排程器对账时只处理大于等于该值的通知。
const int agendaReminderNotificationIdBase = 100000;

/// 通知 id：由条目 id 与提前量算出的稳定 31 位正整数。
///
/// 用 FNV-1a 自己算而不用 `String.hashCode`：后者不保证跨进程稳定，
/// 换一次启动就撤不掉上一次排的通知。取值区间避开 3701–3799 的固定 id。
int agendaReminderNotificationId(String entryId, int minutesBefore) {
  const offset = agendaReminderNotificationIdBase;
  const range = 900000;
  var hash = 0x811c9dc5;
  for (final unit in '$entryId#$minutesBefore'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return offset + hash % range;
}
