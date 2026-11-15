import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/library_opac_service.dart';

/// 图书馆 OPAC 的离线解析测试。
///
/// 样本结构照抄实测响应（见 `docs/图书馆接口.md`），内容做了裁剪，不含真实
/// 条码号。
void main() {
  group('检索响应', () {
    test('解析总数与书目字段', () {
      const body =
          '{"total":2781,"cost":0.213,"content":[{"title":"数据结构导论",'
          '"author":"《数据结构导论》编写组组编","publisher":"哈尔滨工程大学出版社",'
          '"pubYear":"2018","isbn":"978-7-5661-2011-3","callNo":"TP311.12/503",'
          '"docTypeName":"中文图书","marcRecNo":"41516a34+/=","num":3}]}';
      final result = LibraryOpacService.parseSearchResponse(body);
      expect(result.total, 2781);
      final book = result.books.single;
      expect(book.title, '数据结构导论');
      expect(book.callNo, 'TP311.12/503');
      expect(book.copies, 3);
      expect(book.metaText, '《数据结构导论》编写组组编  哈尔滨工程大学出版社  2018');
    });

    test('没有命中时 content 为空数组', () {
      final result = LibraryOpacService.parseSearchResponse(
        '{"total":0,"cost":0.01,"content":[]}',
      );
      expect(result.total, 0);
      expect(result.isEmpty, isTrue);
    });
  });

  group('馆藏解析', () {
    test('跳过表头，五列映射正确', () {
      const html =
          '<table id="item">'
          '<tr class="greytext1"><td>索书号</td><td>条码号</td><td>年卷期</td>'
          '<td>校区—馆藏地</td><td>书刊状态</td></tr>'
          '<tr class="whitetext"><td>TP301.6/214</td><td>1659660</td>'
          '<td>&nbsp;-</td><td>南京校区—自科短期借阅室（703室）</td><td>可借</td></tr>'
          '<tr class="whitetext"><td>TP301.6/214</td><td>1659661</td><td>-</td>'
          '<td>江阴校区—格物楼（201室）</td><td>借出</td></tr>'
          '</table>';

      final holdings = LibraryOpacService.parseHoldingsHtml(html);
      expect(holdings, hasLength(2));

      final first = holdings.first;
      expect(first.barcode, '1659660');
      expect(first.volume, '-');
      expect(first.campus, '南京校区');
      expect(first.room, '自科短期借阅室（703室）');
      expect(first.isAvailable, isTrue);

      expect(holdings.last.isAvailable, isFalse);
      expect(holdings.last.campus, '江阴校区');
    });

    test('没有馆藏（只有表头）返回空', () {
      const html =
          '<table id="item"><tr><td>索书号</td><td>条码号</td>'
          '<td>年卷期</td><td>校区—馆藏地</td><td>书刊状态</td></tr></table>';
      expect(LibraryOpacService.parseHoldingsHtml(html), isEmpty);
    });

    test('阅览室的复本不算可借', () {
      const html =
          '<table id="item"><tr><td>索书号</td><td>条码号</td><td>年卷期</td>'
          '<td>校区—馆藏地</td><td>书刊状态</td></tr>'
          '<tr><td>O1/1</td><td>1</td><td>-</td><td>南京校区—图书阅览室</td>'
          '<td>阅览</td></tr></table>';
      expect(
        LibraryOpacService.parseHoldingsHtml(html).single.isAvailable,
        isFalse,
      );
    });
  });
}
