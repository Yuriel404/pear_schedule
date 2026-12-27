import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 极简 Markdown 渲染器：只覆盖 RELEASE_NOTES.md 实际用到的语法。
///
/// 支持：标题（`#`~`####`）、无序列表（含 2 空格缩进的二级项与续行）、引用（`>`）、
/// 表格（`| a | b |` 加分隔行）、分隔线（`---`），以及行内 `**粗体**` / `` `代码` `` /
/// `[文字](链接)`。传入 [onLinkTap] 时，行内链接可点击；否则只渲染成带下划线的文字。
///
/// 刻意**不引入第三方 markdown 依赖**：输入是受控的自家文件，语法面很小，自己渲染
/// 反而更省心，也能精确控制字号、配色与嵌套缩进。
class MarkdownLite extends StatefulWidget {
  const MarkdownLite(
    this.data, {
    super.key,
    this.baseSize = 12,
    this.color,
    this.onLinkTap,
  });

  final String data;
  final double baseSize;
  final Color? color;

  /// 点击行内链接 `[文字](url)` 时触发；为空时链接不可点。
  final ValueChanged<Uri>? onLinkTap;

  @override
  State<MarkdownLite> createState() => _MarkdownLiteState();
}

class _MarkdownLiteState extends State<MarkdownLite> {
  final Map<String, TapGestureRecognizer> _recognizers = {};

