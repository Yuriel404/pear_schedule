import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/share_payload.dart';
import 'package:njust_schedule/services/share_code_service.dart';

void main() {
  const baseUrl = 'https://share.example.com';

  ShareCodeService build(MockClient client) =>
      ShareCodeService(client: client, baseUrl: baseUrl);

  test('分享服务 API 请求自动携带账号中心 Bearer 令牌', () async {
    ShareServiceEndpoints.authEnabled = true;
    ShareServiceEndpoints.accessTokenProvider = () async => 'test-access-token';
    addTearDown(() {
      ShareServiceEndpoints.accessTokenProvider = null;
      ShareServiceEndpoints.authEnabled = false;
    });
    String? authorization;
    final service = build(
      MockClient((request) async {
        authorization = request.headers['Authorization'];
        return http.Response(
          jsonEncode({
            'error': {'code': 'login_required', 'message': '请先登录'},
          }),
          401,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await expectLater(
      service.fetch('a' * 32),
      throwsA(isA<ShareCodeException>()),
    );
    expect(authorization, 'Bearer test-access-token');
  });

  test('正式构建默认分享服务地址为 share.njust.store', () {
    expect(ShareServiceEndpoints.baseUrl, 'https://share.njust.store');
    expect(ShareServiceEndpoints.isConfigured, isTrue);
  });

  test('未配置服务地址时可用性为假，请求直接报错', () async {
    final service = ShareCodeService(
      baseUrl: '',
      client: MockClient((request) async => http.Response('{}', 200)),
    );
    expect(service.isAvailable, isFalse);
    await expectLater(
      service.fetch('0' * 32),
      throwsA(
        isA<ShareCodeException>().having(
          (error) => error.message,
          'message',
          contains('未配置'),
        ),
      ),
    );
  });

  test('创建分享码时直传不可用会回退到内联上传', () async {
    late Map<String, dynamic> received;
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/shares/upload-url') {
          return http.Response(
            jsonEncode({
              'error': {'code': 'direct_unavailable', 'message': '当前未启用 S3 直传'},
            }),
            400,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(request.url.toString(), '$baseUrl/api/v1/shares');
        received = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'code': 'a' * 32, 'expiresAt': 1795719000, 'ttlSeconds': 1800}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final created = await service.create(
      owner: '同学',
      payload: ShareSchedulePayload(
        owner: '同学',
        courses: const [
          ShareCourse(
            title: '电机学',
            teacher: '耿伟伟',
            location: 'II-405',
            dayIndex: 1,
            startSection: 1,
            sectionCount: 2,
            weeks: [1, 2],
          ),
        ],
      ),
    );

    expect(created.code, 'a' * 32);
    expect(created.ttlSeconds, 1800);
    expect(received.keys.toSet(), {'owner', 'payload'});
    final payload = received['payload'] as Map<String, dynamic>;
    expect(payload['v'], 1);
    expect(payload['app'], 'pear_schedule');
    expect(payload['owner'], '同学');
    expect(payload['source'], 'pear');
    final course = (payload['courses'] as List).single as Map<String, dynamic>;
    expect(course.keys.toSet(), {
      'title',
      'teacher',
      'location',
      'dayIndex',
      'startSection',
      'sectionCount',
      'weeks',
    });
  });

  test('创建分享码时正文直传对象存储', () async {
    final requested = <String>[];
    late String uploadedBody;
    final service = build(
      MockClient((request) async {
        requested.add('${request.method} ${request.url}');
        if (request.url.path == '/api/v1/shares/upload-url') {
          return http.Response(
            jsonEncode({
              'code': 'e' * 32,
              'uploadUrl': 'https://s3.example.com/base/content/shares/payloads/uploads/${'e' * 32}.json',
              'fields': {
                'key': 'base/content/shares/payloads/uploads/${'e' * 32}.json',
                'Content-Type': 'application/json',
                'policy': 'policy',
                'x-amz-signature': 'sig',
              },
              'expiresAt': 1795717900,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 's3.example.com') {
          expect(request.method, 'POST');
          expect(request.headers['content-type'], contains('multipart/form-data'));
          uploadedBody = utf8.decode(request.bodyBytes, allowMalformed: true);
          return http.Response('', 204);
        }
        expect(request.url.path, '/api/v1/shares/${'e' * 32}/complete');
        return http.Response(
          jsonEncode({'code': 'e' * 32, 'expiresAt': 1795719000, 'ttlSeconds': 1800}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final created = await service.create(
      owner: '同学',
      payload: ShareSchedulePayload(
        owner: '同学',
        courses: const [
          ShareCourse(
            title: '电机学',
            dayIndex: 1,
            startSection: 1,
            sectionCount: 2,
            weeks: [1],
          ),
        ],
      ),
    );

    expect(created.code, 'e' * 32);
    expect(uploadedBody, contains('"courses"'));
    expect(uploadedBody, contains('"title":"电机学"'));
    expect(uploadedBody, contains('name="policy"'));
    expect(requested.where((item) => item.contains('/api/v1/shares/') && !item.contains('upload-url')), hasLength(1));
  });

  test('读取分享码时可按 payloadUrl 直下正文', () async {
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/shares/${'b' * 32}') {
          return http.Response(
            jsonEncode({
              'code': 'b' * 32,
              'owner': '同学',
              'title': '2026 秋',
              'source': 'pear',
              'createdAt': 1795717000,
              'expiresAt': 1795718800,
              'views': 5,
              'payloadUrl': 'https://s3.example.com/payload.json?X-Amz-Signature=x',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(request.url.host, 's3.example.com');
        return http.Response(
          jsonEncode({
            'v': 1,
            'courses': [
              {
                'title': '人工智能基础',
                'dayIndex': 1,
                'startSection': 1,
                'sectionCount': 2,
                'weeks': [11, 12],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final fetched = await service.fetch('B' * 32);
    expect(fetched.views, 5);
    expect(fetched.payload.courses.single.title, '人工智能基础');
  });

  test('读取分享码时解析课表正文', () async {
    final service = build(
      MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/shares/${'b' * 32}');
        return http.Response(
          jsonEncode({
            'code': 'b' * 32,
            'owner': '同学',
            'title': '2026 秋',
            'source': 'pear',
            'createdAt': 1795717000,
            'expiresAt': 1795718800,
            'views': 3,
            'payload': {
              'v': 1,
              'courses': [
                {
                  'title': '人工智能基础',
                  'dayIndex': 1,
                  'startSection': 1,
                  'sectionCount': 2,
                  'weeks': [11, 12],
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final fetched = await service.fetch('B' * 32);
    expect(fetched.code, 'b' * 32);
    expect(fetched.owner, '同学');
    expect(fetched.payload.courses.single.title, '人工智能基础');
  });

  test('服务端错误按 code 与消息抛出', () async {
    final service = build(
      MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {'code': 'code_expired', 'message': '口令已失效，请让对方重新分享'},
          }),
          410,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await expectLater(
      service.importWakeup('c' * 32),
      throwsA(
        isA<ShareCodeException>()
            .having((error) => error.code, 'code', 'code_expired')
            .having((error) => error.message, 'message', '口令已失效，请让对方重新分享'),
      ),
    );
  });


  test('生成日历短链会带上开学日期与节次时间', () async {
    late Map<String, dynamic> received;
    final service = build(
      MockClient((request) async {
        if (request.url.path == '/api/v1/ics/upload-url') {
          return http.Response(
            jsonEncode({
              'error': {'code': 'direct_unavailable', 'message': '当前未启用 S3 直传'},
            }),
            400,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(request.url.toString(), '$baseUrl/api/v1/ics/shares');
        received = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'code': 'd' * 32,
            'url': '$baseUrl/s/${'d' * 32}.ics',
            'expiresAt': 1795719000,
            'ttlSeconds': 3600,
            'eventCount': 12,
            'bytes': 2048,
            'warnings': ['「体育」第 9 节没有时间信息，已跳过'],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final link = await service.createIcs(
      owner: '同学',
      payload: ShareSchedulePayload(
        owner: '同学',
        semesterStart: '2026-08-31',
        sectionTimes: const [
          ShareSectionTime(section: 1, start: '08:00', end: '08:45'),
        ],
        courses: const [
          ShareCourse(
            title: '电机学',
            dayIndex: 1,
            startSection: 1,
            sectionCount: 2,
            weeks: [1],
          ),
        ],
      ),
    );

    expect(link.url, '$baseUrl/s/${'d' * 32}.ics');
    expect(link.eventCount, 12);
    expect(link.ttlSeconds, 3600);
    expect(link.warnings.single, contains('已跳过'));

    final payload = received['payload'] as Map<String, dynamic>;
    expect(payload['semesterStart'], '2026-08-31');
    final section = (payload['sectionTimes'] as List).single as Map<String, dynamic>;
    expect(section['section'], 1);
    expect(section['start'], '08:00');
    expect(section['end'], '08:45');
  });

  test('生成日历短链时客户端本地渲染并直传对象存储', () async {
    late String uploaded;
    final requested = <String>[];
    final service = build(
      MockClient((request) async {
        requested.add('${request.method} ${request.url}');
        if (request.url.path == '/api/v1/ics/upload-url') {
          return http.Response(
            jsonEncode({
              'code': 'f' * 32,
              'uploadUrl': 'https://s3.example.com/base/ics/uploads/${'f' * 32}.ics',
              'fields': {
                'key': 'base/ics/uploads/${'f' * 32}.ics',
                'Content-Type': 'text/calendar; charset=utf-8',
                'policy': 'policy',
                'x-amz-signature': 'sig',
              },
              'expiresAt': 1795717900,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 's3.example.com') {
          expect(request.method, 'POST');
          uploaded = utf8.decode(request.bodyBytes, allowMalformed: true);
          return http.Response('', 204);
        }
        expect(request.url.path, '/api/v1/ics/${'f' * 32}/complete');
        return http.Response(
          jsonEncode({
            'code': 'f' * 32,
            'url': 'https://s3.example.com/base/ics/${'f' * 32}.ics?X-Amz-Signature=y',
            'expiresAt': 1795719000,
            'ttlSeconds': 3600,
            'eventCount': 1,
            'bytes': uploaded.length,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final link = await service.createIcs(
      owner: '同学',
      payload: ShareSchedulePayload(
        owner: '同学',
        title: '直传日历',
        semesterStart: '2026-08-31',
        sectionTimes: const [
          ShareSectionTime(section: 1, start: '08:00', end: '08:45'),
          ShareSectionTime(section: 2, start: '09:00', end: '09:45'),
        ],
        courses: const [
          ShareCourse(
            title: '电机学',
            dayIndex: 0,
            startSection: 1,
            sectionCount: 2,
            weeks: [1],
          ),
        ],
      ),
    );

    expect(uploaded, contains('BEGIN:VCALENDAR\r\n'));
    expect(uploaded, contains('X-WR-CALNAME:直传日历'));
    expect(uploaded, contains('DTSTART:20260831T000000Z'));
    expect(uploaded, contains('DTEND:20260831T014500Z'));
    expect(uploaded, contains('UID:${'f' * 32}-1@share.example.com'));
    expect(link.code, 'f' * 32);
    expect(link.eventCount, 1);
    expect(requested.any((item) => item.contains('/api/v1/ics/shares')), isFalse);
  });

  test('服务端拒绝生成时把消息原样抛出', () async {
    final service = build(
      MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {'code': 'missing_semester_start', 'message': '缺少开学日期，无法生成日历'},
          }),
          400,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await expectLater(
      service.createIcs(
        payload: ShareSchedulePayload(
          courses: const [
            ShareCourse(
              title: '电机学',
              dayIndex: 1,
              startSection: 1,
              sectionCount: 2,
              weeks: [1],
            ),
          ],
        ),
      ),
      throwsA(
        isA<ShareCodeException>()
            .having((error) => error.code, 'code', 'missing_semester_start')
            .having((error) => error.message, 'message', contains('开学日期')),
      ),
    );
  });

  test('非 32 位十六进制的口令在本地就被拒绝', () async {
    final service = build(
      MockClient((request) async {
        fail('不应该发出请求');
      }),
    );
    await expectLater(
      service.importWakeup('不是口令'),
      throwsA(isA<ShareCodeException>()),
    );
    await expectLater(
      service.fetch('xyz'),
      throwsA(isA<ShareCodeException>()),
    );
  });
}
