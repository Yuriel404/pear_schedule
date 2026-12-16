import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/window_size.dart';
import 'package:njust_schedule/widgets/schedule_wide_layout.dart';

/// 课表在大屏上的三处尺寸改动：字号上限、时间轴宽度、行高下限。
///
/// 第一组测试是**回归护栏**：手机宽度下这三处必须与改动前逐值相等。宽屏
/// 优化最容易出的事故就是在手机上也跟着变一点，而这类偏差在 review 里看不
/// 出来，只有把旧公式原样抄进测试才能钉住。
void main() {
  /// 改动前的字号算法（上限写死 15 / 12.5）。
  ({double title, double body, double meta}) legacyFontSizes(
    double dayColumnWidth,
  ) {
    final compact = dayColumnWidth < 88.0;
    final title = (dayColumnWidth * (compact ? 0.17 : 0.13))
        .clamp(compact ? 8.5 : 12.0, compact ? 12.0 : 15.0)
        .toDouble();
    final body = (dayColumnWidth * (compact ? 0.14 : 0.1))
        .clamp(compact ? 7.5 : 10.0, compact ? 10.0 : 12.5)
        .toDouble();
    return (title: title, body: body, meta: body + (compact ? 0.6 : 1.0));
  }

  /// 与 `ScheduleGrid.build` 同一套推导：时间栏按视口宽度 8% 取，
  /// 再夹到档位上限，剩下的宽度平分给七列。
  double dayColumnWidthOf(double viewportWidth) {
    final timeColumnWidth = (viewportWidth * 0.08).clamp(
      28.0,
      ScheduleWideLayout.timeAxisMaxWidth(WindowWidth.of(viewportWidth)),
    );
    return (viewportWidth - timeColumnWidth) / 7;
  }

  group('手机宽度下次字号与改动前逐值相等', () {
    for (final width in <double>[320, 360, 390, 412, 480, 560, 599]) {
      test('宽度 $width', () {
        final dayColumn = dayColumnWidthOf(width);
        final current = ScheduleGridTypography.of(
          dayColumnWidth: dayColumn,
          width: WindowWidth.of(width),
        );
        final legacy = legacyFontSizes(dayColumn);
        expect(current.title, legacy.title);
        expect(current.body, legacy.body);
        expect(current.meta, legacy.meta);
        expect(current.compact, dayColumn < 88.0);
      });
    }
  });

  group('宽屏字号上限抬高一档', () {
    test('1200 窗口（侧栏 80，视口 1120）取到 18 / 15 / 16', () {
      final dayColumn = dayColumnWidthOf(1200 - LayoutMetrics.railWidth);
      expect(dayColumn, closeTo(154.3, 0.1));
      final sizes = ScheduleGridTypography.of(
        dayColumnWidth: dayColumn,
        width: WindowWidth.large,
      );
      expect(sizes.compact, isFalse);
      expect(sizes.title, 18);
      expect(sizes.body, 15);
      expect(sizes.meta, 16);
    });

    test('列宽够大时按档位递增，不会出现档位越高字越小', () {
      var previousTitle = 0.0;
      for (final width in <double>[900, 1120, 1400, 2000]) {
        final sizes = ScheduleGridTypography.of(
          dayColumnWidth: dayColumnWidthOf(width),
          width: WindowWidth.of(width),
        );
        expect(sizes.title, greaterThanOrEqualTo(previousTitle));
        previousTitle = sizes.title;
      }
    });

    test('放大只作用于上限：列宽不足 88 时仍按紧凑档取值', () {
      final sizes = ScheduleGridTypography.of(
        dayColumnWidth: 80,
        width: WindowWidth.large,
      );
      expect(sizes.compact, isTrue);
      expect(sizes.title, 12.0);
      expect(sizes.body, 10.0);
    });
  });

  group('时间轴宽度', () {
    test('600 以下与 600-839 都是 34 上限', () {
      expect(ScheduleWideLayout.timeAxisMaxWidth(WindowWidth.compact), 34);
      expect(ScheduleWideLayout.timeAxisMaxWidth(WindowWidth.medium), 34);
    });

    test('840 以上放宽到 40', () {
      expect(ScheduleWideLayout.timeAxisMaxWidth(WindowWidth.expanded), 40);
      expect(ScheduleWideLayout.timeAxisMaxWidth(WindowWidth.large), 40);
    });
  });

  group('行高下限', () {
    test('高度不足 620 且是侧边导航时守 48', () {
      expect(
        ScheduleWideLayout.minRowHeight(WindowWidth.large, WindowHeight.short),
        48,
      );
      expect(
        ScheduleWideLayout.minRowHeight(
          WindowWidth.expanded,
          WindowHeight.short,
        ),
        48,
      );
    });

    test('高度够用时不设下限', () {
      expect(
        ScheduleWideLayout.minRowHeight(WindowWidth.large, WindowHeight.normal),
        0,
      );
      expect(
        ScheduleWideLayout.minRowHeight(
          WindowWidth.expanded,
          WindowHeight.tall,
        ),
        0,
      );
    });

    test('窄窗口不设下限：底栏浮在内容上方，内容变长会藏掉最后一节', () {
      expect(
        ScheduleWideLayout.minRowHeight(
          WindowWidth.compact,
          WindowHeight.short,
        ),
        0,
      );
      // 600-839 已经是侧边导航（横屏手机、平板竖屏），没有浮在内容上的底栏，
      // 这一档要守下限。
      expect(
        ScheduleWideLayout.minRowHeight(WindowWidth.medium, WindowHeight.short),
        48,
      );
    });

    test('一屏显示在侧边导航矮窗口里只守 32，给 12 节留出一屏空间', () {
      expect(
        ScheduleWideLayout.minRowHeightForOneScreen(
          WindowWidth.large,
          WindowHeight.short,
        ),
        32,
      );
      expect(
        ScheduleWideLayout.minRowHeightForOneScreen(
          WindowWidth.large,
          WindowHeight.normal,
        ),
        0,
      );
      expect(
        ScheduleWideLayout.minRowHeightForOneScreen(
          WindowWidth.compact,
          WindowHeight.short,
        ),
        0,
      );
    });
  });
}
