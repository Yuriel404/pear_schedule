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
  String code = '12345678',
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

http.Response directUnavailable() => http.Response(
  jsonEncode({
    'error': {'code': 'direct_unavailable', 'message': '当前未启用 S3 直传'},
  }),
  400,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

RoomService build(MockClient client) => RoomService(
  api: ShareApiClient(client: client, baseUrl: baseUrl),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('创建房间会提交昵称与快照，并返回会话', () async {
    late Map<String, dynamic> body;
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/rooms/upload-url') {
          return directUnavailable();
        }
        expect(request.method, 'POST');
        expect(request.url.toString(), '$baseUrl/api/v1/rooms');
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'code': '12345678',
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
      pin: '1234',
      ttlMinutes: 0,
    );

    expect(session.code, '12345678');
    expect(session.token, 'tok');
    expect(session.memberId, 'me');
    expect(session.pin, '1234');
    expect(body['nickname'], '我');
    expect(body['password'], '1234');
    expect(body['ttlMinutes'], 0);
    final snapshot = body['snapshot'] as Map<String, dynamic>;
    expect(snapshot['c'], isA<List>());
  });

  test('请求携带同一进程内稳定的匿名客户端标识', () async {
    final ids = <String>[];
    final service = build(
      MockClient((request) async {
        ids.add(request.headers['X-Client-Id'] ?? '');
        return http.Response(
          jsonEncode(roomJson()),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await service.fetch('12345678');
    await service.fetch('12345678');

    expect(ids, hasLength(2));
    expect(ids.first, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(ids.last, ids.first);
  });

  test('创建房间时快照直传对象存储', () async {
    late String uploadedBody;
    late Map<String, dynamic> body;
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/rooms/upload-url') {
          return http.Response(
            jsonEncode({
              'uploadId': 'f' * 32,
              'uploadUrl':
                  'https://s3.example.com/snapshots/uploads/${'f' * 32}.json',
              'fields': {
                'key': 'base/content/rooms/snapshots/uploads/${'f' * 32}.json',
                'Content-Type': 'application/json',
                'policy': 'policy',
                'x-amz-signature': 'sig',
              },
              'expiresAt': 1795760000,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 's3.example.com') {
          expect(request.method, 'POST');
          uploadedBody = utf8.decode(request.bodyBytes, allowMalformed: true);
          return http.Response('', 204);
        }
        expect(request.url.path, '/api/v1/rooms');
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'code': '12345678',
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
      pin: '1234',
    );
    expect(session.code, '12345678');
    expect(body['snapshotUploadId'], 'f' * 32);
    expect(body.containsKey('snapshot'), isFalse);
    expect(uploadedBody, contains('"t":"电机学"'));
  });

  test('创建房间遇到永久房间上限时不重复回退到内联上传', () async {
    var createPosts = 0;
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/rooms/upload-url') {
          return http.Response(
            jsonEncode({
              'uploadId': 'f' * 32,
              'uploadUrl':
                  'https://s3.example.com/snapshots/uploads/${'f' * 32}.json',
              'fields': {
                'key': 'base/content/rooms/snapshots/uploads/${'f' * 32}.json',
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 's3.example.com') {
          return http.Response('', 204);
        }
        expect(request.url.path, '/api/v1/rooms');
        createPosts++;
        return http.Response(
          jsonEncode({
            'error': {'code': 'permanent_limit', 'message': '永久房间数量已达上限'},
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await expectLater(
      service.create(
        nickname: '我',
        snapshot: snapshotOf('电机学'),
        pin: '1234',
        ttlMinutes: 0,
      ),
      throwsA(
        isA<ShareCodeException>()
            .having((error) => error.code, 'code', 'permanent_limit')
            .having((error) => error.message, 'message', contains('上限')),
      ),
    );
    expect(createPosts, 1);
  });

  test('读取房间时从 snapshotUrl 直下成员快照', () async {
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/rooms/12345678') {
          return http.Response(
            jsonEncode({
              'code': '12345678',
              'createdAt': 1795717000,
              'expiresAt': 1795760200,
              'ownerId': 'me',
              'members': [
                {
                  'id': 'me',
                  'nickname': '我',
                  'owner': true,
                  'snapshotUrl':
                      'https://s3.example.com/snapshots/me.json?X-Amz-Signature=x',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(request.url.host, 's3.example.com');
        return http.Response(
          jsonEncode(snapshotOf('离散数学').toJson()),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final room = await service.fetch('12345678', memberId: 'me', token: 'tok');
    expect(room.members.single.snapshot.courses.single.title, '离散数学');
  });

  test('房间号必须是 8 位数字才能加入', () async {
    final service = build(
      MockClient((request) async {
        fail('非法房间号不应该发出请求');
      }),
    );
    await expectLater(
      service.join(
        code: '123',
        nickname: '我',
        snapshot: snapshotOf('电机学'),
        pin: '1234',
      ),
      throwsA(
        isA<ShareCodeException>().having(
          (error) => error.message,
          'message',
          contains('8 位数字'),
        ),
      ),
    );
  });

  test('加入房间解析成员列表', () async {
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/rooms/upload-url') {
          return directUnavailable();
        }
        expect(request.url.path, '/api/v1/rooms/12345678/members');
        return http.Response(
          jsonEncode({
            'code': '12345678',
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
      code: '12345678',
      nickname: '同学',
      snapshot: snapshotOf('人工智能基础'),
      pin: '1234',
    );
    expect(session.memberId, 'b');
    expect(session.pin, '1234');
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
      service.fetch('12345678'),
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
        expect(request.url.path, '/api/v1/rooms/12345678/members/me');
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
        code: '12345678',
        memberId: 'me',
        token: 'tok',
        nickname: '我',
        expiresAt: 1795760200,
      ),
    );
    expect(body['token'], 'tok');
    expect(body['actor'], 'me');
  });

  test('多房间会话、缓存与激活房间能落盘并读回', () async {
    final service = build(
      MockClient((request) async => http.Response('{}', 500)),
    );
    const first = RoomSession(
      code: '12345678',
      memberId: 'me',
      token: 'tok',
      nickname: '我',
      expiresAt: 1795760200,
      pin: '7315',
    );
    const second = RoomSession(
      code: '87654321',
      memberId: 'other',
      token: 'tok2',
      nickname: '我',
      expiresAt: 0,
      pin: '1357',
    );
    final firstRoom = RoomInfo.fromJson(roomJson())!;
    final secondRoom = RoomInfo.fromJson(
      roomJson(
        code: '87654321',
        members: [
          {
            'id': 'other',
            'nickname': '我',
            'owner': true,
            'snapshot': snapshotOf('离散数学').toJson(),
          },
        ],
      ),
    )!;
    await service.saveRooms(
      RoomCollection(
        sessions: const [first, second],
        rooms: {first.code: firstRoom, second.code: secondRoom},
        activeCode: second.code,
      ),
    );

    final restored = await service.loadRooms();
    expect(restored.sessions, hasLength(2));
    expect(restored.sessions.first.pin, '7315');
    expect(restored.sessions.last.expiresAt, 0);
    expect(restored.activeCode, '87654321');
    expect(
      restored.rooms['12345678']?.members.single.snapshot.courses.single.title,
      '电机学',
    );
    expect(
      restored.rooms['87654321']?.members.single.snapshot.courses.single.title,
      '离散数学',
    );
  });

  test('旧版单房间存档会自动迁入房间集合', () async {
    const session = RoomSession(
      code: '12345678',
      memberId: 'me',
      token: 'tok',
      nickname: '我',
      expiresAt: 1795760200,
      pin: '7315',
    );
    SharedPreferences.setMockInitialValues({
      RoomService.sessionStorageKey: jsonEncode(session.toJson()),
      RoomService.cacheStorageKey: jsonEncode(roomJson()),
    });
    final service = build(
      MockClient((request) async => http.Response('{}', 500)),
    );

    final loaded = await service.loadRooms();
    expect(loaded.sessions.single.code, '12345678');
    expect(loaded.activeCode, '12345678');
    expect(loaded.rooms['12345678']?.members.single.nickname, '我');

    await service.saveRooms(loaded);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(RoomService.collectionStorageKey), isNotNull);
    expect(prefs.getString(RoomService.sessionStorageKey), isNull);
    expect(prefs.getString(RoomService.cacheStorageKey), isNull);
  });

  test('房间集合按学号分档，换号不会沿用上一个账号的房间', () async {
    var current = '20260001';
    final first = RoomService(
      api: ShareApiClient(
        client: MockClient((request) async => http.Response('{}', 500)),
        baseUrl: baseUrl,
      ),
      accountKeyProvider: () => current,
    );
    const session = RoomSession(
      code: '12345678',
      memberId: 'me-a',
      token: 'tok-a',
      nickname: '甲',
      expiresAt: 1795760200,
      pin: '7315',
    );
    await first.saveRooms(
      RoomCollection(
        sessions: const [session],
        rooms: {'12345678': RoomInfo.fromJson(roomJson())!},
        activeCode: '12345678',
      ),
    );

    current = '20260002';
    final otherAccount = await first.loadRooms();
    expect(otherAccount.sessions, isEmpty);
    expect(otherAccount.rooms, isEmpty);
    await first.saveRooms(
      const RoomCollection(
        sessions: [
          RoomSession(
            code: '87654321',
            memberId: 'me-b',
            token: 'tok-b',
            nickname: '乙',
            expiresAt: 1795760200,
            pin: '1357',
          ),
        ],
        activeCode: '87654321',
      ),
    );

    current = '20260001';
    final restored = await first.loadRooms();
    expect(restored.sessions.single.memberId, 'me-a');
    expect(restored.sessions.single.code, '12345678');
    expect(restored.activeCode, '12345678');
    expect(restored.rooms['12345678']?.code, '12345678');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(RoomService.collectionStorageKey), isNull);
  });
}
