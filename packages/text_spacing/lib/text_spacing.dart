import 'package:flutter/widgets.dart';

/// 在汉字与拉丁字母、数字交界处增加八分之一字号的排版留白。
abstract final class TextSpacing {
  static final _ideograph = RegExp(
    r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]',
    unicode: true,
  );
  static final _western = RegExp(r'[\p{Script=Latin}\p{Nd}]', unicode: true);
  static int _script(String character, TextStyle style) {
    final family = style.fontFamily?.toLowerCase() ?? '';
    if (family.contains('mono') || family.contains('courier')) return 0;
    final code = character.runes.first;
    if (code >= 0xff00 && code <= 0xffef) return 0;
    if (_ideograph.matchAsPrefix(character) != null) return 1;
    if (_western.matchAsPrefix(character) != null) return 2;
    return 0;
  }

  static TextSpan span({
    required String text,
    required TextStyle style,
    TextScaler textScaler = TextScaler.noScaling,
  }) =>
      apply(
            TextSpan(text: text, style: style),
            style: style,
            textScaler: textScaler,
          )
          as TextSpan;

  static InlineSpan apply(
    InlineSpan source, {
    required TextStyle style,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final text = source.toPlainText(includeSemanticsLabels: false);
    if (!_ideograph.hasMatch(text) || !_western.hasMatch(text)) return source;
    final runs = <_SpacingRun>[];
    final characters = <_SpacingCharacter?>[];
    void collect(InlineSpan span, TextStyle parent) {
      if (span is! TextSpan || span.semanticsLabel != null) {
        characters.add(null);
        return;
      }
      final effective = parent.merge(span.style);
      final text = span.text;
      if (text != null && text.isNotEmpty) {
        final run = _SpacingRun(effective);
        runs.add(run);
        var offset = 0;
        for (final character in text.characters) {
          characters.add(
            _SpacingCharacter(
              run,
              offset,
              character.length,
              _script(character, effective),
            ),
          );
          offset += character.length;
        }
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        collect(child, effective);
      }
    }

    collect(source, style);
    var changed = false;
    for (var i = 1; i < characters.length; i++) {
      final left = characters[i - 1];
      final right = characters[i];
      if (left == null ||
          right == null ||
          left.script == 0 ||
          right.script == 0 ||
          left.script == right.script) {
        continue;
      }
      final chinese = left.script == 1 ? left : right;
      left.run.gaps[left.offset] = (
        left.length,
        textScaler.scale(chinese.run.style.fontSize ?? 16) / 8,
      );
      changed = true;
    }
    if (!changed) return source;

    var runIndex = 0;
    InlineSpan rebuild(InlineSpan span) {
      if (span is! TextSpan || span.semanticsLabel != null) return span;
      final text = span.text;
      final run = text != null && text.isNotEmpty ? runs[runIndex++] : null;
      final children = [
        for (final child in span.children ?? const <InlineSpan>[])
          rebuild(child),
      ];
      if (run == null || run.gaps.isEmpty) {
        return _copy(span, text: text, style: span.style, children: children);
      }
      final pieces = <InlineSpan>[];
      var offset = 0;
      for (final entry in run.gaps.entries) {
        if (entry.key > offset) {
          pieces.add(_copy(span, text: text!.substring(offset, entry.key)));
        }
        final end = entry.key + entry.value.$1;
        pieces.add(
          _copy(
            span,
            text: text!.substring(entry.key, end),
            style: TextStyle(
              letterSpacing: (run.style.letterSpacing ?? 0) + entry.value.$2,
            ),
          ),
        );
        offset = end;
      }
      if (offset < text!.length) {
        pieces.add(_copy(span, text: text.substring(offset)));
      }
      return _copy(span, style: span.style, children: [...pieces, ...children]);
    }

    return rebuild(source);
  }

  static TextSpan _copy(
    TextSpan source, {
    String? text,
    TextStyle? style,
    List<InlineSpan>? children,
  }) => TextSpan(
    text: text,
    style: style,
    children: children,
    recognizer: source.recognizer,
    mouseCursor: source.mouseCursor,
    onEnter: source.onEnter,
    onExit: source.onExit,
    semanticsLabel: source.semanticsLabel,
    semanticsIdentifier: source.semanticsIdentifier,
    locale: source.locale,
    spellOut: source.spellOut,
  );
}

class _SpacingRun {
  _SpacingRun(this.style);
  final TextStyle style;
  final gaps = <int, (int, double)>{};
}

class _SpacingCharacter {
  const _SpacingCharacter(this.run, this.offset, this.length, this.script);
  final _SpacingRun run;
  final int offset;
  final int length;
  final int script;
}

class AutoSpacingText extends Text {
  const AutoSpacingText(
    super.data, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
  });

  const AutoSpacingText.rich(
    super.textSpan, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
  }) : super.rich();

  @override
  Widget build(BuildContext context) {
    final source = textSpan ?? TextSpan(text: data);
    final spaced = TextSpacing.apply(
      source,
      style: DefaultTextStyle.of(context).style.merge(style),
      textScaler: textScaler ?? MediaQuery.textScalerOf(context),
    );
    if (identical(spaced, source)) return super.build(context);
    return Text.rich(
      spaced,
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      semanticsIdentifier: semanticsIdentifier,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

class AutoSpacingTextEditingController extends TextEditingController {
  AutoSpacingTextEditingController({super.text});
  AutoSpacingTextEditingController.fromValue(super.value) : super.fromValue();

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) =>
      TextSpacing.apply(
            super.buildTextSpan(
              context: context,
              style: style,
              withComposing: withComposing,
            ),
            style: DefaultTextStyle.of(context).style.merge(style),
            textScaler: MediaQuery.textScalerOf(context),
          )
          as TextSpan;
}
