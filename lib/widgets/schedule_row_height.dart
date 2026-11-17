import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'text_fit.dart';

/// 自适应行高：算出「让每张课程卡片的内容都完整显示」所需的最小行高。
///
/// ## 它解决的问题
/// 行高默认由屏幕高度反推（`(视口高 - 表头) / 总节数`），于是课表永远刚好
/// 铺满一屏。代价是：课程名长、教室号长、还带备注的那张卡片会被压缩到显示
/// 不全——要么打省略号，要么教室行整行隐藏。
///
/// 自适应模式把这个顺序反过来：**先问内容要多少高度，再回头定行高**。放得
/// 下就完全不动（与过去一模一样），放不下才等比拉长每一节，长出来的部分由
/// 课表的纵向滚动兜住。
///
/// ## 与渲染保持一致
/// 这里的公式刻意与 `schedule_grid.dart` 里卡片的实际排版一一对应（卡片内边
/// 距、标题/教室字号与行高、节次行与备注行的预留），否则"算出来放得下、画出
/// 来还是省略"——那比不自适应更糟。改动卡片排版时这两处要一起改。

/// 一张课程卡片"完整显示"所需高度的输入。
class ScheduleCardFitRequest {
  const ScheduleCardFitRequest({
    required this.title,
    required this.location,
    required this.units,
    required this.hasOverlap,
    required this.hasNote,
    this.sectionLabel = '',
  });

  /// 卡片上显示的课程名（已经过「半角括号」「去掉江阴」等显示层处理）。
  final String title;

  /// 教室等副文本；为空表示这张卡没有副文本行。
  final String location;

  /// 这门课占的节数单位（连堂按实际跨度计，"网课"行是 1.8）。
  final double units;

  /// 是否与别的课时间重叠（重叠时顶部要多留出角标的空间）。
  final bool hasOverlap;

  /// 本周是否有备注（备注行固定占一行）。
  final bool hasNote;

  /// 卡片底部的节次行（如「1-2节」）。渲染端允许它换行，
  /// 所以这里要按实际文本量出需要几行（1~2）。
  final String sectionLabel;

  bool get hasLocation => location.isNotEmpty;
}

