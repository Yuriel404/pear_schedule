import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 正文文本块。
sealed class BodyTextBlock {
  const BodyTextBlock(this.text);

  final String text;
}

/// 小节标题，例如「一、招聘会时间」。
class BodyHeading extends BodyTextBlock {
  const BodyHeading(super.text);
}

/// 普通段落。
class BodyParagraph extends BodyTextBlock {
  const BodyParagraph(super.text);
}

/// 列表项，源文本以 `- ` 开头。
class BodyBullet extends BodyTextBlock {
  const BodyBullet(super.text);
}

final _headingPattern = RegExp(r'^[一二三四五六七八九十]+、');

/// `http`/`https` 地址，遇到空白、引号和中文标点即止。
final _urlPattern = RegExp(r'https?://[^\s<>"“”（）【】\[\]，。；、]+');

/// 把纯文本正文切成块：空行分段，`- ` 开头是列表项，`一、` 开头是标题。
List<BodyTextBlock> parseBodyTextBlocks(String source) {
  final normalized = source.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return const [];
  final blocks = <BodyTextBlock>[];
  final paragraph = <String>[];

  void flush() {
    if (paragraph.isEmpty) return;
    final text = paragraph.join('\n');
    blocks.add(
      _headingPattern.hasMatch(paragraph.first)
          ? BodyHeading(text)
          : BodyParagraph(text),
    );
    paragraph.clear();
  }

  for (final line in normalized.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      flush();
      continue;
    }
    if (trimmed.startsWith('- ')) {
      flush();
      blocks.add(BodyBullet(trimmed.substring(2).trim()));
      continue;
    }
    paragraph.add(trimmed);
  }
  flush();
  return blocks;
}

/// 正文渲染：保留分段，段落内保留换行，正文里的 `http`/`https` 地址可点击。
///
/// 文字放在 [SelectionArea] 里，可以跨段落选中复制；链接用行内
/// [TapGestureRecognizer] 响应点击，不引入网页视图。
class LinkedBodyText extends StatefulWidget {
  const LinkedBodyText(
    this.text, {
    super.key,
    this.style,
    this.onLinkTap,
    this.headingStyle,
  });

  final String text;
  final TextStyle? style;
  final TextStyle? headingStyle;
  final ValueChanged<Uri>? onLinkTap;

  @override
  State<LinkedBodyText> createState() => _LinkedBodyTextState();
}

class _LinkedBodyTextState extends State<LinkedBodyText> {
  final Map<String, TapGestureRecognizer> _recognizers = {};

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer? _recognizerFor(String url) {
    if (widget.onLinkTap == null) return null;
    return _recognizers.putIfAbsent(url, () {
      return TapGestureRecognizer()
        ..onTap = () {
          final handler = widget.onLinkTap;
          if (handler != null) handler(Uri.parse(url));
        };
    });
  }

  @override
  Widget build(BuildContext context) {
    final blocks = parseBodyTextBlocks(widget.text);
    if (blocks.isEmpty) return const SizedBox.shrink();
    final base =
        widget.style ??
        TextStyle(
          fontSize: 14,
          height: 1.7,
          color: AppColors.textPrimary(context),
        );
    final heading =
        widget.headingStyle ??
        base.copyWith(fontSize: 15, fontWeight: FontWeight.w700, height: 1.5);
    final linkStyle = TextStyle(
      color: AppColors.accentDeep(context),
      decoration: TextDecoration.underline,
      decorationColor: AppColors.accentDeep(context),
    );
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var index = 0; index < blocks.length; index++)
            Padding(
              padding: EdgeInsets.only(
                top: index == 0 ? 0 : _gapBefore(blocks[index]),
              ),
              child: _buildBlock(blocks[index], base, heading, linkStyle),
            ),
        ],
      ),
    );
  }

  double _gapBefore(BodyTextBlock block) => switch (block) {
    BodyHeading() => 14,
    BodyBullet() => 4,
    BodyParagraph() => 12,
  };

  Widget _buildBlock(
    BodyTextBlock block,
    TextStyle base,
    TextStyle heading,
    TextStyle linkStyle,
  ) {
    switch (block) {
      case BodyBullet():
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('•', style: base),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(
                TextSpan(style: base, children: _spans(block.text, linkStyle)),
              ),
            ),
          ],
        );
      case BodyHeading():
        return Text.rich(
          TextSpan(style: heading, children: _spans(block.text, linkStyle)),
        );
      case BodyParagraph():
        return Text.rich(
          TextSpan(style: base, children: _spans(block.text, linkStyle)),
        );
    }
  }

  List<InlineSpan> _spans(String text, TextStyle linkStyle) {
    final spans = <InlineSpan>[];
    var index = 0;
    for (final match in _urlPattern.allMatches(text)) {
      final url = _trimTrailing(match.group(0)!);
      if (url.isEmpty) continue;
      if (match.start > index) {
        spans.add(TextSpan(text: text.substring(index, match.start)));
      }
      spans.add(
        TextSpan(text: url, style: linkStyle, recognizer: _recognizerFor(url)),
      );
      index = match.start + url.length;
    }
    if (index < text.length) {
      spans.add(TextSpan(text: text.substring(index)));
    }
    return spans;
  }

  /// 地址后面紧跟的英文标点不属于地址。
  String _trimTrailing(String url) {
    var end = url.length;
    while (end > 0 && '.,;:!?\'"'.contains(url[end - 1])) {
      end--;
    }
    return url.substring(0, end);
  }
}
