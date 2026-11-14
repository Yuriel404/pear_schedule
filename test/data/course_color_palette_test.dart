import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/course_color_palette.dart';

void main() {
  test('课程配色方案保持默认映射，并能为同一课程稳定换色', () {
    final base = courseColorPalette[3];

    expect(courseColorForScheme(base, CourseColorScheme.fresh), base);
    final ocean = courseColorForScheme(base, CourseColorScheme.ocean);
    final oceanAgain = courseColorForScheme(base, CourseColorScheme.ocean);
    expect(ocean, oceanAgain);
    expect(ocean, isNot(base));

    final distinct = {
      for (final color in courseColorPalette.take(6))
        courseColorForScheme(color, CourseColorScheme.contrast),
    };
    expect(distinct.length, greaterThanOrEqualTo(5));
  });

  test('配色方案存档值可往返，未知值回落到默认', () {
    for (final scheme in CourseColorScheme.values) {
      expect(CourseColorScheme.fromStorage(scheme.storageValue), scheme);
    }
    expect(
      CourseColorScheme.fromStorage('not-a-scheme'),
      CourseColorScheme.fresh,
    );
    expect(CourseColorScheme.fromStorage(null), CourseColorScheme.fresh);
  });
}