/// 计算 [cards] 全部完整显示所需的行高；结果不会低于 [baseRowHeight]。
///
/// [baseRowHeight] 是「均分」得到的基准行高；[dayColumnWidth] 决定文本宽度
/// （进而决定折行行数），两者都来自 `schedule_grid` 的现有推导。
double requiredRowHeightForFullContent({
  required List<ScheduleCardFitRequest> cards,
  required double baseRowHeight,
  required double dayColumnWidth,
  required double titleFontSize,
  required double metaFontSize,
  required double bodyFontSize,
  required bool compactMode,
  required bool showCardSectionRange,
  required TextScaler textScaler,
  TextDirection textDirection = TextDirection.ltr,
  double? maxRowHeight,
}) {
  if (cards.isEmpty || baseRowHeight <= 0 || dayColumnWidth <= 0) {
    return baseRowHeight;
  }

  double solve(double rowHeight) {
    // 与渲染一致：卡片外缩与内边距都由行高推出来，行高变了它们也会变，
    // 所以下面要迭代几轮收敛。
    final courseInset = (math.min(dayColumnWidth, rowHeight) * 0.06).clamp(
      4.0,
      8.0,
    );
    // 与渲染端一致：左右内边距固定为下限，不再随卡片内容收缩。
    final cardPadding = minScheduleCardPadding;
    final baseTextWidth = dayColumnWidth - courseInset * 2 - cardPadding * 2;
    if (baseTextWidth <= 0) return baseRowHeight;

    // 与 schedule_grid.dart 里卡片标题的样式**必须逐字一致**（含下面的 height）：
    // 这里是"算"，那边是"画"，两边不一致就会出现"算出来放得下、画出来还是挤"。
    // 行距比原来宽一半：空白 = 行高 - 1，即 0.28→0.42、紧凑 0.08→0.12。
    final titleStyle = TextStyle(
      // 与 schedule_grid.dart 的课程名字号一致（基准 + 1）。
      fontSize: (compactMode ? titleFontSize - 0.4 : titleFontSize) + 1.0,
      fontWeight: FontWeight.w700,
      height: compactMode ? 1.12 : 1.42,
    );
    final metaStyle = TextStyle(
      fontSize: metaFontSize,
      fontWeight: FontWeight.w500,
      height: 1.25,
    );
    final lineHeight = measureLineHeight(
      style: titleStyle,
      textScaler: textScaler,
      textDirection: textDirection,
    );
    final metaLineHeight = measureLineHeight(
      style: metaStyle,
      textScaler: textScaler,
      textDirection: textDirection,
    );
    if (lineHeight <= 0 || metaLineHeight <= 0) return baseRowHeight;

    final sectionGap = courseInset * (compactMode ? 0.2 : 0.4);
    final locationGap = courseInset * (compactMode ? 0.2 : 0.35);

    var required = baseRowHeight;
    for (final card in cards) {
      if (card.units <= 0) continue;
      // 渲染端不再做内边距收缩，这里直接用固定文本宽度量行数。
      final textWidth = baseTextWidth;
      final noteReserve = card.hasNote
          ? bodyFontSize * 1.25 + courseInset * 0.28
          : 0.0;
      final neededTitleLines = measureNeededLines(
        text: card.title,
        style: titleStyle,
        maxWidth: textWidth,
        textScaler: textScaler,
        textDirection: textDirection,
      );
      final neededLocationLines = card.hasLocation
          ? measureNeededLines(
              text: card.location,
              style: metaStyle,
              maxWidth: textWidth,
              textScaler: textScaler,
              textDirection: textDirection,
            )
          : 0;
      // 节次行与渲染端同一字号、同样允许换行（1~2 行），逐卡测量。
      final sectionNeededLines =
          showCardSectionRange && card.sectionLabel.isNotEmpty
          ? measureNeededLines(
              text: card.sectionLabel,
              style: metaStyle,
              maxWidth: textWidth,
              textScaler: textScaler,
              textDirection: textDirection,
            ).clamp(1, 2)
          : 0;
      final sectionReserve = sectionNeededLines > 0
          ? metaLineHeight * sectionNeededLines + sectionGap
          : 0.0;

      double textNeeded;
      if (card.hasLocation && neededLocationLines > 0) {
        // 渲染端是「课程名优先」：课程名按需给足，教室能放几行放几行
        // （allocateLines 的 titleFirst）。所以这里只保课程名完整 + 教室一行，
        // 不再把长教室名（「江阴校区格物楼C103机房（东区）」）全量算进来——
        // 那会让整张课表为了一行副文本等比拉长，而画出来教室本来就会被压缩。
        textNeeded =
            locationGap + neededTitleLines * lineHeight + metaLineHeight;
      } else {
        textNeeded = neededTitleLines * lineHeight;
      }
      final overlapReserve = card.hasOverlap
          ? _overlapIndicatorHeight + _overlapIndicatorInset(courseInset)
          : 0.0;
      // 卡片高度 = units × 行高 - 上下各 courseInset 的外缩；
      // 卡片内部还要再让出上下内边距（顶部可能还有重叠角标）。
      final contentNeeded =
          textNeeded + sectionReserve + noteReserve + overlapReserve;
      final cardNeeded =
          contentNeeded + minScheduleCardPadding * 2 + courseInset * 2;
      final rowNeeded = cardNeeded / card.units;
      if (rowNeeded > required) required = rowNeeded;
    }
    return required;
  }

  // courseInset 依赖行高，行高又由 courseInset 参与算出：迭代几轮收敛。
  // 收敛很快（courseInset 只在 4~8 之间浮动），两轮足够。
  var rowHeight = solve(baseRowHeight);
  if (rowHeight <= baseRowHeight) return baseRowHeight;
  for (var round = 0; round < 2; round++) {
    final next = solve(rowHeight);
    if ((next - rowHeight).abs() < 0.25) {
      rowHeight = math.max(next, rowHeight);
      break;
    }
    rowHeight = next;
  }
  // 半像素余量：抵消测量与真实排版之间那一点舍入差异，宁可多一点点空白，
  // 也不要"算着正好、画出来还是省略"。
  final result = rowHeight <= baseRowHeight
      ? baseRowHeight
      : rowHeight + _safetySlack;
  // 封顶：反推出来的行高是「全部内容都完整显示」的理想值，而它是按
  // `内容高度 ÷ 占的节数` 算的，对小节次极其敏感——同样一份内容，占 2 节
  // 只需要一半行高，占 1 节就要求整表翻倍。自定义课程、体育、选修几乎都是
  // 1 节，于是加一门课就把课表拉成两三屏。
  //
  // 到了上限就停手，超出的部分由渲染端按优先级让步（课程名优先、教室与节次
  // 行依次压缩，见 allocateLines），整表最多长到 maxRowHeight 对应的屏数。
  if (maxRowHeight != null && result > maxRowHeight) {
    return math.max(maxRowHeight, baseRowHeight);
  }
  return result;
}

/// 课表卡片左右内边距的下限（像素）。
///
/// 默认内边距是 `courseInset × 1.6`，两种「边缘值」会让它临时收窄：
/// 底部节次行（如「1-2节」）放不下时，以及课程名只差一点点就换行时——
/// 先让边距，再考虑缩字号 / 折行。渲染（`schedule_grid`）与行高计算
/// （本文件）共用这一个值，两边收窄的口径才一致。
const double minScheduleCardPadding = 2.0;

/// 重叠角标的高度上限（渲染里是 clamp(4, 7) 的结果，取上限偏保守）。
const double _overlapIndicatorHeight = 7.0;

double _overlapIndicatorInset(double courseInset) =>
    math.min(6.0, math.max(courseInset * 0.65, 3.0));

const double _safetySlack = 0.5;

/// 自适应行高的上限倍数（相对「刚好铺满一屏」的基准行高）。
///
/// 1.7 表示整表最多长到 1.7 屏。再往上就说明有卡片的内容在当前列宽下根本
/// 放不下（1 节高的格子里要挤三四行字），继续等比拉长只会让整张课表失去
/// 可扫读性；不如到此为止，让那张卡自己按优先级让步。
const double adaptiveMaxRowHeightScale = 1.7;
