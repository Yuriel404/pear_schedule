import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/section_clock.dart';

void main() {
  group('SectionClock 钟点换算', () {
    test('第 1 节的起止', () {
      expect(SectionClock.startMinuteOf(0), 8 * 60);
      expect(SectionClock.endMinuteOf(0), 8 * 60 + 45);
    });

    test('对齐整节的区间覆盖节次不变', () {
      // 08:00-09:35 正好是第 1-2 节。
      final range = SectionClock.rangeFor(8 * 60, 9 * 60 + 35);
      expect(range.startSection, 0);
      expect(range.sectionCount, 2);
    });

    test('任意时刻按覆盖范围折算节次', () {
      // 10:05 落在第 3 节中间，11:40 落在第 5 节中间。
      final range = SectionClock.rangeFor(10 * 60 + 5, 11 * 60 + 40);
      expect(range.startSection, 2);
      expect(range.sectionCount, 3);
    });

    test('起点落在午休空档时记到下一节', () {
      // 12:30 在 12:15 与 14:00 之间，空档里没有节次。
      final range = SectionClock.rangeFor(12 * 60 + 30, 13 * 60 + 30);
      expect(range.startSection, 5);
      expect(range.sectionCount, 1);
    });

    test('网课行没有钟点', () {
      final online = SectionClock.lastTimedIndex + 1;
      expect(SectionClock.hasClock(online), isFalse);
      expect(SectionClock.startMinuteOf(online), isNull);
      expect(SectionClock.endMinuteOf(online), isNull);
      expect(SectionClock.rangeText(online, 1), SectionClock.onlineLabel);
    });

    test('越界下标按无钟点处理，不抛异常', () {
      expect(SectionClock.hasClock(-1), isFalse);
      expect(SectionClock.hasClock(99), isFalse);
      expect(SectionClock.startMinuteOf(99), isNull);
    });

    test('节次区间文本：单节与多节', () {
      expect(SectionClock.rangeText(0, 1), '第 1 节');
      expect(SectionClock.rangeText(2, 2), '第 3-4 节');
      expect(SectionClock.rangeText(1, 11), '第 2-12 节');
    });

    test('钟点区间文本', () {
      expect(SectionClock.clockText(10 * 60 + 5, 11 * 60 + 40), '10:05-11:40');
    });

    test('时长文本', () {
      expect(SectionClock.durationText(45), '45 分钟');
      expect(SectionClock.durationText(105), '1 小时 45 分');
      expect(SectionClock.durationText(120), '2 小时');
    });

    test('时刻格式化补零', () {
      expect(SectionClock.formatMinute(8 * 60), '08:00');
      expect(SectionClock.formatMinute(14 * 60 + 5), '14:05');
    });

    test('sectionAtMinute：节内取本节，课间取下一节', () {
      expect(SectionClock.sectionAtMinute(8 * 60), 0);
      expect(SectionClock.sectionAtMinute(10 * 60 + 5), 2);
      // 10:25-10:40 是课间，下一节从 10:40 开始。
      expect(SectionClock.sectionAtMinute(10 * 60 + 30), 3);
      // 12:30 在午休里，下一节是 14:00 的第 6 节。
      expect(SectionClock.sectionAtMinute(12 * 60 + 30), 5);
    });

    test('sectionEndingAt：整点下沿取本节，节中取本节', () {
      expect(SectionClock.sectionEndingAt(8 * 60 + 45), 0);
      expect(SectionClock.sectionEndingAt(9 * 60 + 35), 1);
      expect(SectionClock.sectionEndingAt(11 * 60 + 25), 3);
      // 11:40 在第 5 节中间，取第 5 节。
      expect(SectionClock.sectionEndingAt(11 * 60 + 40), 4);
      expect(SectionClock.sectionEndingAt(0), 0);
    });

    test('单节的上下课时刻文本', () {
      expect(SectionClock.startText(0), '08:00');
      expect(SectionClock.endText(2), '10:25');
      // 「网课」行没有钟点，返回空串，由调用方决定回退文案。
      expect(SectionClock.startText(SectionClock.lastTimedIndex + 1), '');
      expect(SectionClock.endText(SectionClock.lastTimedIndex + 1), '');
    });
  });
}
