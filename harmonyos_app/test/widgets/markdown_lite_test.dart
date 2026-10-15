import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/markdown_lite.dart';

void main() {
  group('parseMarkdownLite', () {
    test('标题按 # 层级解析', () {
      final blocks = parseMarkdownLite('# 一级\n## 二级\n#### 四级');
      expect(blocks, hasLength(3));
      expect((blocks[0] as MarkdownLiteHeading).level, 1);
      expect((blocks[0] as MarkdownLiteHeading).text, '一级');
      expect((blocks[2] as MarkdownLiteHeading).level, 4);
    });

    test('表格：表头 + 分隔行 + 数据行（分隔行不进入结果）', () {
      final blocks = parseMarkdownLite(
        '| 字段 | 值 |\n| --- | --- |\n| 版本号 | 1.1.8 |',
      );
      expect(blocks, hasLength(1));
      final table = blocks.single as MarkdownLiteTable;
      expect(table.rows, hasLength(2));
      expect(table.rows[0], ['字段', '值']);
      expect(table.rows[1], ['版本号', '1.1.8']);
    });

    test('列表：缩进决定层级，续行并入上一条', () {
      final blocks = parseMarkdownLite('- 顶层\n  - 二级\n    续行内容');
      expect(blocks, hasLength(2));
      expect((blocks[0] as MarkdownLiteBullet).indent, 0);
      expect((blocks[0] as MarkdownLiteBullet).text, '顶层');
      final second = blocks[1] as MarkdownLiteBullet;
      expect(second.indent, 1);
      expect(second.text, '二级 续行内容');
    });

    test('引用连续行合并，分隔线单独成块', () {
      final blocks = parseMarkdownLite('> 引用一\n> 引用二\n\n---');
      expect(blocks[0], isA<MarkdownLiteQuote>());
      expect((blocks[0] as MarkdownLiteQuote).lines, ['引用一', '引用二']);
      expect(blocks[1], isA<MarkdownLiteRule>());
    });

    test('普通段落（含粗体小节标题）合并为一段', () {
      final blocks = parseMarkdownLite('**1. 小节**\n正文');
      expect(blocks, hasLength(1));
      expect((blocks.single as MarkdownLiteParagraph).text, '**1. 小节** 正文');
    });
  });
}
