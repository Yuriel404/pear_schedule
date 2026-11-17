import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/data/schedule_data.dart';
import 'package:njust_schedule/widgets/schedule_time_axis.dart';

/// 课表的纵向不是线性时间轴：每节等高，节与节之间的空档被压缩。
///
/// 这组测试钉住三件事：
/// 1. 空档**默认不留白**——没有东西要落进去时，留白只是白压矮每一节；
/// 2. 真的被带钟点的条目（考试）占用时才展开，展开后放得下一张卡片；
/// 3. 时刻 → 像素的换算在节内连续、在空档里单调，且与行高无关。
void main() {
  const rowHeight = 100.0;
  final sectionUnits = [for (final _ in scheduleTimes) 1.0];

  /// 空档索引：4 = 12:15→14:00 午休，9 = 18:15→19:00 晚休。
  const noonGap = 4;
  const eveningGap = 9;

  int minuteOf(String clock) => parseClockMinutes(clock)!;

  List<double> gapsWith(List<({int start, int end})> spans) =>
      gapUnitsBetweenSections(
        scheduleTimes,
        scheduleEndTimes,
        anchoredSpans: spans,
      );

  ScheduleTimeAxis buildAxis(List<double> gapUnits) => ScheduleTimeAxis.build(
    times: scheduleTimes,
    endTimes: scheduleEndTimes,
    sectionUnits: sectionUnits,
    gapUnits: gapUnits,
    rowHeight: rowHeight,
    headerHeight: 0,
  );

  group('空档留白规则', () {
    test('没有带钟点的条目时一律不留白', () {
      final gaps = gapsWith(const []);
      expect(gaps.every((value) => value == 0), isTrue);
    });

    test('块完全落在午休里：午休展开，晚休不受影响', () {
      final gaps = gapsWith([
        (start: minuteOf('12:30'), end: minuteOf('13:30')),
      ]);
      expect(gaps[noonGap], greaterThan(0));
      expect(gaps[eveningGap], 0);
      expect(gaps[0], 0); // 5 分钟课间
      expect(gaps[2], 0); // 15 分钟课间
    });

    test('块跨过午休（13:30-15:30）：午休照样展开', () {
      final gaps = gapsWith([
        (start: minuteOf('13:30'), end: minuteOf('15:30')),
      ]);
      expect(gaps[noonGap], greaterThan(0));
    });

    test('块完全在节次内：任何空档都不展开', () {
      final gaps = gapsWith([
        (start: minuteOf('14:00'), end: minuteOf('15:30')),
      ]);
      expect(gaps.every((value) => value == 0), isTrue);
    });

    test('端点相接不算占用：12:15 结束的块不撑午休', () {
      final gaps = gapsWith([
        (start: minuteOf('11:00'), end: minuteOf('12:15')),
      ]);
      expect(gaps[noonGap], 0);
    });

    test('晚休同样按需展开，且高度够放一张卡片', () {
      final gaps = gapsWith([
        (start: minuteOf('18:20'), end: minuteOf('18:50')),
      ]);
      expect(gaps[eveningGap], 0.8);
      expect(gaps[noonGap], 0);
    });

    test('5 / 15 分钟课间即使被块覆盖也不展开', () {
      final gaps = gapsWith([
        (start: minuteOf('08:40'), end: minuteOf('08:55')),
      ]);
      expect(gaps[0], 0);
    });

    test('「网课」那一行没有时间，永远不会产生空档', () {
      final gaps = gapsWith([
        (start: minuteOf('21:30'), end: minuteOf('22:30')),
      ]);
      expect(gaps.last, 0);
    });
  });

  group('时刻 → 像素', () {
    test('不留白时 13:30 被压到第 6 节顶部，与 14:00 同一像素', () {
      final axis = buildAxis(gapsWith(const []));
      expect(axis.yForMinute(minuteOf('13:30')), 500);
      expect(axis.yForMinute(minuteOf('14:00')), 500);
    });

    test('午休展开后 13:30 落在留白区里，不再贴着 14:00', () {
      final axis = buildAxis(gapsWith([
        (start: minuteOf('13:30'), end: minuteOf('15:30')),
      ]));
      final section5End = axis.yForMinute(minuteOf('12:15'));
      final section6Top = axis.yForMinute(minuteOf('14:00'));
      final examStart = axis.yForMinute(minuteOf('13:30'));

      expect(section5End, 500);
      expect(section6Top, 580); // 0.8 节 = 80px
      // 13:30 在 12:15→14:00 这 105 分钟里的 75/105 处
      expect(examStart, closeTo(500 + 80 * (75 / 105), 0.01));
      expect(examStart, greaterThan(section5End));
      expect(examStart, lessThan(section6Top));
    });

    test('空档内部单调递增：12:20 < 13:30 < 14:00', () {
      final axis = buildAxis(gapsWith([
        (start: minuteOf('13:30'), end: minuteOf('15:30')),
      ]));
      expect(
        axis.yForMinute(minuteOf('12:20')),
        lessThan(axis.yForMinute(minuteOf('13:30'))),
      );
      expect(
        axis.yForMinute(minuteOf('13:30')),
        lessThan(axis.yForMinute(minuteOf('14:00'))),
      );
    });

    test('15:30 落在第 7 节内的正确比例', () {
      final axis = buildAxis(gapsWith([
        (start: minuteOf('13:30'), end: minuteOf('15:30')),
      ]));
      // 第 7 节顶 680（第 5 节 500 + 午休 80 + 第 6 节 100），
      // 14:50-15:35 共 45 分钟，15:30 在 40/45 处
      expect(
        axis.yForMinute(minuteOf('15:30')),
        closeTo(680 + 100 * (40 / 45), 0.01),
      );
    });

    test('早于第一节 / 晚于最后一节时夹到端点，不返回无意义的坐标', () {
      final axis = buildAxis(gapsWith(const []));
      expect(axis.yForMinute(minuteOf('06:00')), axis.firstOffset);
      expect(axis.yForMinute(minuteOf('23:30')), axis.lastOffset);
    });

    test('占几节高与行高无关：自适应行高用基准行高估算不会偏', () {
      final gaps = gapsWith([
        (start: minuteOf('13:30'), end: minuteOf('15:30')),
      ]);
      final byHundred = buildAxis(
        gaps,
      ).unitsBetween(minuteOf('13:30'), minuteOf('15:30'), rowHeight);
      final halfRow = ScheduleTimeAxis.build(
        times: scheduleTimes,
        endTimes: scheduleEndTimes,
        sectionUnits: sectionUnits,
        gapUnits: gaps,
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
