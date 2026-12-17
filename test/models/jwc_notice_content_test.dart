import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/jwc_notice_content.dart';

void main() {
  group('parseJwcNoticeContent', () {
    test('按顺序解析段落与表格，并保留合并单元格信息', () {
      final blocks = parseJwcNoticeContent('''
        <p>前言</p>
        <table>
          <tr><th colspan="2">标题</th></tr>
          <tr><td rowspan="2">A</td><td>B</td></tr>
          <tr><td>C</td></tr>
        </table>
        <p>结尾</p>
      ''');

      expect(blocks.length, 3);
      expect((blocks[0] as JwcNoticeTextBlock).text, '前言');
      expect((blocks[2] as JwcNoticeTextBlock).text, '结尾');

      final table = (blocks[1] as JwcNoticeTableBlock).table;
      expect(table.hasSpans, isTrue);
      expect(table.columnCount, 2);
      expect(table.rows.length, 3);
      expect(table.placements.length, 4);
      expect(table.placements[0].cell.text, '标题');
      expect(table.placements[0].cell.colspan, 2);
      expect(table.placements[1].cell.text, 'A');
      expect(table.placements[1].cell.rowspan, 2);
      expect(table.placements[2].cell.text, 'B');
      expect(table.placements[3].cell.text, 'C');
      expect(table.placements[3].column, 1);
    });

    test('普通表格没有 span 标记，并过滤脚本、保留安全图片', () {
      final blocks = parseJwcNoticeContent(
        '<p>正文</p><table><tr><td>1</td><td>2</td></tr></table>'
        '<img src="https://example.com/a.jpg"><script>bad()</script>',
      );
      expect(blocks.length, 3);
      final table = (blocks[1] as JwcNoticeTableBlock).table;
      expect(table.hasSpans, isFalse);
      expect(table.columnCount, 2);
      expect(table.rows.single.cells.map((cell) => cell.text), ['1', '2']);
      final image = blocks[2] as JwcNoticeImageBlock;
      expect(image.url, 'https://example.com/a.jpg');
    });

    test('段落之间保留双换行，段内 br 保留单换行', () {
      final blocks = parseJwcNoticeContent('<p>第一段第一行<br>第一段第二行</p><p>第二段</p>');
      expect(blocks, hasLength(1));
      expect(
        (blocks.single as JwcNoticeTextBlock).text,
        '第一段第一行\n第一段第二行\n\n第二段',
      );
    });

    test('文本、图片、内嵌 PDF 按正文顺序产出内容块', () {
      final blocks = parseJwcNoticeContent('''
        <p>前文<img src="https://example.com/a.jpg" alt="示例图">后文</p>
        <p><span data-jwc-pdf-url="https://example.com/a.pdf" data-jwc-pdf-title="正文附件.pdf"></span></p>
      ''');
      expect(blocks.length, 4);
      expect((blocks[0] as JwcNoticeTextBlock).text, '前文');
      expect(
        (blocks[1] as JwcNoticeImageBlock).url,
        'https://example.com/a.jpg',
      );
      expect((blocks[1] as JwcNoticeImageBlock).alt, '示例图');
      expect((blocks[2] as JwcNoticeTextBlock).text, '后文');
      final pdf = blocks[3] as JwcNoticePdfBlock;
      expect(pdf.url, 'https://example.com/a.pdf');
      expect(pdf.title, '正文附件.pdf');
    });
  });
}
