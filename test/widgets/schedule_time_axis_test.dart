import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/data/schedule_data.dart';
import 'package:njust_schedule/widgets/schedule_time_axis.dart';

/// 课表的纵向不是线性时间轴：每节等高，节与节之间的长空档（午休 / 晚休）
/// 会被压缩成一条带标题的格子。
///
/// 这组测试钉住四件事：
/// 1. 细条默认 0.42 节高，设成「有安排时显示」时干脆不占高度；
/// 2. 有安排时格子按半格数长高，放得下一张卡片；
/// 3. 13:00 前开始的安排贴上半格、之后的贴下半格，跨分界的占满整格；
/// 4. 时刻 → 像素的换算在节内连续、在空档里单调，且与行高无关。
void main() {
  const rowHeight = 100.0;
  final sectionUnits = [for (final _ in scheduleTimes) 1.0];

  /// 空档索引：4 = 12:15→14:00 午休，9 = 18:15→19:00 晚休。
  const noonGap = 4;
  const eveningGap = 9;

  int minuteOf(String clock) => parseClockMinutes(clock)!;

  List<double> gapsWith(
    List<({int start, int end})> spans, {
    ScheduleBreakBandDisplay display = ScheduleBreakBandDisplay.whenOccupied,
    double emptyUnits = ScheduleBreakBandMetrics.emptyUnits,
  }) {
    final bands = breakBandsBetweenSections(scheduleTimes, scheduleEndTimes);
    final units = List<double>.filled(scheduleTimes.length, 0);
    final bandUnits = breakBandUnits(
      bands,
      display: display,
      emptyUnits: emptyUnits,
      anchoredSpans: spans,
    );
    for (var index = 0; index < bands.length; index++) {
      units[bands[index].afterSection] = bandUnits[index];
    }
    return units;
  }

  ScheduleTimeAxis buildAxis(List<double> gapUnits) => ScheduleTimeAxis.build(
    times: scheduleTimes,
    endTimes: scheduleEndTimes,
    sectionUnits: sectionUnits,
    gapUnits: gapUnits,
    rowHeight: rowHeight,
    headerHeight: 0,
  );

  List<ScheduleBreakBandLayout> layoutsWith(
    List<double> gapUnits,
    List<({int start, int end})> spans, {
    double row = rowHeight,
  }) => buildBreakBandLayouts(
    times: scheduleTimes,
    endTimes: scheduleEndTimes,
    sectionUnits: sectionUnits,
    gapUnits: gapUnits,
    anchoredSpans: spans,
    rowHeight: row,
    headerHeight: 0,
  );

  group('午休 / 晚休格子的尺寸', () {
    test('长空档被识别出来并起名：午休 12:15-14:00、晚休 18:15-19:00', () {
      final bands = breakBandsBetweenSections(scheduleTimes, scheduleEndTimes);
      expect(bands.length, 2);
      expect(bands[0].afterSection, noonGap);
      expect(bands[0].label, '午休');
      expect(bands[0].startMinute, minuteOf('12:15'));
      expect(bands[0].endMinute, minuteOf('14:00'));
      // 上下半格的分界落在离中点最近的整点：13:00
      expect(bands[0].splitMinute, minuteOf('13:00'));
      expect(bands[1].afterSection, eveningGap);
      expect(bands[1].label, '晚休');
      expect(bands[1].splitMinute, (minuteOf('18:15') + minuteOf('19:00')) ~/ 2);
    });

    test('上午的长课间不再被误标成午休', () {
      final bands = breakBandsBetweenSections(
        ['09:00', '11:30', '12:00'],
        ['10:00', '11:15'],
      );
      expect(bands, hasLength(2));
      expect(bands.map((band) => band.label), ['休息', '休息']);
    });

    test('没有安排时：总是显示 → 一条细条；有安排时显示 → 完全不占高度', () {
      final always = gapsWith(
        const [],
        display: ScheduleBreakBandDisplay.always,
      );
      expect(always[noonGap], ScheduleBreakBandMetrics.emptyUnits);
      expect(always[eveningGap], ScheduleBreakBandMetrics.emptyUnits);

      final whenOccupied = gapsWith(const []);
      expect(whenOccupied.every((value) => value == 0), isTrue);
    });

    test('常驻高度可调：按传入的节高留白，越界值被夹到允许区间', () {
      expect(
        gapsWith(const [], display: ScheduleBreakBandDisplay.always,
            emptyUnits: 0.3)[noonGap],
        closeTo(0.3, 0.0001),
      );
      expect(
        gapsWith(const [], display: ScheduleBreakBandDisplay.always,
            emptyUnits: 5)[noonGap],
        ScheduleBreakBandMetrics.maxEmptyUnits,
      );
      expect(
        gapsWith(const [], display: ScheduleBreakBandDisplay.always,
            emptyUnits: 0.01)[noonGap],
        ScheduleBreakBandMetrics.minEmptyUnits,
      );
    });

    test('有安排时格子不会比细条更矮：0.94 节的半格至少撑到设定高度', () {
      final gaps = gapsWith(
        [(start: minuteOf('12:30'), end: minuteOf('12:50'))],
        display: ScheduleBreakBandDisplay.always,
        emptyUnits: 1.0,
      );
      expect(gaps[noonGap], 1.0);
    });

    test('块完全落在午休里：只有午休长高，晚休仍是细条', () {
      final gaps = gapsWith([
        (start: minuteOf('12:30'), end: minuteOf('13:30')),
      ]);
      expect(gaps[noonGap], greaterThan(ScheduleBreakBandMetrics.slotUnits));
      expect(gaps[eveningGap], 0);
      expect(gaps[0], 0); // 5 分钟课间
      expect(gaps[2], 0); // 15 分钟课间
    });

    test('块跨过午休（13:30-15:30）：午休照样长高', () {
      final gaps = gapsWith([
        (start: minuteOf('13:30'), end: minuteOf('15:30')),
      ]);
      expect(gaps[noonGap], greaterThan(0));
    });

    test('块完全在节次内：任何空档都不长高', () {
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

    test('晚休同样按需长高，且高度够放一张卡片', () {
      final gaps = gapsWith([
        (start: minuteOf('18:20'), end: minuteOf('18:50')),
      ]);
      expect(
        gaps[eveningGap],
        greaterThanOrEqualTo(ScheduleBreakBandMetrics.slotUnits),
      );
      expect(gaps[noonGap], 0);
    });

    test('5 / 15 分钟课间即使被块覆盖也不画格子', () {
      final gaps = gapsWith([
        (start: minuteOf('08:40'), end: minuteOf('08:55')),
      ]);
      expect(gaps[0], 0);
    });

    test('「网课」那一行没有时间，永远不会产生格子', () {
      final gaps = gapsWith([
        (start: minuteOf('21:30'), end: minuteOf('22:30')),
      ]);
      expect(gaps.last, 0);
    });
  });

  group('格子里的三段吸附', () {
    test('只有一条 12:30 的安排：占满唯一一行，贴上沿', () {
      final spans = [(start: minuteOf('12:30'), end: minuteOf('12:50'))];
      final layouts = layoutsWith(gapsWith(spans), spans);
      final noon = layouts.firstWhere((layout) => layout.gapIndex == noonGap);
      expect(noon.rows, 1);
      final assignment = noon.assign(
        minuteOf('12:30'),
        minuteOf('12:50'),
      );
      expect(assignment.row, 0);
      expect(assignment.span, 1);
      final slot = noon.slot(assignment.row, span: assignment.span);
      expect(slot.top, greaterThanOrEqualTo(noon.top));
      expect(slot.top, lessThan(noon.top + noon.height / 2));
    });

    test('只有一条 13:30 的安排：格子仍分两行，它落在下半格', () {
      final spans = [(start: minuteOf('13:30'), end: minuteOf('13:55'))];
      final layouts = layoutsWith(gapsWith(spans), spans);
      final noon = layouts.firstWhere((layout) => layout.gapIndex == noonGap);
      expect(noon.rows, 2);
      final assignment = noon.assign(minuteOf('13:30'), minuteOf('13:55'));
      expect(assignment.row, 1);
      expect(
        noon.slot(assignment.row).top,
        greaterThanOrEqualTo(noon.top + noon.height / 2),
      );
    });

    test('13:00 之后开始的安排贴下半格', () {
      final spans = [
        (start: minuteOf('12:30'), end: minuteOf('12:50')),
        (start: minuteOf('13:10'), end: minuteOf('13:40')),
      ];
      final layouts = layoutsWith(gapsWith(spans), spans);
      final noon = layouts.firstWhere((layout) => layout.gapIndex == noonGap);
      expect(noon.rows, 2);
      final upper = noon.assign(minuteOf('12:30'), minuteOf('12:50'));
      final lower = noon.assign(minuteOf('13:10'), minuteOf('13:40'));
      expect(upper.row, 0);
      expect(lower.row, 1);
      expect(
        noon.slot(lower.row).top,
        greaterThanOrEqualTo(noon.top + noon.height / 2),
      );
    });

    test('跨 13:00 的安排占满整格', () {
      final spans = [(start: minuteOf('12:30'), end: minuteOf('13:30'))];
      final layouts = layoutsWith(gapsWith(spans), spans);
      final noon = layouts.firstWhere((layout) => layout.gapIndex == noonGap);
      expect(noon.rows, 2);
      final assignment = noon.assign(minuteOf('12:30'), minuteOf('13:30'));
      expect(assignment.row, 0);
      expect(assignment.span, noon.rows);
    });
  });

  group('时刻 → 像素', () {
    test('不留白时 13:30 被压到第 6 节顶部，与 14:00 同一像素', () {
      final axis = buildAxis(gapsWith(const []));
      expect(axis.yForMinute(minuteOf('13:30')), 500);
      expect(axis.yForMinute(minuteOf('14:00')), 500);
    });

    test('午休长高后 13:30 落在格子里，不再贴着 14:00', () {
      final spans = [(start: minuteOf('13:30'), end: minuteOf('15:30'))];
      final gaps = gapsWith(spans);
      final axis = buildAxis(gaps);
      final section5End = axis.yForMinute(minuteOf('12:15'));
      final section6Top = axis.yForMinute(minuteOf('14:00'));
      final examStart = axis.yForMinute(minuteOf('13:30'));

      expect(section5End, 500);
      expect(section6Top, 500 + gaps[noonGap] * rowHeight);
      // 13:30 在 12:15→14:00 这 105 分钟里的 75/105 处
      expect(
        examStart,
        closeTo(section5End + gaps[noonGap] * rowHeight * (75 / 105), 0.01),
      );
      expect(examStart, greaterThan(section5End));
      expect(examStart, lessThan(section6Top));
    });

    test('空档内部单调递增：12:20 < 13:30 < 14:00', () {
      final axis = buildAxis(
        gapsWith([(start: minuteOf('13:30'), end: minuteOf('15:30'))]),
      );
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
      final gaps = gapsWith([
        (start: minuteOf('13:30'), end: minuteOf('15:30')),
      ]);
      final axis = buildAxis(gaps);
      // 第 7 节顶 = 第 5 节 500 + 午休格子 + 第 6 节 100
      final seventhTop = 500 + gaps[noonGap] * rowHeight + 100;
      // 14:50-15:35 共 45 分钟，15:30 在 40/45 处
      expect(
        axis.yForMinute(minuteOf('15:30')),
        closeTo(seventhTop + 100 * (40 / 45), 0.01),
      );
    });

    test('早于第一节 / 晚于最后一节时夹到端点，不返回无意义的坐标', () {
      final axis = buildAxis(gapsWith(const []));
      expect(axis.yForMinute(minuteOf('06:00')), axis.firstOffset);
      expect(axis.yForMinute(minuteOf('23:30')), axis.lastOffset);
    });

    test('占几节高与行高无关：自适应行高用基准行高估算不会偏', () {
      final spans = [(start: minuteOf('13:30'), end: minuteOf('15:30'))];
      final gaps = gapsWith(spans);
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
