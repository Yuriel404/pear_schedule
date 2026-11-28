import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/agenda_entry.dart';

AgendaEntry _event({
  String id = 'e1',
  String title = '小组讨论',
  DateTime? date,
  int? start = 14 * 60,
  int? end = 15 * 60,
  bool allDay = false,
  String courseKey = '',
}) {
  return AgendaEntry(
    id: id,
    kind: AgendaEntryKind.event,
    title: title,
    date: date ?? DateTime(2026, 11, 27),
    startMinute: start,
    endMinute: end,
    allDay: allDay,
    courseKey: courseKey,
    createdAt: DateTime(2026, 11, 20, 9, 30),
  );
}

void main() {
  group('序列化', () {
    test('完整日程往返后字段一致', () {
      final entry = AgendaEntry(
        id: 'abc',
        kind: AgendaEntryKind.event,
        title: '小组讨论',
        note: '带参考资料',
        location: '图书馆研讨室',
        date: DateTime(2026, 11, 27),
        startMinute: 14 * 60,
        endMinute: 15 * 60 + 30,
        courseKey: 'code:21420102',
        courseTitle: '数据结构',
        createdAt: DateTime(2026, 11, 20, 9, 30),
      );

      final decoded = AgendaEntry.fromJson(entry.toJson());

      expect(decoded, isNotNull);
      expect(decoded!.id, entry.id);
      expect(decoded.title, entry.title);
      expect(decoded.note, entry.note);
      expect(decoded.location, entry.location);
      expect(decoded.dateKey, '2026-11-27');
      expect(decoded.startMinute, 14 * 60);
      expect(decoded.endMinute, 15 * 60 + 30);
      expect(decoded.courseKey, 'code:21420102');
      expect(decoded.courseTitle, '数据结构');
      expect(decoded.createdAt, entry.createdAt);
    });

    test('没有日期的待办可以往返', () {
      final entry = AgendaEntry(
        id: 't1',
        kind: AgendaEntryKind.todo,
        title: '还书',
        createdAt: DateTime(2026, 11, 20),
      );

      final decoded = AgendaEntry.fromJson(entry.toJson());

      expect(decoded, isNotNull);
      expect(decoded!.isTodo, isTrue);
      expect(decoded.date, isNull);
      expect(decoded.isUnscheduled, isTrue);
      expect(decoded.timeLabel, '未安排');
    });

    test('待办不保留结束时刻', () {
      final entry = AgendaEntry(
        id: 't2',
        kind: AgendaEntryKind.todo,
        title: '交作业',
        date: DateTime(2026, 11, 27),
        startMinute: 20 * 60,
        endMinute: 21 * 60,
        createdAt: DateTime(2026, 11, 20),
      );

      final decoded = AgendaEntry.fromJson(entry.toJson());

      expect(decoded!.endMinute, isNull);
      expect(decoded.timeLabel, '20:00 截止');
    });

    test('日程缺日期视为坏数据，直接丢弃', () {
      final json = {
        'id': 'broken',
        'kind': 'event',
        'title': '没有日期',
        'createdAt': DateTime(2026, 11, 20).millisecondsSinceEpoch,
      };

      expect(AgendaEntry.fromJson(json), isNull);
    });

    test('缺少 id 或标题时丢弃', () {
      expect(
        AgendaEntry.fromJson({
          'kind': 'todo',
          'title': 'x',
          'createdAt': 1,
        }),
        isNull,
      );
      expect(
        AgendaEntry.fromJson({
          'id': 'a',
          'kind': 'todo',
          'createdAt': 1,
        }),
        isNull,
      );
    });

    test('越界时刻按无时刻处理', () {
      final json = {
        'id': 'a',
        'kind': 'todo',
        'title': 'x',
        'start': 25 * 60,
        'createdAt': DateTime(2026, 11, 20).millisecondsSinceEpoch,
      };

      expect(AgendaEntry.fromJson(json)!.startMinute, isNull);
    });

    test('整份存档解码：坏条目被跳过，其余保留', () {
      final raw =
          '[{"id":"a","kind":"todo","title":"一","createdAt":1},'
          '{"kind":"todo","title":"缺 id","createdAt":1},'
          '{"id":"b","kind":"event","title":"二","date":"2026-11-27",'
          '"createdAt":2}]';

      final entries = AgendaEntry.decodeAll(raw);

      // 解码后按统一排序：有日期的条目排在前，未安排日期的排在最后。
      expect(entries.map((entry) => entry.id), ['b', 'a']);
    });

    test('存档不是 JSON 时返回空列表', () {
      expect(AgendaEntry.decodeAll('not json'), isEmpty);
      expect(AgendaEntry.decodeAll(''), isEmpty);
      expect(AgendaEntry.decodeAll('{"a":1}'), isEmpty);
    });

    test('空列表编码为空串', () {
      expect(AgendaEntry.encodeAll(const []), isEmpty);
    });
  });

  group('日期与时刻文本', () {
    test('解析合法日期', () {
      final date = AgendaEntry.parseDateKey('2026-11-27');
      expect(date, DateTime(2026, 11, 27));
    });

    test('不存在的日期被拒绝', () {
      // DateTime 会把 2 月 31 日进位到 3 月，这种值不能当成合法日期。
      expect(AgendaEntry.parseDateKey('2026-02-31'), isNull);
      expect(AgendaEntry.parseDateKey('2026-13-01'), isNull);
      expect(AgendaEntry.parseDateKey('2026-1-1'), isNull);
      expect(AgendaEntry.parseDateKey(null), isNull);
    });

    test('时刻格式化', () {
      expect(AgendaEntry.formatMinute(0), '00:00');
      expect(AgendaEntry.formatMinute(8 * 60 + 5), '08:05');
      expect(AgendaEntry.formatMinute(24 * 60), '24:00');
    });

    test('日程时间标签', () {
      expect(_event().timeLabel, '14:00-15:00');
      expect(_event(end: null).timeLabel, '14:00');
      expect(_event(start: null, end: null).timeLabel, '全天');
      expect(_event(allDay: true).timeLabel, '全天');
    });

    test('结束时刻缺失时按开始后 60 分钟绘制', () {
      expect(_event(end: null).effectiveEndMinute, 15 * 60);
      // 结束不晚于开始时同样按 60 分钟补齐。
      expect(_event(start: 600, end: 600).effectiveEndMinute, 660);
    });

    test('isTimed：全天与无时刻的待办都不落时间轴', () {
      expect(_event().isTimed, isTrue);
      expect(_event(allDay: true).isTimed, isFalse);
      expect(_event(start: null, end: null).isTimed, isFalse);
      expect(
        AgendaEntry(
          id: 't',
          kind: AgendaEntryKind.todo,
          title: 'x',
          date: DateTime(2026, 11, 27),
          createdAt: DateTime(2026, 11, 20),
        ).isTimed,
        isFalse,
      );
    });
  });

  group('跨零点', () {
    test('结束时刻超过 24:00 表示次日', () {
      final entry = _event(start: 22 * 60 + 30, end: 24 * 60 + 60);
      expect(entry.crossesMidnight, isTrue);
      expect(entry.nextDayEndMinute, 60);
      expect(entry.timeLabel, '22:30-次日 01:00');
    });

    test('当天内结束不算跨零点', () {
      expect(_event().crossesMidnight, isFalse);
      expect(_event().nextDayEndMinute, isNull);
    });

    test('存档允许次日结束时刻', () {
      final json = {
        'id': 'a',
        'kind': 'event',
        'title': '熬夜自习',
        'date': '2026-11-27',
        'start': 22 * 60 + 30,
        'end': 24 * 60 + 90,
        'createdAt': DateTime(2026, 11, 26).millisecondsSinceEpoch,
      };
      final entry = AgendaEntry.fromJson(json);
      expect(entry, isNotNull);
      expect(entry!.endMinute, 24 * 60 + 90);
      expect(entry.timeLabel, '22:30-次日 01:30');
    });

    test('开始时刻仍然不能越过 23:59', () {
      final json = {
        'id': 'a',
        'kind': 'event',
        'title': 'x',
        'date': '2026-11-27',
        'start': 24 * 60,
        'createdAt': DateTime(2026, 11, 26).millisecondsSinceEpoch,
      };
      expect(AgendaEntry.fromJson(json)!.startMinute, isNull);
    });
  });

  group('排序', () {
    test('按日期、无时刻在前、时刻、创建时间', () {
      final entries = [
        AgendaEntry(
          id: 'late',
          kind: AgendaEntryKind.event,
          title: '晚',
          date: DateTime(2026, 11, 28),
          startMinute: 8 * 60,
          createdAt: DateTime(2026, 11, 20),
        ),
        AgendaEntry(
          id: 'allday',
          kind: AgendaEntryKind.event,
          title: '全天',
          date: DateTime(2026, 11, 27),
          allDay: true,
          createdAt: DateTime(2026, 11, 20),
        ),
        AgendaEntry(
          id: 'afternoon',
          kind: AgendaEntryKind.event,
          title: '下午',
          date: DateTime(2026, 11, 27),
          startMinute: 14 * 60,
          createdAt: DateTime(2026, 11, 20),
        ),
        AgendaEntry(
          id: 'undated',
          kind: AgendaEntryKind.todo,
          title: '未安排',
          createdAt: DateTime(2026, 11, 20),
        ),
      ]..sort(AgendaEntry.compareEntries);

      expect(
        entries.map((entry) => entry.id),
        ['allday', 'afternoon', 'late', 'undated'],
      );
    });
  });

  group('copyWith', () {
    test('清除日期与完成时间', () {
      final entry = AgendaEntry(
        id: 'a',
        kind: AgendaEntryKind.todo,
        title: 'x',
        date: DateTime(2026, 11, 27),
        done: true,
        createdAt: DateTime(2026, 11, 20),
        completedAt: DateTime(2026, 11, 21),
      );

      final cleared = entry.copyWith(
        clearDate: true,
        clearCompletedAt: true,
      );

      expect(cleared.date, isNull);
      expect(cleared.completedAt, isNull);
      expect(cleared.done, isTrue);
      // 原对象不被修改。
      expect(entry.date, isNotNull);
    });
  });
}
