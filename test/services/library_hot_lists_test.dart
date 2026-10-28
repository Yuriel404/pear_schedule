import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/library_opac_service.dart';

/// 首页榜单的离线解析测试。
///
/// 样本照抄真实响应（热门检索词是 wordcloud2 的脚本、热门借阅是 HTML 列表），
/// 只是截取前两条，内容做了脱敏。
void main() {
  group('热门检索词', () {
    test('从 wordcloud2 的 list 里取词并去重', () {
      const js = '''
<script>
var option = {
  "list": [ ['百年孤独', 6, '/opac/ajax_adv_jump.php?locale=zh_CN&sType0=any&q0=%E7%99%BE'],
            ['杀死一只知更鸟', 7, '/opac/ajax_adv_jump.php?locale=zh_CN&sType0=any&q0=%E6%9D%80'],
            ['百年孤独', 3, '/opac/ajax_adv_jump.php?locale=zh_CN&sType0=any&q0=%E7%99%BE'] ],
  "gridSize": 8
};
</script>
''';
      expect(
        LibraryOpacService.parseKeywordCloud(js),
        ['百年孤独', '杀死一只知更鸟'],
      );
    });

    test('空脚本返回空列表', () {
      expect(LibraryOpacService.parseKeywordCloud(''), isEmpty);
      expect(
        LibraryOpacService.parseKeywordCloud('<html><body></body></html>'),
        isEmpty,
      );
    });
  });

  group('热门借阅', () {
    test('解析书名与 marc_no（含 HTML 实体与省略号）', () {
      const html =
          '<div id="search_container_center"><h3>热门借阅</h3><p><ul>'
          '<li><a target="_blank" href="item.php?marc_no=4946743847">'
          '&#x8bbe;&#x8ba1;&#x7684;&#x601d;&#x8003;...</a></li>'
          '<li><a target="_blank" href="item.php?marc_no=434d41724c">'
          '&#x9ad8;&#x7b49;&#x5de5;&#x7a0b;&#x6570;&#x5b66;&#x002e;&#x7b2c;&#x0032;&#x7248;'
          '</a></li>'
          '</ul></div>';

      final books = LibraryOpacService.parseLendShelfHtml(html);
      expect(books, hasLength(2));
      // 实体解码 + 去掉微信式省略号。
      expect(books.first.title, '设计的思考');
      expect(books.first.marcRecNo, '4946743847');
      expect(books.last.title, '高等工程数学.第2版');
    });

    test('没有榜单条目时返回空', () {
      expect(
        LibraryOpacService.parseLendShelfHtml('<div><h3>热门借阅</h3></div>'),
        isEmpty,
      );
      // 链接里没有 marc_no 的条目要跳过，而不是给个空记录号。
      expect(
        LibraryOpacService.parseLendShelfHtml(
          '<ul><li><a href="javascript:void(0)">书名</a></li></ul>',
        ),
        isEmpty,
      );
    });
  });
}
