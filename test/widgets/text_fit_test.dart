import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/text_fit.dart';

const _style = TextStyle(fontSize: 14, height: 1.28, fontWeight: FontWeight.w700);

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
        measureNeededLines(text: '体育', style: _style, maxWidth: 100, textScaler: scaler),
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
        measureNeededLines(text: '', style: _style, maxWidth: 100, textScaler: scaler),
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
      final bigLineHeight = measureLineHeight(style: _style, textScaler: bigScaler);
      final lines = resolveTextLines(
        text: '毛泽东思想和中国特色社会主义理论体系概论',
        style: _style,
        maxWidth: 60,
        availableHeight: bigLineHeight * 2,
        textScaler: bigScaler,
        lineHeight: bigLineHeight,
      );
      expect(lines, lessThanOrEqualTo(2));
      expect(lines * bigLineHeight, lessThanOrEqualTo(bigLineHeight * 2 + 0.001));
    });
  });
}
