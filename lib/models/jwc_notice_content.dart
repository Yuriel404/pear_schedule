import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// 教务通知正文的可渲染块。
///
/// 原生端不执行 `content_html`，只把它拆成纯文本段落和表格；这样既能保留
/// 表格的行列结构，又不需要在详情页里放完整 HTML 渲染器或 WebView。
sealed class JwcNoticeContentBlock {
  const JwcNoticeContentBlock();
}

class JwcNoticeTextBlock extends JwcNoticeContentBlock {
  const JwcNoticeTextBlock(this.text);

  final String text;
}

class JwcNoticeTableBlock extends JwcNoticeContentBlock {
  const JwcNoticeTableBlock(this.table);

  final JwcNoticeTable table;
}

class JwcNoticeTableRow {
  const JwcNoticeTableRow(this.cells);

  final List<JwcNoticeTableCell> cells;
}

class JwcNoticeTableCell {
  const JwcNoticeTableCell({
    required this.text,
    this.colspan = 1,
    this.rowspan = 1,
    this.header = false,
  });

  final String text;
  final int colspan;
  final int rowspan;
  final bool header;
}

class JwcNoticeTableCellPlacement {
  const JwcNoticeTableCellPlacement({
    required this.cell,
    required this.row,
    required this.column,
  });

  final JwcNoticeTableCell cell;
  final int row;
  final int column;
}

class JwcNoticeTable {
  const JwcNoticeTable({
    required this.rows,
    required this.columnCount,
    required this.placements,
    required this.hasSpans,
  });

  factory JwcNoticeTable.fromRows(List<JwcNoticeTableRow> rows) {
    if (rows.isEmpty) {
      return const JwcNoticeTable(
        rows: [],
        columnCount: 0,
        placements: [],
        hasSpans: false,
      );
    }

    var maxColumns = 0;
    var hasSpans = false;
    for (final row in rows) {
      var columns = 0;
      for (final cell in row.cells) {
        columns += cell.colspan;
        if (cell.colspan > 1 || cell.rowspan > 1) hasSpans = true;
      }
      if (columns > maxColumns) maxColumns = columns;
    }
    if (maxColumns == 0) {
      return const JwcNoticeTable(
        rows: [],
        columnCount: 0,
        placements: [],
        hasSpans: false,
      );
    }

    final occupied = List.generate(
      rows.length,
      (_) => List<bool>.filled(maxColumns, false),
    );
    final placements = <JwcNoticeTableCellPlacement>[];
    var columnCount = 0;

    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      var columnIndex = 0;
      for (final cell in rows[rowIndex].cells) {
        while (columnIndex < maxColumns && occupied[rowIndex][columnIndex]) {
          columnIndex++;
        }
        if (columnIndex >= maxColumns) break;
        final colspan = cell.colspan.clamp(1, maxColumns - columnIndex);
        final rowspan = cell.rowspan.clamp(1, rows.length - rowIndex);
        for (var row = rowIndex; row < rowIndex + rowspan; row++) {
          for (
            var column = columnIndex;
            column < columnIndex + colspan;
            column++
          ) {
            occupied[row][column] = true;
          }
        }
        placements.add(
          JwcNoticeTableCellPlacement(
            cell: cell,
            row: rowIndex,
            column: columnIndex,
          ),
        );
        if (columnIndex + colspan > columnCount) {
          columnCount = columnIndex + colspan;
        }
        columnIndex += colspan;
      }
    }

    return JwcNoticeTable(
      rows: List<JwcNoticeTableRow>.unmodifiable(rows),
      columnCount: columnCount,
      placements: List<JwcNoticeTableCellPlacement>.unmodifiable(placements),
      hasSpans: hasSpans,
    );
  }

  final List<JwcNoticeTableRow> rows;
  final int columnCount;
  final List<JwcNoticeTableCellPlacement> placements;
  final bool hasSpans;
}

const _contentBlockTags = {
  'address',
  'article',
  'aside',
  'blockquote',
  'div',
  'figcaption',
  'figure',
  'footer',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'li',
  'main',
  'ol',
  'p',
  'pre',
  'section',
  'ul',
};

const _cellBlockTags = {
  'address',
  'article',
  'blockquote',
  'div',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'li',
  'p',
  'pre',
};

