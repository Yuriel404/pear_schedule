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
      expect(result.degraded, isFalse);
    });

    test('没有命中时 content 为空数组', () {
      final result = LibraryOpacService.parseSearchResponse(
        '{"total":0,"cost":0.01,"content":[]}',
      );
      expect(result.total, 0);
      expect(result.isEmpty, isTrue);
    });

    test('服务端错误响应要被识别出来，不能当成 0 条命中', () {
      const body =
          '{"err":true,"errMsg":"检索失败，this IndexWriter is closed"}';
      expect(
        LibraryOpacService.parseSearchError(body),
        '检索失败，this IndexWriter is closed',
      );
      // 正常响应与 HTML（代理拦截页）都不算错误。
      expect(
        LibraryOpacService.parseSearchError('{"total":1,"content":[]}'),
        isNull,
      );
      expect(
        LibraryOpacService.parseSearchError('<html><body>blocked</body></html>'),
        isNull,
      );
    });
  });

  group('降级通道（openlink.php）', () {
    // 结构照抄实测结果页：正文是十六进制实体，序号在题名前，复本数在 span 里。
    const legacyHtml =
        '<html><body>'
        '<div id="num"><span class="pagination">'
        "<a class='blue' href='?location=ALL&title=x&count=1057&page=2'>下一页</a>"
        '</span></div>'
        '<ol id="search_book_list">'
        '<li class="book_list_info">'
        '<h3><span>中文图书</span>'
        '<a href="item.php?marc_no=534a4b38+/=&list=1" >'
        '1.&#x6570;&#x636e;&#x7ed3;&#x6784;</a> '
        '&#x0054;&#x0050;&#x0033;&#x0031;&#x0031;&#x002e;&#x0031;&#x0032;'
        '&#x002f;&#x0037;&#x0038;&#x0038; </h3>'
        '<p> <span>&#x9986;&#x85cf;&#x590d;&#x672c;&#xff1a;3 <br> '
        '&#x53ef;&#x501f;&#x590d;&#x672c;&#xff1a;3</span> '
        '&#x738b;&#x9053;&#x8bba;&#x575b;&#x7ec4;&#x7f16; <br /> '
        '&#x7535;&#x5b50;&#x5de5;&#x4e1a;&#x51fa;&#x7248;&#x793e;'
        '&nbsp;&#x0032;&#x0030;&#x0032;&#x0036; <br /> '
        '<img src="../tpl/images/star0.gif"/>(0) '
        '<a href="item.php?marc_no=534a4b38+/=">馆藏</a> </p>'
        '</li>'
        '<li class="book_list_info">'
        '<h3><span>中文图书</span>'
        '<a href="item.php?marc_no=AAA+/=&list=1" >2.数据结构与算法</a> '
        'TP311.12/99 </h3>'
        '<p> <span>馆藏复本：1 <br> 可借复本：0</span> 严蔚敏 <br /> '
        '武汉大学出版社 2026.08 <br /> </p>'
        '</li>'
        '</ol></body></html>';

    test('解析条目：题名去序号、实体解码、字段拆分', () {
      final result = LibraryOpacService.parseLegacySearchHtml(legacyHtml);
      expect(result.total, 1057);
      expect(result.degraded, isTrue);
      expect(result.books, hasLength(2));

      final first = result.books.first;
      expect(first.title, '数据结构');
      expect(first.callNo, 'TP311.12/788');
      expect(first.author, '王道论坛组编');
      expect(first.publisher, '电子工业出版社');
      expect(first.pubYear, '2026');
      expect(first.copies, 3);
      expect(first.docTypeName, '中文图书');
      // marc_no 可能含 `+/=`，只能原样取到 `&` 之前。
      expect(first.marcRecNo, '534a4b38+/=');

      final second = result.books.last;
      expect(second.title, '数据结构与算法');
      expect(second.author, '严蔚敏');
      expect(second.publisher, '武汉大学出版社');
      // 出版年带月份时不能把整串当成出版社。
      expect(second.pubYear, '2026.08');
      expect(second.copies, 1);
    });

    test('0 条命中：页面完整但没有 count 参数', () {
      final result = LibraryOpacService.parseLegacySearchHtml(
        '<html><body><p>没有找到符合条件的数据</p></body></html>',
      );
      expect(result.total, 0);
      expect(result.isEmpty, isTrue);
    });

    test('服务端渲染中断（页面没有 </html>）要报错而不是当成没找到', () {
      expect(
        () => LibraryOpacService.parseLegacySearchHtml(
          '<html><body><div id="num"><dd>&middot;<a ',
        ),
        throwsA(isA<LibrarySearchFailure>()),
      );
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
