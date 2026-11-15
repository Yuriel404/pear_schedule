import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/course_color_shading.dart';
import 'package:njust_schedule/data/course_color_palette.dart';
import 'package:njust_schedule/data/course_color_sets.dart';
import 'package:njust_schedule/models/course_color_override.dart';

void main() {
  group('配色集解析', () {
    test('默认配色集直接返回基准色，不做任何映射', () {
      for (final color in courseColorPalette) {
        expect(courseColorInSet(color, builtInCourseColorSets.first), color);
      }
    });

    test('同一基准色在同一集合里稳定换色，且不等于基准色', () {
      final base = courseColorPalette[3];
      final ocean = resolveCourseColorSet(builtInCourseColorSets, 'ocean');
      final first = courseColorInSet(base, ocean);
      final again = courseColorInSet(base, ocean);
      expect(first, again);
      expect(first, isNot(base));
    });

    test('任意长度集合都能解析，不会越界', () {
      const tiny = CourseColorSet(
        id: 'user:tiny',
        label: '三色',
        colors: [Color(0xFF111111), Color(0xFF222222), Color(0xFF333333)],
      );
      for (final color in courseColorPalette) {
        expect(() => courseColorInSet(color, tiny), returnsNormally);
      }
      // 40 个基准色落到 3 色集合里，最多只有 3 种结果。
      final produced = {
        for (final color in courseColorPalette) courseColorInSet(color, tiny),
      };
      expect(produced.length, 3);
    });

    test('未知 id 回落到默认配色集', () {
      expect(
        resolveCourseColorSet(builtInCourseColorSets, 'no-such-set').id,
        defaultCourseColorSetId,
      );
      expect(
        resolveCourseColorSet(builtInCourseColorSets, null).id,
        defaultCourseColorSetId,
      );
    });

    test('颜色代码可读写，接受 # 前缀和三位缩写', () {
      expect(formatHexColor(const Color(0xFFA8DADC)), 'A8DADC');
      expect(formatHexColor(const Color(0xFF0A0B0C)), '0A0B0C');

      expect(parseHexColor('#A8DADC'), const Color(0xFFA8DADC));
      expect(parseHexColor('a8dadc'), const Color(0xFFA8DADC));
      expect(parseHexColor(' #a8dadc '), const Color(0xFFA8DADC));
      // 三位缩写按 CSS 规则展开：ABC -> AABBCC。
      expect(parseHexColor('#ABC'), const Color(0xFFAABBCC));

      expect(parseHexColor(''), isNull);
      expect(parseHexColor('#12345'), isNull);
      expect(parseHexColor('GGGGGG'), isNull);
      expect(parseHexColor('#1234567'), isNull);

      // 往返稳定：任意色值写出去再读回来不能漂移。
      for (final color in courseColorPalette) {
        expect(parseHexColor(formatHexColor(color)), color);
      }
    });

    test('配色集 JSON 往返，坏数据返回 null 而不是抛错', () {
      const set = CourseColorSet(
        id: 'user:1',
        label: '测试',
        colors: [Color(0xFF8FD3C7), Color(0xFFF6C177)],
      );
      final restored = CourseColorSet.fromJson(set.toJson());
      expect(restored, isNotNull);
      expect(restored!.label, '测试');
      expect(restored.colors, set.colors);
      expect(restored.builtIn, isFalse);

      expect(CourseColorSet.fromJson('not-a-map'), isNull);
      expect(CourseColorSet.fromJson({'id': 'x'}), isNull);
      expect(CourseColorSet.fromJson({'id': 'x', 'colors': []}), isNull);
    });
  });

  group('课程颜色作用域', () {
    test('三级键互不冲突，且身份键里的分隔符不会破坏解析', () {
      const identity = 'name:remote:数据结构|实验:张老师';
      final courseKey = courseColorOverrideKey(
        identity: identity,
        scope: CourseColorScope.course,
      );
      final weekKey = courseColorOverrideKey(
        identity: identity,
        scope: CourseColorScope.week,
        week: 3,
      );
      final instanceKey = courseColorOverrideKey(
        identity: identity,
        scope: CourseColorScope.instance,
        week: 3,
        dayIndex: 1,
        startSection: 2,
      );
      expect({courseKey, weekKey, instanceKey}.length, 3);
      // 身份键永远在最后一段，去掉前缀后能原样还原。
      expect(courseKey.substring(2), identity);
      expect(weekKey.endsWith('|$identity'), isTrue);
      expect(instanceKey.endsWith('|$identity'), isTrue);
    });

    test('缺少定位信息时抛错，由调用方吞掉', () {
      expect(
        () => courseColorOverrideKey(
          identity: 'code:A',
          scope: CourseColorScope.week,
        ),
        throwsArgumentError,
      );
      expect(
        () => courseColorOverrideKey(
          identity: 'code:A',
          scope: CourseColorScope.instance,
          week: 1,
        ),
        throwsArgumentError,
      );
    });

    test('旧存档（裸身份键）迁移成 course 作用域', () {
      final migrated = migrateLegacyCourseColorOverrides({
        'code:A': 0xFF8FD3C7,
        'c|code:B': 0xFFF6C177,
      });
      expect(migrated['c|code:A'], 0xFF8FD3C7);
      expect(migrated['c|code:B'], 0xFFF6C177);
      expect(resolveCourseColorOverrideValue(migrated, 'code:A'), 0xFF8FD3C7);
    });

    test('优先级：这一次 > 这一周 > 这门课', () {
      final overrides = {
        courseColorOverrideKey(
          identity: 'code:A',
          scope: CourseColorScope.course,
        ): 1,
        courseColorOverrideKey(
          identity: 'code:A',
          scope: CourseColorScope.week,
          week: 4,
        ): 2,
        courseColorOverrideKey(
          identity: 'code:A',
          scope: CourseColorScope.instance,
          week: 4,
          dayIndex: 0,
          startSection: 1,
        ): 3,
      };
      expect(
        resolveCourseColorOverrideValue(
          overrides,
          'code:A',
          week: 4,
          dayIndex: 0,
          startSection: 1,
        ),
        3,
      );
      expect(
        resolveCourseColorOverrideValue(
          overrides,
          'code:A',
          week: 4,
          dayIndex: 0,
          startSection: 5,
        ),
        2,
      );
      expect(resolveCourseColorOverrideValue(overrides, 'code:A', week: 9), 1);
      expect(resolveCourseColorOverrideValue(overrides, 'code:A'), 1);
      expect(resolveCourseColorOverrideValue(overrides, 'code:B'), isNull);
    });
  });

  group('深色模式底色', () {
    test('任意色值都落在可读的亮度带里', () {
      final samples = [
        ...courseColorPalette,
        const Color(0xFF000000),
        const Color(0xFFFFFFFF),
        const Color(0xFFFF0000),
        const Color(0xFF00FF00),
        const Color(0xFF0000FF),
      ];
      for (final color in samples) {
        final surface = darkCourseSurface(color);
        expect(
          surface.computeLuminance(),
          inInclusiveRange(0.06, 0.115),
          reason: '色值 ${color.toARGB32().toRadixString(16)} 的深色底亮度越界',
        );
        // 白字对比度至少 4.5:1（WCAG AA 正文标准）。
        final contrast = 1.05 / (surface.computeLuminance() + 0.05);
        expect(contrast, greaterThan(4.5));
      }
    });

    test('同一色值重复调用结果一致（有缓存也保证幂等）', () {
      const color = Color(0xFF8FD3C7);
      expect(darkCourseSurface(color), darkCourseSurface(color));
    });
  });
}
