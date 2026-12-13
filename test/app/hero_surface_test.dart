import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/course_color_shading.dart';
import 'package:njust_schedule/data/course_color_palette.dart';

void main() {
  group('heroSurfaceFromAccent', () {
    const accents = <Color>[
      Color(0xFF9A8AE6), // 品牌紫
      Color(0xFFE53935), // 红
      Color(0xFF43A047), // 绿
      Color(0xFFFDD835), // 亮黄：最容易让白字看不清的主题色
      Color(0xFF00ACC1), // 青
    ];

    test('不同主题色产生不同 Hero 底色，不再写死紫', () {
      final results = accents
          .map((c) => heroSurfaceFromAccent(c, dark: false).toARGB32())
          .toSet();
      expect(results.length, accents.length);
    });

    test('浅色 Hero 压到白字 ≥ 4.5:1 的亮度带', () {
      for (final accent in accents) {
        final hero = heroSurfaceFromAccent(accent, dark: false);
        // 白字对比度 ≥ 4.5:1 等价于底色相对亮度 ≤ 0.1833。
        expect(
          hero.computeLuminance(),
          lessThanOrEqualTo(0.1833),
          reason: '主题色 ${accent.toARGB32().toRadixString(16)} 的 Hero 太亮，白字不达标',
        );
        expect(
          hero.computeLuminance(),
          greaterThanOrEqualTo(0.10),
          reason: '主题色 ${accent.toARGB32().toRadixString(16)} 的 Hero 太暗，品牌色被压没',
        );
        expect(onDarkCourseSurface(hero), Colors.white);
      }
    });

    test('深色 Hero 比浅色更暗，同样维持白字', () {
      for (final accent in accents) {
        final light = heroSurfaceFromAccent(accent, dark: false);
        final dark = heroSurfaceFromAccent(accent, dark: true);
        expect(dark.computeLuminance(), lessThan(light.computeLuminance()));
        expect(onDarkCourseSurface(dark), Colors.white);
      }
    });

    test('同一输入返回同一结果（幂等）', () {
      const accent = Color(0xFF9A8AE6);
      expect(
        heroSurfaceFromAccent(accent, dark: false),
        heroSurfaceFromAccent(accent, dark: false),
      );
    });

    test('课程卡片底色行为未变（目标亮度 0.085）', () {
      // 放宽二分上限不能影响课程卡片：全色板都必须仍收敛到深色带。
      for (final base in courseColorPalette) {
        final surface = darkCourseSurface(base);
        expect(
          surface.computeLuminance(),
          lessThanOrEqualTo(0.12),
          reason: '课程基准色 ${base.toARGB32().toRadixString(16)} 的深色卡跑偏',
        );
        expect(onDarkCourseSurface(surface), Colors.white);
      }
    });
  });
}
