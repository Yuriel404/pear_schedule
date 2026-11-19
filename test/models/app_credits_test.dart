import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/app_credits.dart';

void main() {
  group('AppCreditsCatalog.tryParse', () {
    test('解析分组与成员：头像可选、允许直接写字符串', () {
      final catalog = AppCreditsCatalog.tryParse({
        'version': 1,
        'sections': [
          {
            'title': '技术支持',
            'members': [
              {'name': '甲', 'avatar': 'https://cdn.example.com/a.png'},
              {'name': '乙'},
              '丙',
            ],
          },
        ],
      });

      expect(catalog.sections, hasLength(1));
      final section = catalog.sections.single;
      expect(section.title, '技术支持');
      expect(section.members.map((m) => m.name), ['甲', '乙', '丙']);
      expect(section.members[0].avatarUrl, 'https://cdn.example.com/a.png');
      expect(section.members[1].avatarUrl, isNull);
      expect(section.members[2].avatarUrl, isNull);
    });

    test('非法头像地址按「没有头像」处理', () {
      final catalog = AppCreditsCatalog.tryParse({
        'sections': [
          {
            'title': '技术支持',
            'members': [
              {'name': '甲', 'avatar': ''},
              {'name': '乙', 'avatar': 'not a url'},
              {'name': '丙', 'avatar': 'javascript:alert(1)'},
              {'name': '丁', 'avatar': 42},
            ],
          },
        ],
      });

      expect(
        catalog.sections.single.members.map((m) => m.avatarUrl),
        everyElement(isNull),
      );
    });

    test('单条成员缺名字只丢那一条，不影响同组其他人', () {
      final catalog = AppCreditsCatalog.tryParse({
        'sections': [
          {
            'title': '技术支持',
            'members': [
              {'name': '   '},
              {'avatar': 'https://cdn.example.com/a.png'},
              42,
              {'name': '留下'},
            ],
          },
        ],
      });

      expect(catalog.sections.single.members.map((m) => m.name), ['留下']);
    });

    test('没标题或没成员的组整组丢弃', () {
      final catalog = AppCreditsCatalog.tryParse({
        'sections': [
          {'title': '', 'members': ['甲']},
          {'title': '空组', 'members': []},
          {'title': '保留', 'members': ['乙']},
        ],
      });

      expect(catalog.sections.map((s) => s.title), ['保留']);
    });

    test('整份无效时回落内置名单', () {
      for (final payload in <Object?>[
        null,
        'nope',
        {'sections': 'not a list'},
        {'sections': []},
        {'sections': [{'title': '组', 'members': []}]},
      ]) {
        expect(
          identical(AppCreditsCatalog.tryParse(payload), AppCreditsCatalog.builtIn),
          isTrue,
          reason: 'payload=$payload',
        );
      }
    });

    test('内置名单保留接入云端前的全部分组与成员', () {
      final titles = AppCreditsCatalog.builtIn.sections
          .map((s) => s.title)
          .toList();
      expect(titles, ['技术支持', '开发赞助', '软件测试', '测试数据提供', '软件图标', '宣传推广']);

      final support = AppCreditsCatalog.builtIn.sections.first;
      expect(support.members.map((m) => m.name), contains('四十年之后'));
      expect(support.members.map((m) => m.name), contains('Light'));

      // 只有 Light 带头像，其余人仍是首字占位。
      final light = support.members.firstWhere((m) => m.name == 'Light');
      expect(light.avatarUrl, startsWith('https://weavatar.com/avatar/'));
      expect(
        AppCreditsCatalog.builtIn.sections
            .expand((s) => s.members)
            .where((m) => m.name != 'Light')
            .every((m) => m.avatarUrl == null),
        isTrue,
      );
    });

    test('toJson 可以直接喂回 tryParse', () {
      final catalog = AppCreditsCatalog.tryParse({
        'sections': [
          {
            'title': '技术支持',
            'members': [
              {'name': '甲', 'avatar': 'https://cdn.example.com/a.png'},
            ],
          },
        ],
      });

      final roundTrip = AppCreditsCatalog.tryParse(catalog.toJson());
      expect(roundTrip.sections.single.title, '技术支持');
      expect(roundTrip.sections.single.members.single.name, '甲');
      expect(
        roundTrip.sections.single.members.single.avatarUrl,
        'https://cdn.example.com/a.png',
      );
    });
  });
}
