import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/common_links.dart';

void main() {
  group('CommonLinksCatalog.tryParse', () {
    test('解析完整表：分组、链接、导览类型', () {
      final catalog = CommonLinksCatalog.tryParse({
        'version': 1,
        'groups': [
          {
            'title': '自定义组',
            'icon': 'menu_book',
            'links': [
              {'title': '链接 A', 'url': 'https://example.com/a'},
            ],
          },
        ],
      });

      expect(catalog.groups, hasLength(1));
      final group = catalog.groups.single;
      expect(group.title, '自定义组');
      expect(group.icon, 'menu_book');
      expect(group.links.single.title, '链接 A');
    });

    test('线上残留的 subgroup 被摊平到组内末尾之后，链接不丢', () {
      final catalog = CommonLinksCatalog.tryParse({
        'groups': [
          {
            'title': '考试与证书',
            'icon': 'fact_check',
            'links': [
              {'title': '链接 A', 'url': 'https://example.com/a'},
            ],
            'subgroup': {
              'title': '全国大学英语四六级（CET）',
              'links': [
                {
                  'title': '导览链接',
                  'url': 'https://cet-bm.neea.edu.cn/',
                  'guide': 'cetTicket',
                },
              ],
            },
          },
        ],
      });

      final titles = catalog.groups.single.links.map((l) => l.title).toList();
      expect(titles, ['导览链接', '链接 A']);
      expect(
        catalog.groups.single.links.first.guide,
        CommonLinkGuide.cetTicket,
      );
    });

    test('非法条目被丢弃，合法条目保留', () {
      final catalog = CommonLinksCatalog.tryParse({
        'groups': [
          {
            'title': '测试组',
            'icon': 'link',
            'links': [
              {'title': '合法', 'url': 'https://ok.example.com'},
              {'title': '非 http', 'url': 'ftp://bad.example.com'},
              {'title': '', 'url': 'https://empty-title.example.com'},
              {'title': '缺 url'},
              'not a map',
            ],
          },
        ],
      });

      expect(catalog.groups, hasLength(1));
      expect(catalog.groups.single.links, hasLength(1));
      expect(catalog.groups.single.links.single.title, '合法');
    });

    test('整份无效时回落到内置表', () {
      for (final raw in <Object?>[
        null,
        'not json',
        {},
        {'groups': 'not a list'},
        {'groups': []},
        {
          'groups': [
            {'title': '', 'links': []},
          ],
        },
      ]) {
        final catalog = CommonLinksCatalog.tryParse(raw);
        expect(
          identical(catalog, CommonLinksCatalog.builtIn),
          isTrue,
          reason: '$raw 应回落到内置表',
        );
      }
    });

    test('未知图标名不影响数据解析', () {
      final catalog = CommonLinksCatalog.tryParse({
        'groups': [
          {
            'title': '组',
            'icon': 'unknown_icon',
            'links': [
              {'title': '链接', 'url': 'https://example.com'},
            ],
          },
        ],
      });
      expect(catalog.groups.single.icon, 'unknown_icon');
      expect(catalog.groups.single.links, hasLength(1));
    });

    test('toJson 可往返', () {
      final catalog = CommonLinksCatalog.builtIn;
      final restored = CommonLinksCatalog.tryParse(catalog.toJson());
      expect(restored.groups, hasLength(catalog.groups.length));
      expect(
        restored.groups.first.links.first.url,
        catalog.groups.first.links.first.url,
      );
      expect(
        restored.groups[1].links
            .where((l) => l.guide == CommonLinkGuide.cetTicket)
            .length,
        1,
      );
    });
  });
}