  String get data => widget.data;
  double get baseSize => widget.baseSize;
  Color? get color => widget.color;

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MarkdownLite oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onLinkTap != widget.onLinkTap) {
      _disposeRecognizers();
    }
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer? _recognizerFor(String url) {
    if (widget.onLinkTap == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    return _recognizers.putIfAbsent(url, () {
      return TapGestureRecognizer()
        ..onTap = () {
          final handler = widget.onLinkTap;
          if (handler != null) handler(uri);
        };
    });
  }

  @override
  Widget build(BuildContext context) {
    final textColor = color ?? AppColors.textSecondary(context);
    final titleColor = AppColors.textPrimary(context);
    final codeBackground = AppColors.cardSoft(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in parseMarkdownLite(data))
          _build(context, block, textColor, titleColor, codeBackground),
      ],
    );
  }

  Widget _build(
    BuildContext context,
    MarkdownLiteBlock block,
    Color textColor,
    Color titleColor,
    Color codeBackground,
  ) {
    if (block is MarkdownLiteRule) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Divider(height: 1),
      );
    }
    if (block is MarkdownLiteHeading) {
      return Padding(
        padding: EdgeInsets.only(top: block.level <= 2 ? 14 : 10, bottom: 4),
        child: Text.rich(
          TextSpan(
            style: TextStyle(
              color: titleColor,
              fontSize: baseSize + (4 - block.level).clamp(0, 4).toDouble(),
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
            children: _inline(context, block.text, codeBackground),
          ),
        ),
      );
    }
    if (block is MarkdownLiteQuote) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: AppColors.divider(context), width: 3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in block.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: _rich(context, line, textColor, codeBackground),
              ),
          ],
        ),
      );
    }
    if (block is MarkdownLiteBullet) {
      return Padding(
        padding: EdgeInsets.only(
          left: 2 + block.indent * 14.0,
          top: 2,
          bottom: 2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              block.indent == 0 ? '•' : '◦',
              style: TextStyle(color: textColor, fontSize: baseSize),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _rich(context, block.text, textColor, codeBackground),
            ),
          ],
        ),
      );
    }
    if (block is MarkdownLiteTable) {
      return _buildTable(context, block, textColor, titleColor, codeBackground);
    }
    if (block is MarkdownLiteParagraph) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: _rich(context, block.text, textColor, codeBackground),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _rich(
    BuildContext context,
    String text,
    Color textColor,
    Color codeBackground,
  ) {
    return Text.rich(
      TextSpan(
        style: TextStyle(color: textColor, fontSize: baseSize, height: 1.5),
        children: _inline(context, text, codeBackground),
      ),
    );
  }

  Widget _buildTable(
    BuildContext context,
    MarkdownLiteTable table,
    Color textColor,
    Color titleColor,
    Color codeBackground,
  ) {
    final divider = AppColors.divider(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(border: Border.all(color: divider)),
      child: Column(
        children: [
          for (var r = 0; r < table.rows.length; r++) ...[
            if (r > 0) Divider(height: 1, color: divider),
            Container(
              color: r == 0 ? AppColors.card(context) : null,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var c = 0; c < table.rows[r].length; c++) ...[
                    if (c > 0) const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: TextStyle(
                            color: r == 0 ? titleColor : textColor,
                            fontSize: baseSize,
                            height: 1.4,
                            fontWeight: r == 0
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                          children: _inline(
                            context,
                            table.rows[r][c],
                            codeBackground,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 行内语法：`**粗体**` / `` `代码` `` / `[文字](链接)`；其余原样。
  List<InlineSpan> _inline(
    BuildContext context,
    String text,
    Color codeBackground,
  ) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\[[^\]]+\]\([^)]+\))');
    var index = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > index) {
        spans.add(TextSpan(text: text.substring(index, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('`')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: TextStyle(
              fontFamily: 'monospace',
              backgroundColor: codeBackground,
            ),
          ),
        );
      } else {
        final link = RegExp(r'^\[([^\]]+)\]\(([^)]+)\)$').firstMatch(token);
        final label = link?.group(1) ?? token;
        final url = link?.group(2);
        spans.add(
          TextSpan(
            text: label,
            style: TextStyle(
              color: AppColors.accentDeep(context),
              decoration: TextDecoration.underline,
            ),
            recognizer: url == null ? null : _recognizerFor(url),
          ),
        );
      }
      index = match.end;
    }
    if (index < text.length) {
      spans.add(TextSpan(text: text.substring(index)));
    }
    return spans;
  }
}

/// —— 解析（与渲染分开，便于单测）——

sealed class MarkdownLiteBlock {
  const MarkdownLiteBlock();
}

class MarkdownLiteHeading extends MarkdownLiteBlock {
  const MarkdownLiteHeading(this.level, this.text);
  final int level;
  final String text;
}

class MarkdownLiteParagraph extends MarkdownLiteBlock {
  const MarkdownLiteParagraph(this.text);
  final String text;
}

class MarkdownLiteBullet extends MarkdownLiteBlock {
  const MarkdownLiteBullet(this.indent, this.text);
  final int indent;
  final String text;
}

class MarkdownLiteQuote extends MarkdownLiteBlock {
  const MarkdownLiteQuote(this.lines);
  final List<String> lines;
}

class MarkdownLiteTable extends MarkdownLiteBlock {
  const MarkdownLiteTable(this.rows);
  final List<List<String>> rows;
}

class MarkdownLiteRule extends MarkdownLiteBlock {
  const MarkdownLiteRule();
}

/// 把 Markdown 文本解析成块列表。
List<MarkdownLiteBlock> parseMarkdownLite(String source) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  final blocks = <MarkdownLiteBlock>[];
  final paragraph = <String>[];
  final quote = <String>[];
  final bullets = <MarkdownLiteBullet>[];

  void flushParagraph() {
    if (paragraph.isNotEmpty) {
      blocks.add(MarkdownLiteParagraph(paragraph.join(' ')));
      paragraph.clear();
    }
  }

  void flushQuote() {
    if (quote.isNotEmpty) {
      blocks.add(MarkdownLiteQuote(List<String>.of(quote)));
      quote.clear();
    }
  }

  void flushBullets() {
    if (bullets.isNotEmpty) {
      blocks.addAll(bullets);
      bullets.clear();
    }
  }

  void flushAll() {
    flushParagraph();
    flushQuote();
    flushBullets();
  }

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final trimmed = raw.trim();

    if (trimmed.isEmpty) {
      flushAll();
      continue;
    }

    // 表格：本行以 | 开头且下一行是 |---| 分隔行。
    if (trimmed.startsWith('|') &&
        i + 1 < lines.length &&
        _isTableSeparator(lines[i + 1])) {
      flushAll();
      final rows = <List<String>>[_splitRow(trimmed)];
      i += 2;
      while (i < lines.length && lines[i].trim().startsWith('|')) {
        rows.add(_splitRow(lines[i].trim()));
        i++;
      }
      i--; // 让 for 的 i++ 抵消
      blocks.add(MarkdownLiteTable(rows));
      continue;
    }

    if (trimmed == '---' || trimmed == '***' || trimmed == '___') {
      flushAll();
      blocks.add(const MarkdownLiteRule());
      continue;
    }

    final heading = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
    if (heading != null) {
      flushAll();
      blocks.add(
        MarkdownLiteHeading(heading.group(1)!.length, heading.group(2)!.trim()),
      );
      continue;
    }

    if (trimmed.startsWith('>')) {
      flushParagraph();
      flushBullets();
      quote.add(trimmed.replaceFirst(RegExp(r'^>\s?'), ''));
      continue;
    }

    final bullet = RegExp(r'^[-*]\s+(.+)$').firstMatch(trimmed);
    if (bullet != null) {
      flushParagraph();
      flushQuote();
      final indent = (raw.length - raw.trimLeft().length) ~/ 2;
      bullets.add(MarkdownLiteBullet(indent, bullet.group(1)!.trim()));
      continue;
    }

    // 列表项的续行：以空格缩进、且上一行是列表项（RELEASE_NOTES 里的长条目）。
    if (bullets.isNotEmpty && (raw.startsWith('  ') || raw.startsWith('\t'))) {
      final last = bullets.removeLast();
      bullets.add(MarkdownLiteBullet(last.indent, '${last.text} $trimmed'));
      continue;
    }

    flushQuote();
    flushBullets();
    paragraph.add(trimmed);
  }
  flushAll();
  return blocks;
}

bool _isTableSeparator(String line) {
  final trimmed = line.trim();
  if (!trimmed.startsWith('|')) return false;
  final cells = _splitRow(trimmed);
  return cells.isNotEmpty &&
      cells.every((cell) => RegExp(r'^:?-{2,}:?$').hasMatch(cell));
}

List<String> _splitRow(String line) {
  var text = line.trim();
  if (text.startsWith('|')) text = text.substring(1);
  if (text.endsWith('|')) text = text.substring(0, text.length - 1);
  return text.split('|').map((cell) => cell.trim()).toList();
}
