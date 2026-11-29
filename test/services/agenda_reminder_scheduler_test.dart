import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/services/agenda_reminder_gateway.dart';
import 'package:njust_schedule/services/agenda_reminder_plan.dart';
import 'package:njust_schedule/services/agenda_reminder_scheduler.dart';

/// 固定「现在」：2026-11-29 08:00。
final _now = DateTime(2026, 11, 29, 8);

void main() {
  late InMemoryAgendaReminderGateway gateway;
  late AgendaReminderScheduler scheduler;

  setUp(() {
    gateway = InMemoryAgendaReminderGateway();
    scheduler = AgendaReminderScheduler(gateway: gateway, now: () => _now);
  });

  tearDown(() => scheduler.dispose());

  group('排程容量', () {
    test('120 条候选只排 56 条，且按时间升序', () async {
      final entries = [
        for (var index = 0; index < 120; index++)
          _event(id: 'e$index', dayOffset: index ~/ 20, at: 9 * 60 + index % 20),
      ];

      final plan = await scheduler.reschedule(entries);

      expect(plan.candidates, 120);
      expect(plan.truncated, isTrue);
      expect(gateway.scheduled.length, agendaReminderCapacity);
      expect(plan.reminders.length, agendaReminderCapacity);

      final times = [for (final r in plan.reminders) r.triggerAt];
      for (var index = 1; index < times.length; index++) {
        expect(
          times[index].isBefore(times[index - 1]),
          isFalse,
          reason: '第 $index 条早于前一条',
        );
      }
    });

    test('容量上限可配置，留出即时通知的余量', () async {
      final small = AgendaReminderScheduler(
        gateway: gateway,
        now: () => _now,
        capacity: 3,
      );
      addTearDown(small.dispose);
      final entries = [
        for (var index = 0; index < 10; index++)
          _event(id: 'c$index', dayOffset: 0, at: 9 * 60 + index),
      ];

      await small.reschedule(entries);

      expect(gateway.scheduled.length, 3);
    });

    test('固定 id 的即时通知不受日程排程影响', () async {
      gateway.scheduled[3701] = _placeholderReminder(3701);
      await scheduler.reschedule(const []);

      expect(gateway.scheduled.containsKey(3701), isTrue);
    });
  });

  group('筛选规则', () {
    test('已完成的待办不排提醒', () async {
      final entries = [
        _todo(id: 'done', at: 9 * 60, done: true),
        _todo(id: 'open', at: 10 * 60),
      ];

      final plan = await scheduler.reschedule(entries);

      expect(plan.reminders.map((r) => r.entryId), ['open']);
    });

    test('软删除的条目不排提醒', () async {
      final entries = [
        _event(id: 'gone', dayOffset: 0, at: 9 * 60).copyWith(
          deletedAt: _now,
        ),
      ];

      final plan = await scheduler.reschedule(entries);

      expect(plan.reminders, isEmpty);
    });

    test('没有时间锚点的条目不排提醒', () async {
      final entries = [
        // 全天日程。
        _event(id: 'allDay', dayOffset: 0, at: null, allDay: true),
        // 没有截止时刻的待办。
        _todo(id: 'noTime', at: null),
      ];

      final plan = await scheduler.reschedule(entries);

      expect(plan.reminders, isEmpty);
    });

    test('过去触发点与超出窗口的都不排', () async {
      final entries = [
        // 今天 09:00 准点提醒，现在已经 08:00，合法。
        _event(id: 'today', dayOffset: 0, at: 9 * 60),
        // 今天 08:00 准点提醒，触发时刻等于现在，不算未来。
        _event(id: 'now', dayOffset: 0, at: 8 * 60),
        // 8 天后，超出 7 天窗口。
        _event(id: 'far', dayOffset: 8, at: 9 * 60),
      ];

      final plan = await scheduler.reschedule(entries);

      expect(plan.reminders.map((r) => r.entryId), ['today']);
    });

    test('多条提醒按时差各自排一条', () async {
      final entries = [
        _event(id: 'multi', dayOffset: 1, at: 10 * 60).copyWith(
          reminderOffsets: const [0, 15, 60],
        ),
      ];

      final plan = await scheduler.reschedule(entries);

      expect(plan.reminders.length, 3);
      expect(
        plan.reminders.map((r) => r.triggerAt).toList(),
        [
          DateTime(2026, 11, 30, 9, 0),
          DateTime(2026, 11, 30, 9, 45),
          DateTime(2026, 11, 30, 10, 0),
        ],
      );
    });
  });

  group('差量对账', () {
    test('条目被删除后对应通知被撤销', () async {
      final keep = _event(id: 'keep', dayOffset: 0, at: 9 * 60);
      final drop = _event(id: 'drop', dayOffset: 0, at: 10 * 60);
      await scheduler.reschedule([keep, drop]);
      expect(gateway.scheduled.length, 2);

      await scheduler.reschedule([keep]);

      expect(gateway.scheduled.length, 1);
      expect(gateway.scheduled.values.single.entryId, 'keep');
    });

    test('勾选完成后通知立即撤销', () async {
      final todo = _todo(id: 'task', at: 9 * 60);
      await scheduler.reschedule([todo]);
      expect(gateway.scheduled.length, 1);

      await scheduler.reschedule([todo.copyWith(done: true)]);

      expect(gateway.scheduled, isEmpty);
    });

    test('切换账号时先清空再按新分区重排', () async {
      await scheduler.reschedule([
        _event(id: 'old', dayOffset: 0, at: 9 * 60),
      ]);
      expect(gateway.scheduled.length, 1);

      await scheduler.reset();
      await scheduler.reschedule([
        _event(id: 'new', dayOffset: 0, at: 10 * 60),
      ]);

      expect(gateway.scheduled.values.single.entryId, 'new');
    });
  });

  group('精确闹钟降级', () {
    test('允许精确闹钟时用 exactAllowWhileIdle', () async {
      await scheduler.reschedule([
        _event(id: 'x', dayOffset: 0, at: 9 * 60),
      ]);

      expect(gateway.exactModes.values.single, isTrue);
      expect(scheduler.exactAlarmsBlocked.value, isFalse);
    });

    test('未授予精确闹钟时降级为非精确并置位提示', () async {
      gateway.exactAllowed = false;

      await scheduler.reschedule([
        _event(id: 'x', dayOffset: 0, at: 9 * 60),
      ]);

      expect(gateway.exactModes.values.single, isFalse);
      expect(scheduler.exactAlarmsBlocked.value, isTrue);
    });

    test('申请成功后解除降级提示', () async {
      gateway.exactAllowed = false;
      await scheduler.reschedule([
        _event(id: 'x', dayOffset: 0, at: 9 * 60),
      ]);
      expect(scheduler.exactAlarmsBlocked.value, isTrue);

      final granted = await scheduler.requestExactAlarms();

      expect(granted, isTrue);
      expect(scheduler.exactAlarmsBlocked.value, isFalse);
    });

    test('平台不支持时排程为空且不抛异常', () async {
      final unsupported = AgendaReminderScheduler(
        gateway: InMemoryAgendaReminderGateway(supported: false),
        now: () => _now,
      );
      addTearDown(unsupported.dispose);

      final plan = await unsupported.reschedule([
        _event(id: 'x', dayOffset: 0, at: 9 * 60),
      ]);

      expect(plan.reminders, isEmpty);
    });
  });

  group('通知 id', () {
    test('同一条目同提前量稳定，不同组合不重复', () {
      final first = agendaReminderNotificationId('entry-1', 15);
      final again = agendaReminderNotificationId('entry-1', 15);
      final other = agendaReminderNotificationId('entry-1', 30);
      final otherEntry = agendaReminderNotificationId('entry-2', 15);

      expect(first, again);
      expect({first, other, otherEntry}.length, 3);
      expect(first, greaterThanOrEqualTo(agendaReminderNotificationIdBase));
      expect(first, lessThan(agendaReminderNotificationIdBase + 900000));
      // 不能撞上考试 / 成绩这类固定 id。
      expect(first, greaterThan(3799));
    });

    test('载荷可以还原条目 id', () {
      final payload = agendaReminderPayload('abc');
      expect(agendaEntryIdFromPayload(payload), 'abc');
      expect(agendaEntryIdFromPayload('exams'), isNull);
      expect(agendaEntryIdFromPayload(null), isNull);
      expect(agendaEntryIdFromPayload('agenda:'), isNull);
    });
  });
}

AgendaEntry _event({
  required String id,
  required int dayOffset,
  required int? at,
  bool allDay = false,
}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.event,
    title: '日程 $id',
    date: AgendaEntry.dayOnly(_now).add(Duration(days: dayOffset)),
    startMinute: at,
    endMinute: at == null ? null : at + 60,
    allDay: allDay,
    createdAt: _now,
    reminderOffsets: const [0],
  );
}

AgendaEntry _todo({required String id, required int? at, bool done = false}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.todo,
    title: '待办 $id',
    date: AgendaEntry.dayOnly(_now),
    startMinute: at,
    done: done,
    createdAt: _now,
    reminderOffsets: const [0],
  );
}

PlannedReminder _placeholderReminder(int id) {
  return PlannedReminder(
    entryId: 'fixed-$id',
    minutesBefore: 0,
    triggerAt: _now,
    notificationId: id,
    title: '固定',
    body: '固定',
    payload: 'exams',
  );
}
