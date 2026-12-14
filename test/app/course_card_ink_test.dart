import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/course_color_shading.dart';

/// WCAG 2.1 相对亮度与对比度。
double _luminance(Color color) {
  double channel(double value) =>
      value <= 0.03928 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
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
  // 覆盖内置配色集里最亮/最暗/最饱和的几类柔和色，外加用户可能自选的
  // 深色底与纯白/纯黑，验证 `courseCardInk` 的自动选色在两端都达标。
  const surfaces = <Color>[
    Color(0xFF8FD3C7),
    Color(0xFF8DB6F7),
    Color(0xFFB8E1FF),
    Color(0xFFF4A7A7),
    Color(0xFFF3C969),
    Color(0xFFB8A8F5),
    Color(0xFFC7A8EF),
    Color(0xFF30264C),
    Color(0xFF111111),
    Color(0xFFFFFFFF),
  ];

  test('课程卡正文墨色在任意卡片底色上 ≥4.5:1', () {
    for (final surface in surfaces) {
      expect(
        _contrast(courseCardInk(surface), surface),
        greaterThanOrEqualTo(4.5),
        reason: 'courseCardInk on ${surface.toString()}',
      );
    }
  });

  test('课程卡副行墨色在任意卡片底色上 ≥4.5:1', () {
    for (final surface in surfaces) {
      final ink = courseCardMutedInk(surface);
      // 深色卡上的 84% 白会与底色混合，按混合后的实际颜色算对比度。
      final rendered = Color.alphaBlend(ink, surface);
      expect(
        _contrast(rendered, surface),
        greaterThanOrEqualTo(4.5),
        reason: 'courseCardMutedInk on ${surface.toString()}',
      );
    }
  });
}
