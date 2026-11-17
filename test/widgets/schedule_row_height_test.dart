import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/schedule_row_height_mode.dart';
import 'package:njust_schedule/widgets/schedule_row_height.dart';

void main() {
  const baseRowHeight = 60.0;

  double requiredOf(
    List<ScheduleCardFitRequest> cards, {
    double base = baseRowHeight,
    double? maxRowHeight,
  }) => requiredRowHeightForFullContent(
    cards: cards,
    baseRowHeight: base,
    dayColumnWidth: 120,
    titleFontSize: 13,
    metaFontSize: 11.5,
    bodyFontSize: 11,
    compactMode: false,
    showCardSectionRange: true,
    textScaler: TextScaler.noScaling,
    maxRowHeight: maxRowHeight,
  );

  ScheduleCardFitRequest card({
    String title = '体育',
    String location = 'Ⅳ-A410',
    double units = 2,
    bool hasOverlap = false,
    bool hasNote = false,
    // 渲染端每张卡都会带节次行文本（如「1-2节」），行高计算按它量行数。
    String sectionLabel = '1-2节',
  }) => ScheduleCardFitRequest(
    title: title,
    location: location,
    units: units,
    hasOverlap: hasOverlap,
    hasNote: hasNote,
    sectionLabel: sectionLabel,
  );

  test('没有课程时保持基准行高', () {
    expect(requiredOf(const []), baseRowHeight);
  });

  test('内容本来就放得下时一点也不拉长（与"均分"完全一致）', () {
    expect(requiredOf([card()]), baseRowHeight);
  });

  test('课程名放不下时等比拉长横格', () {
    final value = requiredOf([
      card(title: '毛泽东思想和中国特色社会主义理论体系概论（实践环节）', units: 1),
    ]);
    expect(value, greaterThan(baseRowHeight));
  });

  test('同样的内容占两节时比占一节更宽松', () {
    final single = requiredOf([
      card(title: '毛泽东思想和中国特色社会主义理论体系概论（实践环节）', units: 1),
    ]);
    final doubleSection = requiredOf([
      card(title: '毛泽东思想和中国特色社会主义理论体系概论（实践环节）', units: 2),
    ]);
    expect(doubleSection, lessThan(single));
  });

  test('备注行与重叠角标都要额外留高度', () {
    final plain = requiredOf([card(units: 1)]);
    final withNote = requiredOf([card(units: 1, hasNote: true)]);
    final withOverlap = requiredOf([card(units: 1, hasOverlap: true)]);
    expect(withNote, greaterThan(plain));
    expect(withOverlap, greaterThan(plain));
  });

  test('拉长结果随课程变多取最大值，不会叠加', () {
    final one = requiredOf([
      card(title: '毛泽东思想和中国特色社会主义理论体系概论（实践环节）', units: 1),
    ]);
    final many = requiredOf([
      card(title: '毛泽东思想和中国特色社会主义理论体系概论（实践环节）', units: 1),
      card(title: '体育', units: 1),
      card(title: '大学英语', units: 1),
    ]);
    // 多的那几门放得下，不该把行高再往上顶。
    expect(many, closeTo(one, 1.0));
  });


  group('行高封顶：1 节高的长名课程不该把整表拉成两三屏', () {
    const longName = '毛泽东思想和中国特色社会主义理论体系概论（实践环节）';

    test('内容需求远超上限时按上限返回', () {
      final raw = requiredOf([card(title: longName, units: 1)]);
      expect(raw, greaterThan(baseRowHeight * 2));

      final capped = requiredOf(
        [card(title: longName, units: 1)],
        maxRowHeight: baseRowHeight * adaptiveMaxRowHeightScale,
      );
      expect(capped, closeTo(baseRowHeight * adaptiveMaxRowHeightScale, 0.001));
    });

    test('本来就放得下时不受上限影响', () {
      final capped = requiredOf(
        [card()],
        maxRowHeight: baseRowHeight * adaptiveMaxRowHeightScale,
      );
      expect(capped, baseRowHeight);
    });

    test('上限低于基准行高时不会把课表压得比「均分」还矮', () {
      final capped = requiredOf(
        [card(title: longName, units: 1)],
        maxRowHeight: 10,
      );
      expect(capped, baseRowHeight);
    });

    test('长教室名不再参与推高行高（渲染端本来就会压缩它）', () {
      final short = requiredOf([
        card(title: '专业综合实践', location: 'Ⅳ-101', units: 1),
      ]);
      final long = requiredOf([
        card(
          title: '专业综合实践',
          location: '江阴校区格物楼C103机房（东区）（新楼）',
          units: 1,
        ),
      ]);
      expect(long, closeTo(short, 0.001));
    });
  });

  test('模式与倍率的取值边界', () {
    expect(
      ScheduleRowHeightMode.fromStorage(null),
      ScheduleRowHeightMode.adaptive,
    );
    expect(
      ScheduleRowHeightMode.fromStorage('nonsense'),
      ScheduleRowHeightMode.adaptive,
    );
    expect(
      ScheduleRowHeightMode.fromStorage('custom'),
      ScheduleRowHeightMode.custom,
    );
    expect(ScheduleRowHeightMode.adaptive.storageValue, 'adaptive');

    expect(ScheduleRowHeightScale.clampValue(0.2), 1.0);
    expect(ScheduleRowHeightScale.clampValue(9), 2.5);
    expect(ScheduleRowHeightScale.clampValue(1.5), 1.5);
  });
}
