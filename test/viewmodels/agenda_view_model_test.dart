import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/models/agenda_recurrence.dart';
import 'package:njust_schedule/models/agenda_view_mode.dart';
import 'package:njust_schedule/repositories/agenda_repository.dart';
import 'package:njust_schedule/viewmodels/agenda_view_model.dart';

/// 2026-11-27 是周五。
final _now = DateTime(2026, 11, 27, 10, 0);

AgendaEntry _todo({
  String id = 't1',
  String title = '交作业',
  DateTime? date,
  int? minute,
  bool done = false,
  String courseKey = '',
}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.todo,
    title: title,
    date: date,
    startMinute: minute,
    done: done,
    courseKey: courseKey,
    createdAt: _now,
    completedAt: done ? _now : null,
  );
}

AgendaEntry _event({
  String id = 'e1',
  DateTime? date,
  int start = 9 * 60,
  int end = 10 * 60,
  bool allDay = false,
}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.event,
    title: '日程 $id',
    date: date ?? DateTime(2026, 11, 27),
    startMinute: start,
    endMinute: end,
    allDay: allDay,
    createdAt: _now,
  );
}

void main() {
  late MemoryAgendaRepository repository;
  late AgendaViewModel viewModel;

  setUp(() async {
    repository = MemoryAgendaRepository();
    viewModel = AgendaViewModel(repository, now: () => _now);
    await viewModel.ready;
  });

  tearDown(() {
    viewModel.dispose();
  });

  group('默认值', () {
    test('默认选中今天', () {
      expect(AgendaEntry.isSameDay(viewModel.selectedDate, _now), isTrue);
      expect(AgendaEntry.isSameDay(viewModel.today, _now), isTrue);
    });

    test('新建日程默认长 60 分钟', () {
      final draft = viewModel.draftEvent(startMinute: 8 * 60);
      expect(draft.startMinute, 8 * 60);
      expect(draft.endMinute, 9 * 60);
      expect(draft.date, DateTime(2026, 11, 27));
      expect(draft.kind, AgendaEntryKind.event);
    });

    test('新建日程不指定时刻时按全天处理', () {
      final draft = viewModel.draftEvent();
      expect(draft.startMinute, isNull);
      expect(draft.isTimed, isFalse);
    });

    test('新建待办默认落在选中日期、不带时刻', () {
      final draft = viewModel.draftTodo();
      expect(draft.isTodo, isTrue);
      expect(draft.date, DateTime(2026, 11, 27));
      expect(draft.startMinute, isNull);
    });

    test('每次生成的 id 都不同', () {
      final ids = {for (var i = 0; i < 20; i++) viewModel.newId()};
      expect(ids.length, 20);
    });
  });

  group('保存', () {
    test('标题为空时报错且不写入', () async {
      expect(
        () => viewModel.save(viewModel.draftEvent()),
        throwsA(isA<FormatException>()),
      );
      expect(viewModel.entries, isEmpty);
    });

    test('标题两端空白被去掉', () async {
      final draft = viewModel.draftEvent(startMinute: 8 * 60);
      await viewModel.save(draft.copyWith(title: '  小组讨论  '));
      expect(viewModel.entries.single.title, '小组讨论');
    });

    test('日程缺日期时补为选中日期', () async {
      final draft = AgendaEntry(
        id: 'x',
        kind: AgendaEntryKind.event,
        title: '补日期',
        createdAt: _now,
      );
      await viewModel.save(draft);
      expect(viewModel.entries.single.date, DateTime(2026, 11, 27));
      // 没有时刻的日程被归一化为全天，否则它既不在时间轴上也不在顶部区。
      expect(viewModel.entries.single.allDay, isTrue);
    });

    test('全天日程清掉起止时刻', () async {
      final draft = viewModel
          .draftEvent(startMinute: 9 * 60)
          .copyWith(title: '全天', allDay: true);
      await viewModel.save(draft);
      final saved = viewModel.entries.single;
      expect(saved.startMinute, isNull);
      expect(saved.endMinute, isNull);
      expect(saved.allDay, isTrue);
    });

    test('待办清掉结束时刻', () async {
      final draft = viewModel
          .draftTodo(dueMinute: 20 * 60)
          .copyWith(title: '交作业', endMinute: 21 * 60);
      await viewModel.save(draft);
      expect(viewModel.entries.single.endMinute, isNull);
    });

    test('保存到别的日期时页面不跳走，只在结果里标记', () async {
      final draft = viewModel.draftEvent(date: DateTime(2026, 12, 1));
      final saved = await viewModel.save(draft.copyWith(title: '下周'));
      expect(viewModel.selectedDate, DateTime(2026, 11, 27));
      expect(saved.movedToOtherDay, isTrue);
      expect(saved.date, DateTime(2026, 12, 1));
    });

    test('保存到当前日期不算跨日', () async {
      final draft = viewModel.draftEvent(date: DateTime(2026, 11, 27));
      final saved = await viewModel.save(draft.copyWith(title: '今天'));
      expect(saved.movedToOtherDay, isFalse);
    });
  });

  group('按日筛选', () {
    test('时间轴与顶部固定区分开', () async {
      await repository.upsert(_event(id: 'a'));
      await repository.upsert(_event(id: 'b', allDay: true));
      await repository.upsert(_todo(id: 'c', date: DateTime(2026, 11, 27)));
      await repository.upsert(_todo(id: 'd', date: DateTime(2026, 11, 28)));

      expect(viewModel.selectedDayTimedEntries.map((entry) => entry.id), ['a']);
      expect(
        viewModel.selectedDayAllDayEntries.map((entry) => entry.id).toSet(),
        {'b', 'c'},
      );
    });

    test('已完成的待办仍留在当天，只是状态为已完成', () async {
      // 曾经把已完成的待办从当天过滤掉，用户打钩后条目消失，看起来像被删除。
      await repository.upsert(
        _todo(id: 'done', date: DateTime(2026, 11, 27), done: true),
      );
      expect(viewModel.selectedDayAllDayEntries.map((entry) => entry.id), [
        'done',
      ]);
      expect(viewModel.selectedDayAllDayEntries.single.done, isTrue);
    });
  });

  group('分组', () {
    test('按今天、本周、更晚、未安排划分，已完成的按开关隐藏', () async {
      await repository.upsert(_event(id: 'today'));
      await repository.upsert(
        _todo(id: 'overdue', date: DateTime(2026, 11, 25)),
      );
      await repository.upsert(
        _todo(id: 'weekend', date: DateTime(2026, 11, 29)),
      );
      await repository.upsert(_todo(id: 'later', date: DateTime(2026, 12, 20)));
      await repository.upsert(_todo(id: 'none'));
      await repository.upsert(_todo(id: 'done', done: true));

      // 默认是显示已完成的，这里先关掉再验证隐藏行为。
      viewModel.showCompleted = false;
      var groups = viewModel.buildGroups();
      expect(groups.map((group) => group.group), [
        AgendaGroup.overdue,
        AgendaGroup.today,
        AgendaGroup.thisWeek,
        AgendaGroup.later,
        AgendaGroup.unscheduled,
      ]);
      // 逾期未完成的待办单独成组，不再并入今天。
      expect(groups.first.entries.map((entry) => entry.id), ['overdue']);
      expect(groups[1].entries.map((entry) => entry.id), ['today']);

      viewModel.showCompleted = true;
      groups = viewModel.buildGroups();
      expect(groups.last.group, AgendaGroup.completed);
      expect(groups.last.entries.single.id, 'done');
    });

    test('空分组不返回', () {
      expect(viewModel.buildGroups(), isEmpty);
    });

    test('周日仍算在本周内', () async {
      // 2026-11-29 是周日。
      final sunday = AgendaViewModel(
        MemoryAgendaRepository.withEntries([
          _todo(id: 'sunday', date: DateTime(2026, 11, 29)),
        ]),
        now: () => _now,
      );
      addTearDown(sunday.dispose);
      await sunday.ready;
      final groups = sunday.buildGroups();
      expect(groups.map((group) => group.group), [AgendaGroup.thisWeek]);
    });
  });

  group('完成状态', () {
    test('勾选写入完成时间，取消勾选清空', () async {
      await repository.upsert(_todo(id: 'a'));
      await viewModel.toggleDone('a');
      expect(viewModel.entries.single.done, isTrue);
      expect(viewModel.entries.single.completedAt, isNotNull);

      await viewModel.toggleDone('a');
      expect(viewModel.entries.single.done, isFalse);
      expect(viewModel.entries.single.completedAt, isNull);
    });

    test('日程不会被勾选', () async {
      await repository.upsert(_event(id: 'e'));
      await viewModel.toggleDone('e');
      expect(viewModel.entries.single.done, isFalse);
    });

    test('清空已完成返回删除条数', () async {
      await repository.upsert(_todo(id: 'a', done: true));
      await repository.upsert(_todo(id: 'b'));
      await repository.upsert(_event(id: 'e'));

      expect(await viewModel.clearCompleted(), 1);
      expect(viewModel.entries.map((entry) => entry.id).toSet(), {'b', 'e'});
      expect(await viewModel.clearCompleted(), 0);
    });

    test('未完成计数只看未完成的待办', () async {
      await repository.upsert(_todo(id: 'a'));
      await repository.upsert(_todo(id: 'b', done: true));
      await repository.upsert(_event(id: 'e'));
      expect(viewModel.unfinishedTodoCount, 1);
    });

    test('课程未完成计数按课程键', () async {
      await repository.upsert(_todo(id: 'a', courseKey: 'code:1'));
      await repository.upsert(_todo(id: 'b', courseKey: 'code:1', done: true));
      await repository.upsert(_todo(id: 'c', courseKey: 'code:2'));
      expect(viewModel.unfinishedTodoCountForCourse('code:1'), 1);
      expect(viewModel.unfinishedTodoCountForCourse(''), 0);
    });
  });

  group('跨零点', () {
    test('前一天的隔夜日程进入当天视图', () async {
      await repository.upsert(
        _event(
          id: 'late',
          date: DateTime(2026, 11, 26),
          start: 22 * 60 + 30,
        ).copyWith(endMinute: 24 * 60 + 60),
      );
      await repository.upsert(
        _event(id: 'normal', date: DateTime(2026, 11, 26), end: 23 * 60),
      );
      final carried = viewModel.selectedDayPreviousNightEntries;
      expect(carried.map((entry) => entry.id), ['late']);
      // 当天自己的条目里不会重复出现这一条。
      expect(
        viewModel.selectedDayTimedEntries.map((entry) => entry.id),
        isNot(contains('late')),
      );
    });
  });

  group('呈现方式', () {
    test('默认时间轴，切换后写回仓库', () async {
      expect(viewModel.viewMode, AgendaViewMode.timeline);
      await viewModel.setViewMode(AgendaViewMode.grouped);
      expect(viewModel.viewMode, AgendaViewMode.grouped);
      expect(repository.viewMode, AgendaViewMode.grouped);
    });

    test('切换到同一个模式不触发通知', () async {
      var notified = 0;
      viewModel.addListener(() => notified += 1);
      await viewModel.setViewMode(AgendaViewMode.timeline);
      expect(notified, 0);
    });
  });

  group('逾期', () {
    test('只有未完成的待办算逾期，过期日程从清单退出', () async {
      await repository.upsert(_todo(id: 'late', date: DateTime(2026, 11, 25)));
      await repository.upsert(_event(id: 'past', date: DateTime(2026, 11, 25)));
      expect(viewModel.overdueTodoCount, 1);
      final groups = viewModel.buildGroups();
      final overdue = groups.firstWhere(
        (group) => group.group == AgendaGroup.overdue,
      );
      expect(overdue.entries.map((entry) => entry.id), ['late']);
      // 过期日程不进逾期，也不留在「今天」：它从默认清单里自然退出。
      expect(
        groups.any((group) => group.entries.any((entry) => entry.id == 'past')),
        isFalse,
      );
    });

    test('软删除可以撤销，撤销后条目回到原分组', () async {
      await repository.upsert(_todo(id: 'undo', date: DateTime(2026, 11, 27)));
      expect(viewModel.selectedDayAllDayEntries.map((e) => e.id), ['undo']);

      await viewModel.remove('undo');
      expect(viewModel.selectedDayAllDayEntries, isEmpty);

      await viewModel.restoreDeleted(['undo']);
      expect(viewModel.selectedDayAllDayEntries.map((e) => e.id), ['undo']);
    });

    test('清空前能拿到已完成待办的 id，撤销按 id 恢复', () async {
      await repository.upsert(
        _todo(id: 'done', date: DateTime(2026, 11, 27), done: true),
      );
      expect(viewModel.completedTodoIds, ['done']);

      final removed = await viewModel.clearCompleted();
      expect(removed, 1);
      expect(viewModel.completedTodoIds, isEmpty);

      await viewModel.restoreDeleted(['done']);
      expect(viewModel.completedTodoIds, ['done']);
    });

    test('已完成的待办不算逾期', () async {
      await repository.upsert(
        _todo(id: 'done', date: DateTime(2026, 11, 25), done: true),
      );
      expect(viewModel.overdueTodoCount, 0);
    });

    test('全部顺延到今天并可撤销', () async {
      await repository.upsert(_todo(id: 'a', date: DateTime(2026, 11, 25)));
      await repository.upsert(_todo(id: 'b', date: DateTime(2026, 11, 26)));

      expect(await viewModel.shiftOverdueToToday(), 2);
      expect(viewModel.overdueTodoCount, 0);
      final todayEntries = viewModel.entries.where(
        (entry) =>
            entry.date != null &&
            AgendaEntry.isSameDay(entry.date!, DateTime(2026, 11, 27)),
      );
      expect(todayEntries.length, 2);

      expect(await viewModel.undoOverdueShift(), 2);
      expect(viewModel.overdueTodoCount, 2);
    });

    test('没有逾期时顺延返回 0', () async {
      expect(await viewModel.shiftOverdueToToday(), 0);
      expect(await viewModel.undoOverdueShift(), 0);
    });

    test('课程维度能查出是否存在逾期', () async {
      await repository.upsert(
        _todo(id: 'a', date: DateTime(2026, 11, 25), courseKey: 'code:1'),
      );
      expect(viewModel.hasOverdueTodoForCourse('code:1'), isTrue);
      expect(viewModel.hasOverdueTodoForCourse('code:2'), isFalse);
      expect(viewModel.hasOverdueTodoForCourse(''), isFalse);
    });
  });

  group('已完成的呈现', () {
    test('当天已完成待办单独成组，便于顶部折叠区消费', () async {
      await repository.upsert(
        _todo(id: 'done', date: DateTime(2026, 11, 27), done: true),
      );
      await repository.upsert(_todo(id: 'open', date: DateTime(2026, 11, 27)));
      final completed = viewModel.selectedDayCompletedTodos;
      expect(completed.map((entry) => entry.id), ['done']);
    });

    test('已完成分组按完成时间倒序', () async {
      final older = _todo(
        id: 'older',
        done: true,
      ).copyWith(completedAt: DateTime(2026, 11, 26, 9));
      final newer = _todo(
        id: 'newer',
        done: true,
      ).copyWith(completedAt: DateTime(2026, 11, 27, 9));
      await repository.upsert(older);
      await repository.upsert(newer);
      viewModel.showCompleted = true;
      final groups = viewModel.buildGroups();
      final completed = groups.firstWhere(
        (group) => group.group == AgendaGroup.completed,
      );
      expect(completed.entries.map((entry) => entry.id), ['newer', 'older']);
    });
  });

  group('重复系列', () {
    // 2026-11-27 是周五，系列就按「每周五」建，实例与选中日期对齐。
    AgendaEntry weekly(String id, DateTime start, {bool done = false}) {
      return AgendaEntry(
        id: id,
        kind: AgendaEntryKind.todo,
        title: '每周交作业',
        date: start,
        startMinute: 20 * 60,
        done: done,
        rrule: 'FREQ=WEEKLY;BYDAY=FR',
        createdAt: DateTime(2026, 11, 1),
      );
    }

    test('系列在每一天的实例都能被选中日期取到', () async {
      await repository.upsert(weekly('series', DateTime(2026, 11, 20)));

      expect(viewModel.selectedDayEntries.map((entry) => entry.dateKey), [
        '2026-11-27',
      ]);
      expect(viewModel.selectedDayEntries.single.done, isFalse);
    });

    test('勾选实例只影响这一天，系列定义不变', () async {
      await repository.upsert(weekly('series', DateTime(2026, 11, 20)));

      await viewModel.toggleDone('series@2026-11-27');

      expect(viewModel.selectedDayEntries.single.done, isTrue);
      viewModel.selectDate(DateTime(2026, 12, 4));
      expect(viewModel.selectedDayEntries.single.done, isFalse);
      expect(repository.overrides.length, 1);
    });

    test('删除实例只取消这一次，删除系列才整条消失', () async {
      await repository.upsert(weekly('series', DateTime(2026, 11, 20)));

      await viewModel.remove('series@2026-11-27');
      expect(viewModel.selectedDayEntries, isEmpty);
      expect(repository.entries.length, 1, reason: '系列本身还在');
      expect(repository.overrides.single.cancelled, isTrue);

      await viewModel.remove('series');
      expect(repository.entries.where((entry) => !entry.isDeleted), isEmpty);
      expect(repository.overrides, isEmpty, reason: '系列删掉后覆写也要清掉');
    });

    test('撤销删除实例会恢复这一天', () async {
      await repository.upsert(weekly('series', DateTime(2026, 11, 20)));
      await viewModel.remove('series@2026-11-27');

      await viewModel.restoreDeleted(['series@2026-11-27']);

      expect(viewModel.selectedDayEntries.map((e) => e.id), [
        'series@2026-11-27',
      ]);
    });
  });

  group('任意日期取数', () {
    test('相邻日期各自返回当天条目，不改选中日期', () async {
      await repository.upsert(_event(id: 'friday'));
      await repository.upsert(
        _event(id: 'saturday', date: DateTime(2026, 11, 28)),
      );
      await repository.upsert(
        _todo(id: 'sunday', date: DateTime(2026, 11, 29), minute: 18 * 60),
      );

      expect(
        viewModel.timedEntriesOn(DateTime(2026, 11, 28)).map((e) => e.id),
        ['saturday'],
      );
      expect(
        viewModel.timedEntriesOn(DateTime(2026, 11, 29)).map((e) => e.id),
        ['sunday'],
      );
      expect(
        viewModel.allDayEntriesOn(DateTime(2026, 11, 27)).map((e) => e.id),
        isEmpty,
      );
      expect(viewModel.selectedDate, DateTime(2026, 11, 27));
    });

    test('任意日期能取到前一天跨零点延续过来的日程', () async {
      await repository.upsert(
        _event(
          id: 'late',
          date: DateTime(2026, 11, 27),
          start: 22 * 60 + 30,
        ).copyWith(endMinute: 24 * 60 + 60),
      );
      await repository.upsert(
        _event(id: 'normal', date: DateTime(2026, 11, 27), end: 23 * 60),
      );

      expect(
        viewModel
            .previousNightEntriesOn(DateTime(2026, 11, 28))
            .map((e) => e.id),
        ['late'],
      );
      expect(viewModel.previousNightEntriesOn(DateTime(2026, 11, 27)), isEmpty);
    });
  });

  group('拖拽改期', () {
    test('普通日程改日期与时间后可以撤销', () async {
      await repository.upsert(_event(id: 'move'));
      final entry = viewModel.entries.single;

      final change = await viewModel.rescheduleEntry(
        entry,
        date: DateTime(2026, 11, 28),
        startMinute: 15 * 60,
        endMinute: 16 * 60 + 30,
      );

      expect(change, isNotNull);
      expect(change!.isDetachedInstance, isFalse);
      expect(viewModel.entries.single.date, DateTime(2026, 11, 28));
      expect(viewModel.entries.single.startMinute, 15 * 60);
      expect(viewModel.entries.single.endMinute, 16 * 60 + 30);

      await viewModel.undoReschedule(change);
      expect(viewModel.entries.single.date, DateTime(2026, 11, 27));
      expect(viewModel.entries.single.startMinute, 9 * 60);
      expect(viewModel.entries.single.endMinute, 10 * 60);
    });

    test('位置没变时不写库、不返回结果', () async {
      await repository.upsert(_event(id: 'same'));
      final change = await viewModel.rescheduleEntry(
        viewModel.entries.single,
        date: DateTime(2026, 11, 27),
        startMinute: 9 * 60,
        endMinute: 10 * 60,
      );
      expect(change, isNull);
    });

    test('待办只改截止时刻，不产生结束时刻', () async {
      await repository.upsert(
        _todo(id: 'todo', date: DateTime(2026, 11, 27), minute: 18 * 60),
      );
      final change = await viewModel.rescheduleEntry(
        viewModel.entries.single,
        date: DateTime(2026, 11, 28),
        startMinute: 20 * 60,
        endMinute: 21 * 60,
      );
      expect(change, isNotNull);
      expect(viewModel.entries.single.isTodo, isTrue);
      expect(viewModel.entries.single.startMinute, 20 * 60);
      expect(viewModel.entries.single.endMinute, isNull);
      expect(viewModel.entries.single.date, DateTime(2026, 11, 28));
    });

    test('重复系列只移动本次：原日期取消，新位置独立成条并可撤销', () async {
      await repository.upsert(
        AgendaEntry(
          id: 'series',
          kind: AgendaEntryKind.event,
          title: '每周例会',
          date: DateTime(2026, 11, 20),
          startMinute: 9 * 60,
          endMinute: 10 * 60,
          rrule: 'FREQ=WEEKLY;BYDAY=FR',
          createdAt: DateTime(2026, 11, 1),
        ),
      );
      final instance = viewModel.selectedDayEntries.single;

      final change = await viewModel.rescheduleEntry(
        instance,
        date: DateTime(2026, 11, 28),
        startMinute: 14 * 60,
        endMinute: 15 * 60,
      );

      expect(change, isNotNull);
      expect(change!.isDetachedInstance, isTrue);
      expect(viewModel.selectedDayEntries, isEmpty, reason: '原日期那一次已取消');
      expect(
        viewModel.timedEntriesOn(DateTime(2026, 11, 28)).single.title,
        '每周例会',
      );
      // 系列定义原样保留，新位置只有一条脱离系列的独立条目。
      expect(repository.entries.length, 2);
      expect(
        repository.entries.where((entry) => entry.id == 'series').single.rrule,
        'FREQ=WEEKLY;BYDAY=FR',
      );
      expect(
        repository.entries.where((entry) => entry.id != 'series').single.rrule,
        isNull,
      );

      await viewModel.undoReschedule(change);
      expect(viewModel.selectedDayEntries.single.title, '每周例会');
      expect(viewModel.timedEntriesOn(DateTime(2026, 11, 28)), isEmpty);
    });

    test('移动带既有覆写的重复实例后撤销，原覆写原样恢复', () async {
      await repository.upsert(
        AgendaEntry(
          id: 'series',
          kind: AgendaEntryKind.event,
          title: '每周例会',
          date: DateTime(2026, 11, 20),
          startMinute: 9 * 60,
          endMinute: 10 * 60,
          rrule: 'FREQ=WEEKLY;BYDAY=FR',
          createdAt: DateTime(2026, 11, 1),
        ),
      );
      await repository.upsertOverride(
        AgendaRecurrenceOverride(
          entryId: 'series',
          instanceDateKey: '2026-11-27',
          title: '这周改过名字',
          updatedAt: _now,
        ),
      );
      final instance = viewModel.selectedDayEntries.single;
      expect(instance.title, '这周改过名字');

      final change = await viewModel.rescheduleEntry(
        instance,
        date: DateTime(2026, 11, 28),
        startMinute: 14 * 60,
        endMinute: 15 * 60,
      );
      expect(change, isNotNull);
      expect(
        viewModel.timedEntriesOn(DateTime(2026, 11, 28)).single.title,
        '这周改过名字',
      );
      expect(viewModel.selectedDayEntries, isEmpty);

      await viewModel.undoReschedule(change!);
      final restored = viewModel.selectedDayEntries.single;
      expect(restored.title, '这周改过名字');
      expect(repository.overrides.length, 1);
    });

    test('月视图密度可设置并通知界面', () async {
      var notified = 0;
      viewModel.addListener(() => notified += 1);
      expect(viewModel.calendarDensity, AgendaCalendarDensity.comfortable);

      await viewModel.setCalendarDensity(AgendaCalendarDensity.compact);
      expect(viewModel.calendarDensity, AgendaCalendarDensity.compact);
      expect(notified, 1);
    });
  });

  group('日期导航', () {
    test('前后移动一天并回到今天', () {
      viewModel.shiftDay(1);
      expect(viewModel.selectedDate, DateTime(2026, 11, 28));
      viewModel.shiftDay(-2);
      expect(viewModel.selectedDate, DateTime(2026, 11, 26));
      viewModel.goToToday();
      expect(viewModel.selectedDate, DateTime(2026, 11, 27));
    });

    test('移动 0 天不触发通知', () {
      var notified = 0;
      viewModel.addListener(() => notified += 1);
      viewModel.shiftDay(0);
      expect(notified, 0);
    });
  });
}
