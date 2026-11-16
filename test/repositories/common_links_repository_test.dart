import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/common_links.dart';
import 'package:njust_schedule/repositories/common_links_repository.dart';
import 'package:njust_schedule/services/remote_content_service.dart';

http.Response jsonResponse(Object? payload) =>
    http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);

Map<String, Object?> catalogPayload(String title) => {
  'version': 1,
  'groups': [
    {
      'title': title,
      'icon': 'link',
      'links': [
        {'title': '自定义链接', 'url': 'https://custom.example.com'},
      ],
    },
  ],
};

void main() {
  group('CommonLinksRepository', () {
    test('拉取成功返回云端表', () async {
      final remote = RemoteContentService(
        client: MockClient((request) async => jsonResponse(catalogPayload('云端组'))),
      );
      final repo = CommonLinksRepository(remote);

      final catalog = await repo.load();
      expect(catalog.groups.single.title, '云端组');
    });

    test('拉取失败回落到内置表', () async {
      final remote = RemoteContentService(
        client: MockClient((request) async => http.Response('nope', 404)),
      );
      final repo = CommonLinksRepository(remote);

      final catalog = await repo.load();
      expect(identical(catalog, CommonLinksCatalog.builtIn), isTrue);
    });

    test('响应非 JSON 时回落到内置表', () async {
      final remote = RemoteContentService(
        client: MockClient((request) async => http.Response('<html/>', 200)),
      );
      final repo = CommonLinksRepository(remote);

      final catalog = await repo.load();
      expect(identical(catalog, CommonLinksCatalog.builtIn), isTrue);
    });

    test('缓存窗口内复用结果，不再发第二次请求', () async {
      var calls = 0;
      final remote = RemoteContentService(
        client: MockClient((request) async {
          calls++;
          return jsonResponse(catalogPayload('云端组'));
        }),
      );
      final repo = CommonLinksRepository(remote);

      await repo.load();
      await repo.load();
      expect(calls, 1);
    });

    test('force 强制重新拉取', () async {
      var calls = 0;
      final remote = RemoteContentService(
        client: MockClient((request) async {
          calls++;
          return jsonResponse(catalogPayload('第 $calls 版'));
        }),
      );
      final repo = CommonLinksRepository(remote);

      expect((await repo.load()).groups.single.title, '第 1 版');
      expect((await repo.load(force: true)).groups.single.title, '第 2 版');
      expect(calls, 2);
    });

    test('并发请求共享同一发', () async {
      var calls = 0;
      final remote = RemoteContentService(
        client: MockClient((request) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return jsonResponse(catalogPayload('云端组'));
        }),
      );
      final repo = CommonLinksRepository(remote);

      final results = await Future.wait([repo.load(), repo.load(), repo.load()]);
      expect(calls, 1);
      expect(results.map((c) => c.groups.single.title), everyElement('云端组'));
    });
  });
}
