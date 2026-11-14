import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/course_outline_service.dart';

http.Response _jsonResponse(Object? payload, {int status = 200}) {
  return http.Response.bytes(utf8.encode(jsonEncode(payload)), status);
}

void main() {
  group('课程大纲服务', () {
    test('按编号读取并缓存单课数据，请求带产品 UA', () async {
      var requests = 0;
      late http.Request captured;
      final service = CourseOutlineService(
        baseUrl: 'https://outline.test',
        client: MockClient((request) async {
          requests += 1;
          captured = request;
          return _jsonResponse({
            'code': '10063001',
            'name': '数据结构',
            'outline': {'teacher': '苏智勇'},
          });
        }),
      );

      final first = await service.fetch('10063001');
      final second = await service.fetch('10063001');

      expect(requests, 1);
      expect(identical(first, second), isTrue);
      expect(
        captured.url.toString(),
        'https://outline.test/json/10063001.json',
      );
      expect(captured.headers['User-Agent'], isNotEmpty);
    });

    test('404 返回可读错误，失败后允许重试', () async {
      var requests = 0;
      final service = CourseOutlineService(
        client: MockClient((request) async {
          requests += 1;
          return http.Response('not found', 404);
        }),
      );

      await expectLater(
        service.fetch('missing'),
        throwsA(
          isA<CourseOutlineException>().having(
            (error) => error.message,
            'message',
            contains('没有找到课程编号'),
          ),
        ),
      );
      await expectLater(
        service.fetch('missing'),
        throwsA(isA<CourseOutlineException>()),
      );
      expect(requests, 2);
    });

    test('坏 JSON 返回用户可读错误', () async {
      final service = CourseOutlineService(
        client: MockClient(
          (request) async => http.Response('<html>oops</html>', 200),
        ),
      );

      await expectLater(
        service.fetch('10063001'),
        throwsA(
          isA<CourseOutlineException>().having(
            (error) => error.message,
            'message',
            contains('格式异常'),
          ),
        ),
      );
    });

    test('课程名唯一时可从目录反查编号，同名多编号时不猜', () async {
      final service = CourseOutlineService(
        baseUrl: 'https://outline.test',
        client: MockClient((request) async {
          expect(request.url.toString(), 'https://outline.test/index.json');
          return _jsonResponse([
            {'code': 'A001', 'name': '数据结构'},
            {'code': 'B001', 'name': '大学英语'},
            {'code': 'B002', 'name': '大学英语'},
          ]);
        }),
      );

      expect(await service.codeForName(' 数据结构 '), 'A001');
      expect(await service.codeForName('大学英语'), isNull);
      expect(await service.codeForName('不存在'), isNull);
    });
  });
}
