import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/room.dart';
import 'package:njust_schedule/models/schedule_snapshot.dart';

Map<String, Object?> memberJson({
  required String id,
  required String nickname,
  bool owner = false,
}) {
  return {
    'id': id,
    'nickname': nickname,
    'joinedAt': 1795717000,
    'updatedAt': 1795717000,
    'owner': owner,
    'snapshot': {
      'n': nickname,
      'a': 1795717000,
      'c': [
        {'t': '电机学', 'd': 1, 's': 0, 'c': 2, 'w': [1, 2, 3]},
      ],
    },
  };
}

void main() {
  group('RoomInfo', () {
    test('解析成员与课表快照', () {
      final room = RoomInfo.fromJson({
        'code': '123456',
        'createdAt': 1795717000,
        'expiresAt': 1795760200,
        'ownerId': 'a',
        'members': [
          memberJson(id: 'a', nickname: '我', owner: true),
          memberJson(id: 'b', nickname: '同学'),
        ],
      });

      expect(room, isNotNull);
      expect(room!.code, '123456');
      expect(room.members.length, 2);
      expect(room.members.first.isOwner, isTrue);
      expect(room.members.last.nickname, '同学');
      final course = room.members.last.snapshot.courses.single;
      expect(course.title, '电机学');
      expect(course.dayIndex, 1);
      expect(course.weeks, [1, 2, 3]);
    });

    test('跳过快照损坏的成员，而不是整页失败', () {
      final room = RoomInfo.fromJson({
        'code': '123456',
        'expiresAt': 0,
        'ownerId': 'a',
        'members': [
          memberJson(id: 'a', nickname: '我', owner: true),
          {'id': 'bad', 'nickname': '坏数据', 'snapshot': {'c': 'not-a-list'}},
        ],
      });

      expect(room, isNotNull);
      expect(room!.members.length, 1);
      expect(room.members.single.nickname, '我');
    });

    test('缺少房间号时返回 null', () {
      expect(RoomInfo.fromJson({'members': []}), isNull);
    });
  });

  group('RoomSession', () {
    test('JSON 往返', () {
      const session = RoomSession(
        code: '123456',
        memberId: 'abc',
        token: 'secret',
        nickname: '我',
        expiresAt: 1795760200,
      );
      final restored = RoomSession.fromJson(session.toJson());
      expect(restored, isNotNull);
      expect(restored!.code, '123456');
      expect(restored.memberId, 'abc');
      expect(restored.token, 'secret');
      expect(restored.nickname, '我');
    });

    test('缺少凭证时返回 null', () {
      expect(RoomSession.fromJson({'code': '123456'}), isNull);
    });

    test('过期判定按秒比较', () {
      final past = RoomSession(
        code: '1',
        memberId: '2',
        token: '3',
        nickname: '',
        expiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 10,
      );
      expect(past.isExpired, isTrue);
      final future = RoomSession(
        code: '1',
        memberId: '2',
        token: '3',
        nickname: '',
        expiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
      );
      expect(future.isExpired, isFalse);
    });
  });

  group('ScheduleSnapshot.fromJsonObject', () {
    test('与文本码解析共用同一套规则', () {
      final snapshot = ScheduleSnapshot.fromJsonObject({
        'n': '我',
        'a': 1795717000,
        'c': [
          {'t': '人工智能基础', 'd': 1, 's': 0, 'c': 2, 'w': [11, 12]},
        ],
      });
      expect(snapshot, isNotNull);
      expect(snapshot!.displayOwner, '我');
      expect(snapshot.courses.single.title, '人工智能基础');
    });

    test('课程列表为空时返回 null', () {
      expect(ScheduleSnapshot.fromJsonObject({'c': []}), isNull);
    });
  });
}
