import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/course_color_shading.dart';

double _luminance(Color color) {
  double channel(double value) => value <= 0.03928
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

double _contrast(Color fg, Color bg) {
  final a = _luminance(fg);
  final b = _luminance(bg);
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

void main() {
  const lightCards = <Color>[
    Color(0xFF8FD3C7),
    Color(0xFF8DB6F7),
    Color(0xFFB8E1FF),
    Color(0xFFF4A7A7),
    Color(0xFFF3C969),
    Color(0xFFB8A8F5),
    Color(0xFFC7A8EF),
    Color(0xFFFFFFFF),
  ];
  const darkCards = <Color>[
    Color(0xFF30264C),
    Color(0xFF1F2937),
    Color(0xFF111111),
  ];

  test('桌面宽屏底色保留色相、压低饱和度并抬高浅色明度', () {
    for (final base in lightCards) {
      final surface = desktopCourseSurface(base, dark: false);
      final baseHsl = HSLColor.fromColor(base);
      final hsl = HSLColor.fromColor(surface);
      // 从 HSL 转回 8 位颜色再取回会有量化误差，阈值留一点余量。
      expect(hsl.saturation, lessThanOrEqualTo(0.32));
      expect(hsl.lightness, greaterThanOrEqualTo(0.83));
      // 白色没有色相，其余颜色应保持接近原色相，不能变成同一片灰。
      if (baseHsl.saturation > 0.1) {
        final hueGap = (hsl.hue - baseHsl.hue).abs();
        expect(math.min(hueGap, 360 - hueGap), lessThan(3.0));
      }
    }
  });

  test('深色卡的低饱和表面仍保持深色', () {
    for (final base in darkCards) {
      final surface = desktopCourseSurface(base, dark: true);
      expect(HSLColor.fromColor(surface).saturation, lessThanOrEqualTo(0.321));
      expect(_luminance(surface), lessThan(0.2));
    }
  });

  test('左侧 3px 指示条对浅色和深色卡都有足够对比', () {
    for (final base in lightCards) {
      final surface = desktopCourseSurface(base, dark: false);
      expect(
        _contrast(desktopCourseIndicator(surface), surface),
        greaterThanOrEqualTo(3.0),
        reason: 'indicator on light $base',
      );
    }
    for (final base in darkCards) {
      final surface = desktopCourseSurface(base, dark: true);
      expect(
        _contrast(desktopCourseIndicator(surface), surface),
        greaterThanOrEqualTo(3.0),
        reason: 'indicator on dark $base',
      );
    }
  });
}
