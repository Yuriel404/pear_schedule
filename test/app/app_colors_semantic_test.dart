import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_colors.dart';
import 'package:njust_schedule/app/course_color_shading.dart';

/// WCAG 2.1 相对亮度与对比度：语义色会同时用在白卡、浅底、深底上，
/// 这里把「至少 4.5:1（正文 AA）」钉住，避免以后调色时悄悄退化。
double _luminance(Color color) {
  double channel(double value) {
    final c = value;
    return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

double _contrast(Color fg, Color bg) {
  final a = _luminance(fg);
  final b = _luminance(bg);
  final lighter = math.max(a, b);
  final darker = math.min(a, b);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  // 与 AppColors 中默认紫主题的底色保持一致。
  const white = Colors.white; // AppColors.card 浅色
  const cardSoft = Color(0xFFF7F4FF); // AppColors.cardSoft 浅色
  const pageLight = Color(0xFFF8F4FF); // 浅色页面底
  const darkCard = Color(0xFF322E48); // AppColors.card 深色
  const darkCardSoft = Color(0xFF3B3655); // AppColors.cardSoft 深色
  const darkPage = Color(0xFF2A263D); // 深色页面底

  group('语义色对比度（WCAG AA 正文 4.5:1）', () {
    test('danger 在浅色各底色上可读', () {
      for (final bg in [white, cardSoft, pageLight]) {
        expect(
          _contrast(AppColors.dangerLight, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'dangerLight on ${bg.toString()}',
        );
      }
    });

    test('danger 在深色各底色上可读（此前 #B42318 仅约 2.2:1）', () {
      for (final bg in [darkCard, darkCardSoft, darkPage]) {
        expect(
          _contrast(AppColors.dangerDark, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'dangerDark on ${bg.toString()}',
        );
      }
    });

    test('success 在浅色与深色底色上可读', () {
      for (final bg in [white, cardSoft, pageLight]) {
        expect(
          _contrast(AppColors.successLight, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'successLight on ${bg.toString()}',
        );
      }
      for (final bg in [darkCard, darkCardSoft, darkPage]) {
        expect(
          _contrast(AppColors.successDark, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'successDark on ${bg.toString()}',
        );
      }
    });

    test('warning 在浅色与深色底色上可读', () {
      for (final bg in [white, cardSoft, pageLight]) {
        expect(
          _contrast(AppColors.warningLight, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'warningLight on ${bg.toString()}',
        );
      }
      for (final bg in [darkCard, darkCardSoft, darkPage]) {
        expect(
          _contrast(AppColors.warningDark, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'warningDark on ${bg.toString()}',
        );
      }
    });
  });

  group('默认紫深色淡底（accentTint / placeholderTint）', () {
    test('深色压暗后必须配深色文字，不能落到原来的浅紫 #E9E3FF', () {
      final tint = secondarySurfaceFromAccent(
        AppColors.primary,
        dark: true,
      );
      // 分享码卡片在深色下用 textPrimary(#F7F4FF) 压在淡底上。
      expect(
        _contrast(const Color(0xFFF7F4FF), tint),
        greaterThanOrEqualTo(4.5),
        reason: 'textPrimary 应能在深色淡底上读清',
      );
      expect(
        _contrast(const Color(0xFFD2CBE8), tint),
        greaterThanOrEqualTo(4.5),
        reason: 'textSecondary 应能在深色淡底上读清',
      );
      expect(tint.computeLuminance(), lessThanOrEqualTo(0.12));
    });
  });
}
