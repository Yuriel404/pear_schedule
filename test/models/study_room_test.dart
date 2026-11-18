import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/study_room.dart';

void main() {
  group('房态区间合并', () {
    test('同一预约人的连续占用段并成一段', () {
      const state = RoomDayState(
        room: StudyRoom(id: 6, name: '研讨室502-1'),
        day: 0,
        slots: [
          RoomSlot(code: '10:00', busy: true, holderId: '593353'),
          RoomSlot(code: '10:10', busy: true, holderId: '593353'),
          RoomSlot(code: '10:20', busy: false),
        ],
      );

      final spans = state.busySpans;
      expect(spans.length, 1);
      expect(spans.single.start, '10:00');
      expect(spans.single.end, '10:10');
      // 两段 × 10 分钟
      expect(spans.single.minutes, 20);
      // 界面上的精确文案：end 是最后一段的开始时刻，结束时间要再加 10 分钟。
      expect(spans.single.label, '10:00–10:20');
    });

    test('中间有空闲段时拆成两段', () {
      const state = RoomDayState(
        room: StudyRoom(id: 6, name: '研讨室502-1'),
        day: 0,
        slots: [
          RoomSlot(code: '10:00', busy: true, holderId: 'a'),
          RoomSlot(code: '10:10', busy: false),
          RoomSlot(code: '10:20', busy: true, holderId: 'b'),
        ],
      );

      final spans = state.busySpans;
      expect(spans.length, 2);
      expect(spans.first.holderId, 'a');
      expect(spans.last.holderId, 'b');
    });

    test('全空闲不产生区间', () {
      const state = RoomDayState(
        room: StudyRoom(id: 6, name: '研讨室502-1'),
        day: 0,
        slots: [
          RoomSlot(code: '10:00', busy: false),
          RoomSlot(code: '10:10', busy: false),
        ],
      );

      expect(state.busySpans, isEmpty);
      expect(state.isFreeAllDay, isTrue);
    });

    test('空闲区间也按连续段合并，供卡片写「空闲 10:20–10:40」', () {
      const state = RoomDayState(
        room: StudyRoom(id: 6, name: '研讨室502-1'),
        day: 0,
        slots: [
          RoomSlot(code: '10:00', busy: true, holderId: 'a'),
          RoomSlot(code: '10:10', busy: true, holderId: 'a'),
          RoomSlot(code: '10:20', busy: false),
          RoomSlot(code: '10:30', busy: false),
          RoomSlot(code: '10:40', busy: true, holderId: 'b'),
        ],
      );

      final free = state.freeSpans;
      expect(free, hasLength(1));
      expect(free.single.label, '10:20–10:40');
    });

    test('isFreeAt 只看该时段', () {
      const state = RoomDayState(
        room: StudyRoom(id: 6, name: '研讨室502-1'),
        day: 0,
        slots: [
          RoomSlot(code: '10:00', busy: true, holderId: 'a'),
          RoomSlot(code: '10:10', busy: false),
        ],
      );

      expect(state.isFreeAt('10:00'), isFalse);
      expect(state.isFreeAt('10:10'), isTrue);
      // 时间轴外的时刻按空闲处理（不该出现，但不能崩）
      expect(state.isFreeAt('23:00'), isFalse);
    });
  });

  group('房间与预约模型', () {
    test('组员数量上下限把申请人本身排除在外', () {
      const room = StudyRoom(
        id: 6,
        name: '研讨室502-1',
        minCount: 3,
        maxCount: 10,
      );
      expect(room.minMembers, 2);
      expect(room.maxMembers, 9);
    });

    test('state 非 0 的房间不可预约', () {
      expect(const StudyRoom(id: 1, name: '朗读空间', state: 0).bookable, isTrue);
      expect(const StudyRoom(id: 1, name: '朗读空间', state: 1).bookable, isFalse);
      expect(const StudyRoom(id: 2, name: '研讨室402-2', state: 2).bookable, isFalse);
    });

    test('房间 JSON 的字段是字符串，也要能解析', () {
      final room = StudyRoom.fromJson({
        'id': '6',
        'name': '研讨室502-1',
        'mincount': '3',
        'maxcount': '10',
        'state': '0',
        'tip': '',
      });
      expect(room.id, 6);
      expect(room.minCount, 3);
      expect(room.maxCount, 10);
    });

    test('订单状态决定能撤销还是能签退', () {
      const booked = StudyRoomOrder(
        id: '47278',
        roomName: '研讨室502-1',
        status: '已预约',
      );
      expect(booked.canCancel, isTrue);
      expect(booked.canCheckout, isFalse);

      const inUse = StudyRoomOrder(
        id: '47279',
        roomName: '研讨室502-1',
        status: '使用中',
      );
      expect(inUse.canCancel, isFalse);
      expect(inUse.canCheckout, isTrue);
    });
  });
}
