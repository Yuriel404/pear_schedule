import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/app_credits.dart';
import 'package:njust_schedule/repositories/credits_repository.dart';
import 'package:njust_schedule/services/remote_content_service.dart';

http.Response jsonResponse(Object? payload) =>
    http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);

Map<String, Object?> creditsPayload(String name) => {
  'version': 1,
  'sections': [
    {
      'title': '技术支持',
      'members': [
        {'name': name},
      ],
    },
  ],
};

void main() {
  group('CreditsRepository', () {
    test('拉取成功返回云端名单', () async {
      final remote = RemoteContentService(
        client: MockClient((request) async => jsonResponse(creditsPayload('云端的人'))),
      );
      final repo = CreditsRepository(remote);

      final catalog = await repo.load();
      expect(catalog.sections.single.members.single.name, '云端的人');
      expect(identical(repo.cached, catalog), isTrue);
    });

    test('拉取失败回落到内置名单', () async {
      final remote = RemoteContentService(
        client: MockClient((request) async => http.Response('nope', 404)),
      );
      final repo = CreditsRepository(remote);

      final catalog = await repo.load();
      expect(identical(catalog, AppCreditsCatalog.builtIn), isTrue);
    });

    test('响应非 JSON 时回落到内置名单', () async {
      final remote = RemoteContentService(
        client: MockClient((request) async => http.Response('<html/>', 200)),
      );
      final repo = CreditsRepository(remote);

      final catalog = await repo.load();
      expect(identical(catalog, AppCreditsCatalog.builtIn), isTrue);
    });

    test('缓存窗口内复用结果，不再发第二次请求', () async {
      var calls = 0;
      final remote = RemoteContentService(
        client: MockClient((request) async {
          calls++;
          return jsonResponse(creditsPayload('云端的人'));
        }),
      );
      final repo = CreditsRepository(remote);

      await repo.load();
      await repo.load();
      expect(calls, 1);
    });

    test('force 强制重新拉取', () async {
      var calls = 0;
      final remote = RemoteContentService(
        client: MockClient((request) async {
          calls++;
          return jsonResponse(creditsPayload('第 $calls 版'));
        }),
      );
      final repo = CreditsRepository(remote);

      expect((await repo.load()).sections.single.members.single.name, '第 1 版');
      expect(
        (await repo.load(force: true)).sections.single.members.single.name,
        '第 2 版',
      );
      expect(calls, 2);
    });

    test('并发请求共享同一发', () async {
      var calls = 0;
      final remote = RemoteContentService(
        client: MockClient((request) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return jsonResponse(creditsPayload('云端的人'));
        }),
      );
      final repo = CreditsRepository(remote);

      final results = await Future.wait([repo.load(), repo.load(), repo.load()]);
      expect(calls, 1);
      expect(
        results.map((c) => c.sections.single.members.single.name),
        everyElement('云端的人'),
      );
    });
  });
}
