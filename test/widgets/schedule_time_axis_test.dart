import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/data/schedule_data.dart';
import 'package:njust_schedule/widgets/schedule_time_axis.dart';

/// 课表的纵向不是线性时间轴：每节等高，节与节之间的空档被压缩。
///
/// 这组测试钉住两件事：
/// 1. 空档不要全压成 0 像素——午休 / 晚休留一小段，13:30 这类时刻才有落点；
/// 2. 时刻 → 像素的换算在节内连续、在空档里单调，且与行高无关。
void main() {
  const rowHeight = 100.0;
  final sectionUnits = [for (final _ in scheduleTimes) 1.0];
  final gapUnits = gapUnitsBetweenSections(scheduleTimes, scheduleEndTimes);

  ScheduleTimeAxis buildAxis({bool withGaps = true}) => ScheduleTimeAxis.build(
    times: scheduleTimes,
    endTimes: scheduleEndTimes,
    sectionUnits: sectionUnits,
    gapUnits: withGaps ? gapUnits : const [],
    rowHeight: rowHeight,
    headerHeight: 0,
  );

  int minuteOf(String clock) => parseClockMinutes(clock)!;

  group('空档留白规则', () {
    test('5 / 15 分钟课间不留高度', () {
      // 08:45→08:50、10:25→10:40
      expect(gapUnits[0], 0);
      expect(gapUnits[2], 0);
    });

    test('午休 105 分钟留 0.45 节，晚休 45 分钟留 0.3 节', () {
      // 12:15→14:00、18:15→19:00
      expect(gapUnits[4], 0.45);
      expect(gapUnits[9], 0.3);
    });

    test('「网课」那一行没有时间，不产生空档', () {
      expect(gapUnits.last, 0);
    });
  });

  group('时刻 → 像素', () {
    test('不留白时 13:30 被压到第 6 节顶部，与 14:00 同一像素', () {
      final axis = buildAxis(withGaps: false);
      expect(axis.yForMinute(minuteOf('13:30')), 500);
      expect(axis.yForMinute(minuteOf('14:00')), 500);
    });

    test('午休留白后 13:30 落在留白区里，不再贴着 14:00', () {
      final axis = buildAxis();
      final section5End = axis.yForMinute(minuteOf('12:15')); // 500
      final section6Top = axis.yForMinute(minuteOf('14:00')); // 545
      final examStart = axis.yForMinute(minuteOf('13:30'));

      expect(section5End, 500);
      expect(section6Top, 545);
      // 13:30 在 12:15→14:00 这 105 分钟里的 75/105 处
      expect(examStart, closeTo(500 + 45 * (75 / 105), 0.01));
      expect(examStart, greaterThan(section5End));
      expect(examStart, lessThan(section6Top));
    });

    test('空档内部单调递增：12:20 < 13:30 < 14:00', () {
      final axis = buildAxis();
      final early = axis.yForMinute(minuteOf('12:20'));
      final mid = axis.yForMinute(minuteOf('13:30'));
      final late = axis.yForMinute(minuteOf('14:00'));
      expect(early, lessThan(mid));
      expect(mid, lessThan(late));
    });

    test('15:30 落在第 7 节内的正确比例', () {
      final axis = buildAxis();
      // 第 7 节顶 645，14:50-15:35 共 45 分钟，15:30 在 40/45 处
      expect(
        axis.yForMinute(minuteOf('15:30')),
        closeTo(645 + 100 * (40 / 45), 0.01),
      );
    });

    test('早于第一节 / 晚于最后一节时夹到端点，不返回无意义的坐标', () {
      final axis = buildAxis();
      expect(axis.yForMinute(minuteOf('06:00')), axis.firstOffset);
      expect(axis.yForMinute(minuteOf('23:30')), axis.lastOffset);
    });

    test('占几节高与行高无关：自适应行高用基准行高估算不会偏', () {
      final byHundred = buildAxis().unitsBetween(
        minuteOf('13:30'),
        minuteOf('15:30'),
        rowHeight,
      );
      final halfRow = ScheduleTimeAxis.build(
        times: scheduleTimes,
        endTimes: scheduleEndTimes,
        sectionUnits: sectionUnits,
        gapUnits: gapUnits,
        rowHeight: rowHeight / 2,
        headerHeight: 0,
      ).unitsBetween(minuteOf('13:30'), minuteOf('15:30'), rowHeight / 2);
      expect(byHundred, closeTo(halfRow, 0.0001));
    });
  });

  group('时钟格式化', () {
    test('分钟数转回 HH:mm', () {
      expect(formatClockMinute(810), '13:30');
      expect(formatClockMinute(930), '15:30');
      expect(formatClockMinute(0), '00:00');
    });

    test('起止合并成区间', () {
      expect(formatClockRange(810, 930), '13:30-15:30');
    });

    test('非法时刻解析成 null，不猜一个默认值', () {
      expect(parseClockMinutes('网课'), isNull);
      expect(parseClockMinutes('25:00'), isNull);
      expect(parseClockMinutes(''), isNull);
    });
  });
}