/// 把服务端清洗后的正文 HTML 转为原生可渲染的文本/表格块。
List<JwcNoticeContentBlock> parseJwcNoticeContent(String html) {
  if (html.trim().isEmpty) return const [];
  final fragment = html_parser.parseFragment(html);
  final blocks = <JwcNoticeContentBlock>[];
  final buffer = StringBuffer();

  void ensureNewline() {
    if (buffer.isEmpty) return;
    final current = buffer.toString();
    if (!current.endsWith('\n')) buffer.write('\n');
  }

  void flush() {
    final text = _normalizeText(buffer.toString());
    buffer.clear();
    if (text.isNotEmpty) blocks.add(JwcNoticeTextBlock(text));
  }

  void visit(Node node) {
    if (node is Text) {
      buffer.write(node.data.replaceAll(RegExp(r'[ \t\r\n]+'), ' '));
      return;
    }
    if (node is! Element) return;
    final tag = node.localName?.toLowerCase() ?? '';
    if (tag == 'script' || tag == 'style' || tag == 'noscript') return;
    if (tag == 'img') return;
    if (tag == 'br') {
      buffer.write('\n');
      return;
    }
    if (tag == 'table') {
      flush();
      final table = _parseTable(node);
      if (table != null) blocks.add(JwcNoticeTableBlock(table));
      return;
    }
    final block = _contentBlockTags.contains(tag);
    if (block) {
      ensureNewline();
      if (tag == 'li') buffer.write('• ');
      for (final child in node.nodes) {
        visit(child);
      }
      ensureNewline();
    } else {
      for (final child in node.nodes) {
        visit(child);
      }
    }
  }

  for (final node in fragment.nodes) {
    visit(node);
  }
  flush();
  return List<JwcNoticeContentBlock>.unmodifiable(blocks);
}

JwcNoticeTable? _parseTable(Element table) {
  final rowElements = <Element>[];
  void collectRows(Element element) {
    for (final child in element.children) {
      final tag = child.localName?.toLowerCase() ?? '';
      if (tag == 'tr') {
        rowElements.add(child);
      } else if (tag == 'thead' || tag == 'tbody' || tag == 'tfoot') {
        collectRows(child);
      }
    }
  }

  collectRows(table);
  if (rowElements.isEmpty) return null;

  final rows = <JwcNoticeTableRow>[];
  for (final rowElement in rowElements) {
    final cells = <JwcNoticeTableCell>[];
    for (final cellElement in rowElement.children) {
      final tag = cellElement.localName?.toLowerCase() ?? '';
      if (tag != 'td' && tag != 'th') continue;
      cells.add(
        JwcNoticeTableCell(
          text: _cellText(cellElement),
          colspan: _spanValue(cellElement.attributes['colspan'], max: 20),
          rowspan: _spanValue(cellElement.attributes['rowspan'], max: 200),
          header: tag == 'th',
        ),
      );
    }
    if (cells.isNotEmpty) rows.add(JwcNoticeTableRow(cells));
  }

  if (rows.isEmpty) return null;
  final model = JwcNoticeTable.fromRows(rows);
  return model.columnCount == 0 ? null : model;
}

int _spanValue(String? raw, {required int max}) {
  final value = int.tryParse((raw ?? '').trim()) ?? 1;
  return value.clamp(1, max);
}

String _cellText(Element cell) {
  final buffer = StringBuffer();
  void visit(Node node) {
    if (node is Text) {
      buffer.write(node.data.replaceAll(RegExp(r'[ \t\r\n]+'), ' '));
      return;
    }
    if (node is! Element) return;
    final tag = node.localName?.toLowerCase() ?? '';
    if (tag == 'script' ||
        tag == 'style' ||
        tag == 'noscript' ||
        tag == 'img') {
      return;
    }
    if (tag == 'br') {
      buffer.write('\n');
      return;
    }
    final block = _cellBlockTags.contains(tag);
    if (block) _ensureCellNewline(buffer);
    for (final child in node.nodes) {
      visit(child);
    }
    if (block) _ensureCellNewline(buffer);
  }

  visit(cell);
  return _normalizeText(buffer.toString());
}

void _ensureCellNewline(StringBuffer buffer) {
  if (buffer.isEmpty) return;
  if (!buffer.toString().endsWith('\n')) buffer.write('\n');
}

String _normalizeText(String raw) {
  final replaced = raw.replaceAll('\u00a0', ' ');
  final lines = replaced
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .toList();
  final result = <String>[];
  var blankPending = false;
  for (final line in lines) {
    if (line.isEmpty) {
      if (result.isNotEmpty) blankPending = true;
      continue;
    }
    if (blankPending) {
      result.add('');
      blankPending = false;
    }
    result.add(line);
  }
  return result.join('\n').trim();
}
