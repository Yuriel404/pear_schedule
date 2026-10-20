import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/remote_content_service.dart';

/// 用真实 UTF-8 字节构造响应，避免 http.Response 默认的 latin1 编码干扰中文。
http.Response jsonResponse(Object? payload, {int status = 200}) {
  return http.Response.bytes(utf8.encode(jsonEncode(payload)), status);
}

void main() {
  group('更新信息拉取', () {
    test('正常返回时解析出字段', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async =>
              jsonResponse({'version': '1.1.6', 'notes': '修复课表解析'}),
        ),
      );
      final update = await service.fetchUpdate();
      expect(update, isNotNull);
      expect(update!.version, '1.1.6');
      expect(update.notes, '修复课表解析');
    });

    test('请求的是 package_info.json', () async {
      late Uri requested;
      final service = RemoteContentService(
        client: MockClient((request) async {
          requested = request.url;
          return jsonResponse({'version': '1.0'});
        }),
      );
      await service.fetchUpdate();
      expect(requested.path, endsWith('package_info.json'));
    });

    test('非 200 → null，不抛异常', () async {
      for (final status in [301, 404, 500, 502]) {
        final service = RemoteContentService(
          client: MockClient((request) async => http.Response('nope', status)),
        );
        expect(await service.fetchUpdate(), isNull, reason: 'HTTP $status');
      }
    });

    test('响应为空 → null', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => http.Response.bytes(const [], 200),
        ),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('返回 HTML（网关插页 / 被劫持）→ null', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async =>
              http.Response('<html><body>502</body></html>', 200),
        ),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('JSON 结构不对（不是对象）→ null', () async {
      final service = RemoteContentService(
        client: MockClient((request) async => jsonResponse(['1.1.6'])),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('网络异常 → null，不上抛', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => throw http.ClientException('boom'),
        ),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('超时 → null，不上抛', () async {
      final service = RemoteContentService(
        client: MockClient((request) async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return jsonResponse({'version': '1.1.6'});
        }),
        timeout: const Duration(milliseconds: 20),
      );
      expect(await service.fetchUpdate(), isNull);
    });
  });

  group('公告拉取', () {
    test('正常返回时解析出列表', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => jsonResponse({
            'items': [
              {'id': 'n-1', 'title': '选课提醒', 'body': '明天开始选课'},
            ],
          }),
        ),
      );
      final notices = await service.fetchNotices();
      expect(notices, hasLength(1));
      expect(notices.single.title, '选课提醒');
    });

    test('请求的是 notice.json', () async {
      late Uri requested;
      final service = RemoteContentService(
        client: MockClient((request) async {
          requested = request.url;
          return jsonResponse({'items': <Object?>[]});
        }),
      );
      await service.fetchNotices();
      expect(requested.path, endsWith('notice.json'));
    });

    test('各类失败一律返回空列表', () async {
      final failures = <RemoteContentService>[
        RemoteContentService(
          client: MockClient((request) async => http.Response('nope', 404)),
        ),
        RemoteContentService(
          client: MockClient(
            (request) async => http.Response.bytes(const [], 200),
          ),
        ),
        RemoteContentService(
          client: MockClient((request) async => http.Response('not json', 200)),
        ),
        RemoteContentService(
          client: MockClient(
            (request) async => throw http.ClientException('boom'),
          ),
        ),
        RemoteContentService(
          client: MockClient((request) async => jsonResponse({'items': 'x'})),
        ),
      ];
      for (final service in failures) {
        expect(await service.fetchNotices(), isEmpty);
      }
    });
  });

  group('两个接口互相独立', () {
    test('更新接口挂了不影响公告接口', () async {
      final service = RemoteContentService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('package_info.json')) {
            return http.Response('nope', 500);
          }
          return jsonResponse({
            'items': [
              {'title': '公告照常'},
            ],
          });
        }),
      );
      expect(await service.fetchUpdate(), isNull);
      expect((await service.fetchNotices()).single.title, '公告照常');
    });
  });
}
