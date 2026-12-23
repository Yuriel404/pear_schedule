import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/course_category_version.dart';
import 'package:njust_schedule/services/course_category_service.dart';

http.Response _jsonResponse(Object? payload, {int status = 200}) {
  return http.Response.bytes(utf8.encode(jsonEncode(payload)), status);
}

void main() {
  group('选修课分类表下载', () {
    test('200 + 合法 JSON → 解析出分类', () async {
      final service = CourseCategoryService(
        client: MockClient(
          (request) async => _jsonResponse([
            {'course_code': 'A1', 'course_name': '甲选修', 'category': '自然科技类'},
          ]),
        ),
      );

      final catalog = await service.fetchCatalog();

      expect(catalog, isNotNull);
      expect(catalog!.categoryOf(courseCode: 'A1'), '自然科技类');
    });

    test('请求带产品 UA，且走配置的地址', () async {
      late http.Request captured;
      final service = CourseCategoryService(
        client: MockClient((request) async {
          captured = request;
          return _jsonResponse(<Object?>[]);
        }),
      );

      await service.fetchCatalog();

      expect(captured.url, CourseCategoryService.catalogUri);
      expect(captured.headers['User-Agent'], isNotEmpty);
    });

    test('2022 版请求 xxk_2022.json', () async {
      late http.Request captured;
      final service = CourseCategoryService(
        client: MockClient((request) async {
          captured = request;
          return _jsonResponse([
            {'course_code': 'A1', 'course_name': '甲选修', 'category': '人文素养类'},
          ]);
        }),
      );

      await service.fetchCatalog(version: CourseCategoryVersion.v2022);

      expect(
        captured.url,
        CourseCategoryService.catalogUriFor(CourseCategoryVersion.v2022),
      );
      expect(captured.url.path, endsWith('/data/xxk_2022.json'));
    });

    test('2026 版请求默认 xxk.json', () async {
      late http.Request captured;
      final service = CourseCategoryService(
        client: MockClient((request) async {
          captured = request;
          return _jsonResponse(<Object?>[]);
        }),
      );

      await service.fetchCatalog(version: CourseCategoryVersion.v2026);

      expect(
        captured.url,
        CourseCategoryService.catalogUriFor(CourseCategoryVersion.v2026),
      );
      expect(captured.url.path, endsWith('/data/xxk.json'));
    });

    test('非 200 → null', () async {
      final service = CourseCategoryService(
        client: MockClient((request) async => http.Response('nope', 500)),
      );

      expect(await service.fetchCatalog(), isNull);
    });

    test('非 JSON 内容 → null，不抛异常', () async {
      final service = CourseCategoryService(
        client: MockClient(
          (request) async => http.Response('<html>oops</html>', 200),
        ),
      );

      expect(await service.fetchCatalog(), isNull);
    });

    test('JSON 结构不符 → null', () async {
      final service = CourseCategoryService(
        client: MockClient(
          (request) async => _jsonResponse({'data': <Object?>[]}),
        ),
      );

      expect(await service.fetchCatalog(), isNull);
    });

    test('空响应 → null', () async {
      final service = CourseCategoryService(
        client: MockClient(
          (request) async => http.Response.bytes(const [], 200),
        ),
      );

      expect(await service.fetchCatalog(), isNull);
    });
  });
}
