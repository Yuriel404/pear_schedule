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
    final cardPadding = courseInset * 1.6;
    final baseTextWidth = dayColumnWidth - courseInset * 2 - cardPadding * 2;
    if (baseTextWidth <= 0) return baseRowHeight;

    // 与 schedule_grid.dart 里卡片标题的样式**必须逐字一致**（含下面的 height）：
    // 这里是"算"，那边是"画"，两边不一致就会出现"算出来放得下、画出来还是挤"。
    // 行距比原来宽一半：空白 = 行高 - 1，即 0.28→0.42、紧凑 0.08→0.12。
    final titleStyle = TextStyle(
      // 与 schedule_grid.dart 的课程名字号一致（基准 + 2）。
      fontSize: (compactMode ? titleFontSize - 0.4 : titleFontSize) + 2.0,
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
    // 节次行（如「1-2节」）与备注行是"必显示区"，渲染时先预留，这里照算。
    final sectionReserve = showCardSectionRange
        ? metaLineHeight + sectionGap
        : 0.0;

    var required = baseRowHeight;
    for (final card in cards) {
      if (card.units <= 0) continue;
      // 与渲染一致：课程名（含教室行）「只差一点点」就换行时，渲染侧会把左右
      // 内边距收一点把它挤回当前行。这里按同一个算法、逐卡片算出文本宽度，
      // 否则会"算着要两行、画出来只有一行"，行高被白白拉高。
      final textFit = fitCardTextWidth(
        cardWidth: math.max(1.0, dayColumnWidth - courseInset * 2),
        basePaddingH: cardPadding,
        minPaddingH: minScheduleCardPadding,
        texts: [
          FittedText(text: card.title, style: titleStyle),
          if (card.hasLocation)
            FittedText(text: card.location, style: metaStyle),
        ],
        textScaler: textScaler,
        textDirection: textDirection,
      );
      final textWidth = textFit.textWidth;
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

      double textNeeded;
      if (card.hasLocation && neededLocationLines > 0) {
        // 教室优先：两行都要完整，中间留 locationGap（与 allocateLines 一致）。
        textNeeded =
            locationGap +
            neededTitleLines * lineHeight +
            neededLocationLines * metaLineHeight;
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
          contentNeeded + courseInset * 1.6 * 2 + courseInset * 2;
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
  return rowHeight <= baseRowHeight ? baseRowHeight : rowHeight + _safetySlack;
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
