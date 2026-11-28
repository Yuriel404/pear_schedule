import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/room.dart';
import 'package:njust_schedule/models/schedule_snapshot.dart';
import 'package:njust_schedule/services/room_service.dart';
import 'package:njust_schedule/services/share_api_client.dart';
import 'package:njust_schedule/services/share_service_base.dart';
import 'package:shared_preferences/shared_preferences.dart';

const baseUrl = 'https://share.example.com';

ScheduleSnapshot snapshotOf(String title) => ScheduleSnapshot(
  owner: '我',
  createdAt: 1795717000,
  courses: [
    SnapshotCourse(
      title: title,
      dayIndex: 1,
      startSection: 0,
      sectionCount: 2,
      weeks: const [1, 2],
    ),
  ],
);

Map<String, Object?> roomJson({
  String code = '123456',
  List<Map<String, Object?>>? members,
}) {
  return {
    'code': code,
    'createdAt': 1795717000,
    'expiresAt': 1795760200,
    'ownerId': 'me',
    'members':
        members ??
        [
          {
            'id': 'me',
            'nickname': '我',
            'owner': true,
            'snapshot': snapshotOf('电机学').toJson(),
          },
        ],
  };
}

RoomService build(MockClient client) =>
    RoomService(api: ShareApiClient(client: client, baseUrl: baseUrl));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('创建房间会提交昵称与快照，并返回会话', () async {
    late Map<String, dynamic> body;
    final service = build(
      MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.toString(), '$baseUrl/api/v1/rooms');
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'code': '123456',
            'memberId': 'me',
            'token': 'tok',
            'expiresAt': 1795760200,
            'room': roomJson(),
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final session = await service.create(
      nickname: '我',
      snapshot: snapshotOf('电机学'),
    );

    expect(session.code, '123456');
    expect(session.token, 'tok');
    expect(session.memberId, 'me');
    expect(body['nickname'], '我');
    final snapshot = body['snapshot'] as Map<String, dynamic>;
    expect(snapshot['c'], isA<List>());
  });

  test('房间号必须是 6 位数字才能加入', () async {
    final service = build(
      MockClient((request) async {
        fail('非法房间号不应该发出请求');
      }),
    );
    await expectLater(
      service.join(code: '123', nickname: '我', snapshot: snapshotOf('电机学')),
      throwsA(
        isA<ShareCodeException>().having(
          (error) => error.message,
          'message',
          contains('6 位数字'),
        ),
      ),
    );
  });

  test('加入房间解析成员列表', () async {
    final service = build(
      MockClient((request) async {
        expect(request.url.path, '/api/v1/rooms/123456/members');
        return http.Response(
          jsonEncode({
            'code': '123456',
            'memberId': 'b',
            'token': 'tok2',
            'expiresAt': 1795760200,
            'room': roomJson(
              members: [
                {
                  'id': 'me',
                  'nickname': '我',
                  'owner': true,
                  'snapshot': snapshotOf('电机学').toJson(),
                },
                {
                  'id': 'b',
                  'nickname': '同学',
                  'owner': false,
                  'snapshot': snapshotOf('人工智能基础').toJson(),
                },
              ],
            ),
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final session = await service.join(
      code: '123456',
      nickname: '同学',
      snapshot: snapshotOf('人工智能基础'),
    );
    expect(session.memberId, 'b');
  });

  test('刷新房间失败时抛出服务端消息与错误码', () async {
    final service = build(
      MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {'code': 'room_not_found', 'message': '房间不存在或已过期'},
          }),
          404,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await expectLater(
      service.fetch('123456'),
      throwsA(
        isA<ShareCodeException>()
            .having((error) => error.code, 'code', 'room_not_found')
            .having((error) => error.message, 'message', '房间不存在或已过期'),
      ),
    );
  });

  test('退出房间提交令牌与操作者', () async {
    late Map<String, dynamic> body;
    final service = build(
      MockClient((request) async {
        expect(request.method, 'DELETE');
        expect(request.url.path, '/api/v1/rooms/123456/members/me');
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await service.leave(
      const RoomSession(
        code: '123456',
        memberId: 'me',
        token: 'tok',
        nickname: '我',
        expiresAt: 1795760200,
      ),
    );
    expect(body['token'], 'tok');
    expect(body['actor'], 'me');
  });

  test('会话与房间缓存能落盘并读回', () async {
    final service = build(
      MockClient((request) async => http.Response('{}', 500)),
    );
    const session = RoomSession(
      code: '123456',
      memberId: 'me',
      token: 'tok',
      nickname: '我',
      expiresAt: 1795760200,
    );
    await service.saveSession(session);
    final restored = await service.loadSession();
    expect(restored?.token, 'tok');

    final room = RoomInfo.fromJson(roomJson());
    await service.saveCachedRoom(room);
    final cached = await service.loadCachedRoom();
    expect(cached?.code, '123456');
    expect(cached?.members.single.snapshot.courses.single.title, '电机学');
  });
}
