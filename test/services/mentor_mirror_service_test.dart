import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/mentor_mirror_service.dart';

const _indexJson =
    '{"generatedAt":"2026-12-09T23:03:53.036000","colleges":[],"people":[]}';

/// 兜底首页。镜像站开了 SPA 兜底，不存在的路径返回的是它，状态码同样是 200。
const _spaFallback = '<!doctype html><html><body>首页</body></html>';

MentorMirrorService _service(
  Future<http.Response> Function(http.Request request) handler, {
  Duration timeout = const Duration(seconds: 20),
}) => MentorMirrorService(
  client: MockClient(handler),
  baseUrl: 'https://mirror.test',
  timeout: timeout,
);

http.Response _json(String body, {Map<String, String>? headers}) =>
    http.Response.bytes(
      utf8.encode(body),
      200,
      headers: {'content-type': 'application/json', ...?headers},
    );

void main() {
  group('fetchIndex', () {
    test('正常 JSON 取到数据，并带回 ETag', () async {
      final service = _service(
        (request) async => _json(_indexJson, headers: {'etag': '"abc"'}),
      );

      final payload = await service.fetchIndex();

      expect(payload.hasData, isTrue);
      expect(payload.notModified, isFalse);
      expect(payload.json!['generatedAt'], '2026-12-09T23:03:53.036000');
      expect(payload.etag, '"abc"');
    });

    test('请求地址是基址拼索引路径', () async {
      late Uri requested;
      final service = _service((request) async {
        requested = request.url;
        return _json(_indexJson);
      });

      await service.fetchIndex();

      expect(requested.toString(), 'https://mirror.test/data/index.json');
    });

    test('200 加 text/html 是 SPA 兜底，不算取到数据', () async {
      final service = _service(
        (request) async => http.Response.bytes(
          utf8.encode(_spaFallback),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      );

      final payload = await service.fetchIndex();

      expect(payload.hasData, isFalse);
      expect(payload.notModified, isFalse);
    });

    test('304 视为没有变化', () async {
      final service = _service((request) async => http.Response('', 304));

      final payload = await service.fetchIndex(etag: '"abc"');

      expect(payload.notModified, isTrue);
      expect(payload.hasData, isFalse);
    });

    test('条件请求会带 If-None-Match', () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return http.Response('', 304);
      });

      await service.fetchIndex(etag: '"abc"');

      expect(captured.headers['if-none-match'], '"abc"');
    });

    test('非 200 抛异常，消息里带状态码', () async {
      final service = _service(
        (request) async => http.Response('upstream error', 502),
      );

      await expectLater(
        service.fetchIndex(),
        throwsA(
          isA<MentorMirrorException>().having(
            (error) => error.message,
            'message',
            contains('502'),
          ),
        ),
      );
    });

    test('网络异常翻译成可展示的提示', () async {
      final service = _service(
        (request) async => throw const SocketExceptionStub(),
      );

      await expectLater(
        service.fetchIndex(),
        throwsA(
          isA<MentorMirrorException>().having(
            (error) => error.message,
            'message',
            startsWith('网络请求失败'),
          ),
        ),
      );
    });

    test('超时抛「请求超时」', () async {
      final service = _service((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return _json(_indexJson);
      }, timeout: const Duration(milliseconds: 10));

      await expectLater(
        service.fetchIndex(),
        throwsA(
          isA<MentorMirrorException>().having(
            (error) => error.message,
            'message',
            '请求超时，请检查网络后重试',
          ),
        ),
      );
    });
  });

  group('路径片段', () {
    test('非法学院编号不发请求', () async {
      var calls = 0;
      final service = _service((request) async {
        calls++;
        return _json(_indexJson);
      });

      final payload = await service.fetchRoster('../etc/passwd');

      expect(payload.hasData, isFalse);
      expect(calls, 0);
    });

    test('正常编号拼到名单路径上', () async {
      late Uri requested;
      final service = _service((request) async {
        requested = request.url;
        return _json('{"disciplines":[]}');
      });

      await service.fetchRoster('106');

      expect(requested.toString(), 'https://mirror.test/data/roster/106.json');
    });

    test('档案键拼到档案路径上', () async {
      late Uri requested;
      final service = _service((request) async {
        requested = request.url;
        return _json('{"sections":[]}');
      });

      await service.fetchProfile('52e539002e5221d3f3f2b09144a32dd6549cb16c');

      expect(
        requested.toString(),
        'https://mirror.test/data/profile/52e539002e5221d3f3f2b09144a32dd6549cb16c.json',
      );
    });
  });

  group('fetchPhoto', () {
    test('image 返回字节', () async {
      final bytes = [1, 2, 3, 4];
      final service = _service(
        (request) async => http.Response.bytes(
          bytes,
          200,
          headers: {'content-type': 'image/webp'},
        ),
      );

      expect(await service.fetchPhoto('abc'), bytes);
    });

    test('没有照片时返回的是首页兜底，按无照片处理', () async {
      final service = _service(
        (request) async => http.Response.bytes(
          utf8.encode(_spaFallback),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      );

      expect(await service.fetchPhoto('abc'), isNull);
    });

    test('非 200 返回 null，不抛异常', () async {
      final service = _service((request) async => http.Response('', 403));

      expect(await service.fetchPhoto('abc'), isNull);
    });
  });
}

/// 模拟底层网络异常：`http` 包会抛 `ClientException`，这里用自定义异常验证
/// 「任何异常都翻译成一句可展示的提示」。
class SocketExceptionStub implements Exception {
  const SocketExceptionStub();

  @override
  String toString() => '连接被拒绝';
}
