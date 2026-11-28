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

  test('创建分享码的请求体与服务端字段一致', () async {
    late Map<String, dynamic> received;
    final service = build(
      MockClient((request) async {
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
