import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/course_color_shading.dart';

/// 桌面小组件里几个常用色值，测试从 seed 派生时色相不能跑偏。
void main() {
  const accents = <Color>[
    Color(0xFF9A8AE6), // 默认紫（仅作派生输入，实际默认走写死分支）
    Color(0xFFE53935), // 红
    Color(0xFF43A047), // 绿
    Color(0xFFFDD835), // 亮黄
    Color(0xFF00ACC1), // 青
  ];

  double contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la < lb ? la : lb;
    return (hi + 0.05) / (lo + 0.05);
  }

  group('应用中心图标配色', () {
    test('底色是主题色的减淡版：更亮、更淡', () {
      for (final accent in accents) {
        final tint = appIconTintFromAccent(accent);
        expect(
          tint.computeLuminance(),
          greaterThan(accent.computeLuminance()),
          reason: '底应比 seed 亮',
        );
        final hslA = HSLColor.fromColor(accent);
        final hslT = HSLColor.fromColor(tint);
        expect(
          (hslT.hue - hslA.hue).abs().clamp(0, 360),
          lessThan(3),
          reason: '底色相应跟随 seed',
        );
      }
    });

    test('线条色是主题色的加深版：更暗、更浓', () {
      for (final accent in accents) {
        final ink = appIconInkFromAccent(accent);
        expect(
          ink.computeLuminance(),
          lessThan(accent.computeLuminance()),
          reason: '线条应比 seed 暗',
        );
        final hslA = HSLColor.fromColor(accent);
        final hslI = HSLColor.fromColor(ink);
        expect(
          (hslI.hue - hslA.hue).abs().clamp(0, 360),
          lessThan(3),
          reason: '线条色相应跟随 seed',
        );
      }
    });

    test('任意主题色下淡底 + 深线对比度 >= 3:1（图形可读）', () {
      for (final accent in accents) {
        final tint = appIconTintFromAccent(accent);
        final ink = appIconInkFromAccent(accent);
        expect(
          contrastRatio(tint, ink),
          greaterThanOrEqualTo(3.0),
          reason: '主题色 ${accent.toARGB32().toRadixString(16)} 的图标对比度不足',
        );
      }
    });

    test('不同主题色产生不同图标配色', () {
      final tints = accents
          .map((c) => appIconTintFromAccent(c).toARGB32())
          .toSet();
      final inks = accents.map((c) => appIconInkFromAccent(c).toARGB32()).toSet();
      expect(tints.length, accents.length);
      expect(inks.length, accents.length);
    });
  });

  group('统一次要色（淡底）', () {
    test('浅色模式直接复用图标底色算法，不再走 M3 primaryContainer', () {
      for (final accent in accents) {
        expect(
          secondarySurfaceFromAccent(accent, dark: false),
          appIconTintFromAccent(accent),
          reason: '淡底应与图标底色完全同源',
        );
      }
    });

    test('青色 seed 得到低饱和淡青，而不是鲜亮浅蓝', () {
      const cyan = Color(0xFF00838F);
      final surface = secondarySurfaceFromAccent(cyan, dark: false);
      final hsl = HSLColor.fromColor(surface);
      expect(hsl.saturation, lessThanOrEqualTo(0.36));
      expect(hsl.lightness, greaterThan(0.85));
      expect(
        (hsl.hue - HSLColor.fromColor(cyan).hue).abs().clamp(0, 360),
        lessThan(3),
      );
    });

    test('深色模式压到低亮度带，浅色 primary 文字仍可读', () {
      for (final accent in accents) {
        final dark = secondarySurfaceFromAccent(accent, dark: true);
        final light = secondarySurfaceFromAccent(accent, dark: false);
        expect(dark.computeLuminance(), lessThan(light.computeLuminance()));
        expect(dark.computeLuminance(), lessThanOrEqualTo(0.12));
        expect(contrastRatio(dark, Colors.white), greaterThanOrEqualTo(4.5));
      }
    });
  });

  group('扫码登录卡品牌渐变', () {
    test('渐变跟随主题色色相', () {
      for (final accent in accents) {
        final gradient = brandGradientFromAccent(accent);
        expect(gradient.length, 2);
        for (final stop in gradient) {
          expect(
            (HSLColor.fromColor(stop).hue - HSLColor.fromColor(accent).hue)
                .abs()
                .clamp(0, 360),
            lessThan(3),
            reason: '渐变色相应跟随 seed',
          );
        }
      }
    });

    test('任意主题色下渐变两端都能承载白字（对比度 >= 4.5:1）', () {
      for (final accent in accents) {
        for (final stop in brandGradientFromAccent(accent)) {
          expect(
            contrastRatio(stop, Colors.white),
            greaterThanOrEqualTo(4.5),
            reason:
                '主题色 ${accent.toARGB32().toRadixString(16)} 的渐变白字对比度不足',
          );
        }
      }
    });

    test('两端有层次且不同主题色产生不同渐变', () {
      for (final accent in accents) {
        final gradient = brandGradientFromAccent(accent);
        expect(gradient[0].computeLuminance(), lessThan(gradient[1].computeLuminance()));
      }
      final heads = accents
          .map((c) => brandGradientFromAccent(c)[0].toARGB32())
          .toSet();
      expect(heads.length, accents.length);
    });
  });
}
