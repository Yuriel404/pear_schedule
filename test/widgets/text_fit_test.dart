import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/text_fit.dart';

const _style = TextStyle(
  fontSize: 14,
  height: 1.28,
  fontWeight: FontWeight.w700,
);

void main() {
  const lineHeight = 17.92; // 14 * 1.28
  const scaler = TextScaler.noScaling;

  group('measureLineHeight', () {
    test('行高落在字号与「字号 × height」的合理区间内', () {
      // 字形度量（ascent/descent）会让实测行高与 fontSize × height 有零点几
      // 像素的差异，这里只断言量级，避免把字体度量写死进测试。
      final height = measureLineHeight(style: _style, textScaler: scaler);
      expect(height, greaterThan(_style.fontSize!));
      expect(height, lessThan(_style.fontSize! * _style.height! + 1));
      // 与 resolveTextLines 共用同一份行高：重复测量结果必须一致。
      expect(measureLineHeight(style: _style, textScaler: scaler), height);
    });

    test('字体缩放会等比放大行高', () {
      final base = measureLineHeight(style: _style, textScaler: scaler);
      final scaled = measureLineHeight(
        style: _style,
        textScaler: const TextScaler.linear(2),
      );
      expect(scaled, closeTo(base * 2, 0.6));
    });
  });

  group('measureNeededLines', () {
    test('短文本一行', () {
      expect(
        measureNeededLines(
          text: '体育',
          style: _style,
          maxWidth: 100,
          textScaler: scaler,
        ),
        1,
      );
    });

    test('宽度不足时折行，行数随宽度变化', () {
      const text = '毛泽东思想和中国特色社会主义理论体系概论';
      final wide = measureNeededLines(
        text: text,
        style: _style,
        maxWidth: 600,
        textScaler: scaler,
      );
      final narrow = measureNeededLines(
        text: text,
        style: _style,
        maxWidth: 60,
        textScaler: scaler,
      );
      expect(wide, lessThan(narrow));
      expect(narrow, greaterThan(3));
    });

    test('空文本按一行处理', () {
      expect(
        measureNeededLines(
          text: '',
          style: _style,
          maxWidth: 100,
          textScaler: scaler,
        ),
        1,
      );
    });
  });

  group('resolveTextLines', () {
    test('空间充足：行数 = 文本实际需要行数，不省略', () {
      const text = '毛泽东思想和中国特色社会主义理论体系概论';
      final lines = resolveTextLines(
        text: text,
        style: _style,
        maxWidth: 60,
        availableHeight: lineHeight * 10,
        textScaler: scaler,
        lineHeight: lineHeight,
      );
      final needed = measureNeededLines(
        text: text,
        style: _style,
        maxWidth: 60,
        textScaler: scaler,
      );
      expect(lines, needed);
      // 这是本次改进的关键：不再被固定 3 行截断。
      expect(lines, greaterThan(3));
      expect(
        needsEllipsis(
          text: text,
          style: _style,
          maxWidth: 60,
          textScaler: scaler,
          lines: lines,
        ),
        isFalse,
      );
    });

    test('空间不足：行数 = 可容纳行数，整行省略而不是半截', () {
      const text = '毛泽东思想和中国特色社会主义理论体系概论';
      final lines = resolveTextLines(
        text: text,
        style: _style,
        maxWidth: 60,
        availableHeight: lineHeight * 2,
        textScaler: scaler,
        lineHeight: lineHeight,
      );
      expect(lines, 2);
      // 占用高度恰好两行，不会出现第三行的半截文字。
      expect(lines * lineHeight, lessThanOrEqualTo(lineHeight * 2 + 0.001));
      expect(
        needsEllipsis(
          text: text,
          style: _style,
          maxWidth: 60,
          textScaler: scaler,
          lines: lines,
        ),
        isTrue,
      );
    });

    test('高度不足一行时兜底为 1 行（由调用方裁剪兜底）', () {
      final lines = resolveTextLines(
        text: '高等数学',
        style: _style,
        maxWidth: 100,
        availableHeight: lineHeight * 0.4,
        textScaler: scaler,
        lineHeight: lineHeight,
      );
      expect(lines, 1);
    });

    test('高度刚好 2.9 行时按 2 行显示（floor，不越界）', () {
      final lines = resolveTextLines(
        text: '毛泽东思想和中国特色社会主义理论体系概论',
        style: _style,
        maxWidth: 60,
        availableHeight: lineHeight * 2.9,
        textScaler: scaler,
        lineHeight: lineHeight,
      );
      expect(lines, 2);
    });

    test('maxLines 只在极端场景生效（紧凑模式软上限）', () {
      const text = '毛泽东思想和中国特色社会主义理论体系概论';
      final lines = resolveTextLines(
        text: text,
        style: _style,
        maxWidth: 60,
        availableHeight: lineHeight * 10,
        textScaler: scaler,
        lineHeight: lineHeight,
        maxLines: 5,
      );
      expect(lines, 5);
    });

    test('字体放大后行数自动减少，不溢出', () {
      const bigScaler = TextScaler.linear(2);
      final bigLineHeight = measureLineHeight(
        style: _style,
        textScaler: bigScaler,
      );
      final lines = resolveTextLines(
        text: '毛泽东思想和中国特色社会主义理论体系概论',
        style: _style,
        maxWidth: 60,
        availableHeight: bigLineHeight * 2,
        textScaler: bigScaler,
        lineHeight: bigLineHeight,
      );
      expect(lines, lessThanOrEqualTo(2));
      expect(
        lines * bigLineHeight,
        lessThanOrEqualTo(bigLineHeight * 2 + 0.001),
      );
    });
  });

  group('fitCardTextWidth', () {
    const basePaddingH = 5.0;
    const minPaddingH = 2.0;

    // 单个字的宽度：测试环境字体是等宽的，用「整串宽度 ÷ 字数」得到，
    // 避免把字体度量写死进测试（换了字体用例仍成立）。
    double charWidth(String text) =>
        measureTextWidth(text: text, style: _style, textScaler: scaler) /
        text.runes.length;

    test('只差不到一个字时收窄内边距，把课程名挤回当前行', () {
      const title = '高等数学';
      final unit = charWidth(title);
      // 4 个字只给 3.8 个字宽：第 4 个字被挤到下一行——正是用户报的场景。
      final cardWidth = 3.8 * unit + basePaddingH * 2;
      expect(
        measureNeededLines(
          text: title,
          style: _style,
          maxWidth: cardWidth - basePaddingH * 2,
          textScaler: scaler,
        ),
        2,
      );

      final fit = fitCardTextWidth(
        cardWidth: cardWidth,
        basePaddingH: basePaddingH,
        minPaddingH: minPaddingH,
        texts: const [FittedText(text: title, style: _style)],
        textScaler: scaler,
      );

      // 内边距确实收窄了，但没有收到下限以下。
      expect(fit.paddingH, lessThan(basePaddingH));
      expect(fit.paddingH, greaterThanOrEqualTo(minPaddingH));
      // 文本宽度与内边距始终自洽：卡片宽度 = 文本宽度 + 两侧内边距。
      expect(fit.paddingH, closeTo((cardWidth - fit.textWidth) / 2, 0.001));
      // 关键：换来的是**少一行**，而不是白挤内边距。
      expect(
        measureNeededLines(
          text: title,
          style: _style,
          maxWidth: fit.textWidth,
          textScaler: scaler,
        ),
        1,
      );
    });

    test('本来一行就放得下：不动内边距', () {
      final fit = fitCardTextWidth(
        cardWidth: 200,
        basePaddingH: basePaddingH,
        minPaddingH: minPaddingH,
        texts: const [FittedText(text: '体育', style: _style)],
        textScaler: scaler,
      );
      expect(fit.paddingH, basePaddingH);
      expect(fit.textWidth, 200 - basePaddingH * 2);
    });

    test('文本明显过长：收到下限也少不了一行，保持原样', () {
      final fit = fitCardTextWidth(
        cardWidth: 60,
        basePaddingH: basePaddingH,
        minPaddingH: minPaddingH,
        texts: const [FittedText(text: '毛泽东思想和中国特色社会主义理论体系概论', style: _style)],
        textScaler: scaler,
      );
      expect(fit.paddingH, basePaddingH);
      expect(fit.textWidth, 60 - basePaddingH * 2);
    });

    test('课程名与教室行共用宽度：教室行因此少一行也值得收窄', () {
      const title = '高等数学';
      const location = '第四教学楼';
      final unit = charWidth(location);
      // 课程名 4 个字一行放得下；教室行 5 个字差一点点。
      final cardWidth = 4.5 * unit + 8.0 * 2;
      final fit = fitCardTextWidth(
        cardWidth: cardWidth,
        basePaddingH: 8.0,
        minPaddingH: minPaddingH,
        texts: const [
          FittedText(text: title, style: _style),
          FittedText(text: location, style: _style),
        ],
        textScaler: scaler,
      );
      expect(fit.paddingH, lessThan(8.0));
      expect(
        measureNeededLines(
          text: location,
          style: _style,
          maxWidth: fit.textWidth,
          textScaler: scaler,
        ),
        1,
      );
    });
  });

  group('allocateSingleLineTitleWidth', () {
    test('分组名放得下时拿够自己的宽度，剩下的全给课程名', () {
      final widths = allocateSingleLineTitleWidth(
        fullWidth: 100,
        groupWidth: 30,
        minSubjectWidth: 10,
      );
      expect(widths.group, 30);
      expect(widths.subject, 70);
    });

    test('分组名比整行还宽时，最多压到给课程名留一个字', () {
      final widths = allocateSingleLineTitleWidth(
        fullWidth: 100,
        groupWidth: 140,
        minSubjectWidth: 10,
      );
      expect(widths.group, 90);
      expect(widths.subject, 10);
    });

    test('整行比「一个字」还窄时不倒扣，分组名让出全部宽度', () {
      final widths = allocateSingleLineTitleWidth(
        fullWidth: 8,
        groupWidth: 30,
        minSubjectWidth: 10,
      );
      expect(widths.group, 0);
      expect(widths.subject, 8);
    });

    test('宽度为 0 时不产生负数', () {
      final widths = allocateSingleLineTitleWidth(
        fullWidth: 0,
        groupWidth: 30,
        minSubjectWidth: 10,
      );
      expect(widths.subject, 0);
      expect(widths.group, 0);
    });
  });
}
