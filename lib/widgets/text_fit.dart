import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 文本排版的「先量后画」工具：按可用空间决定显示行数。
///
/// ## 为什么需要它
/// 课程卡片里的课程名长度差异极大（「体育」到「毛泽东思想和中国特色社会主义
/// 理论体系概论」），卡片高度又从 1 节到 4 节连堂不等。过去用固定 `maxLines: 3`
/// 折中，带来两个问题：
/// 1. 空间不足时 `Text` 想画 3 行、父布局只给到 2.x 行 → **第三行半截**；
/// 2. 空间充足（大课块）时仍被 3 行截断 → **无谓省略**。
///
/// 这里的解法是**先量后画**：用 [TextPainter] 在真实宽度下量出文本实际需要
/// 几行，再与「空间能装几行」取小值。于是：
/// - 文本短 → 行数 = 实际需要行数，完整显示、没有省略号；
/// - 空间足 → 行数只受空间约束，可以超过 3 行；
/// - 空间不足 → 行数 = 可容纳行数，`Text` 在最后一行末尾打「…」，视觉完整。
/// 因为最终高度恒等于 `行数 × 行高`，不会出现半截文字。

/// 一行文本的高度（含 [TextStyle.height] 与系统字体缩放）。
///
/// 用「课」字测量：它是常用汉字中字形较高的代表，用它得到的行高与真实中文
/// 文本一致；与 [resolveTextLines] 共用同一份行高，避免两个地方算出不同的
/// 行数。
double measureLineHeight({
  required TextStyle style,
  required TextScaler textScaler,
  TextDirection textDirection = TextDirection.ltr,
}) {
  final painter = TextPainter(
    text: TextSpan(text: '课', style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// 文本在 [maxWidth] 宽度下实际需要几行（不设 `maxLines` 上限）。
///
/// 结果按「文本 + 字号 + 行高 + 字重 + 宽度（取整）+ 缩放」缓存：同一门课
/// 在一周里会出现多次、滚动重建也会重复测量，缓存命中率很高。
int measureNeededLines({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required TextScaler textScaler,
  TextDirection textDirection = TextDirection.ltr,
}) {
  if (text.isEmpty || maxWidth <= 0) return 1;
  final key =
      '${text.hashCode}|${style.fontSize}|${style.height}|'
      '${style.fontWeight?.value}|${maxWidth.round()}|'
      '${textScaler.scale(1).toStringAsFixed(3)}';
  final cached = _neededLinesCache[key];
  if (cached != null) return cached;

  // 留 1px 安全余量：文本宽度常常「刚好等于」可用宽度（如窄列下的
  // 「Ⅳ-A410」），测量判为放得下，但真实渲染时排版差不到 1px 就会判定
  // 放不下并打省略号。宁可多算一行（多留一点空白），也不要出现省略号。
  final effectiveWidth = math.max(1.0, maxWidth - _widthSafetySlack);
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout(maxWidth: effectiveWidth);
  final metrics = painter.computeLineMetrics();
  final lines = metrics.isEmpty ? 1 : metrics.length;
  painter.dispose();

  if (_neededLinesCache.length >= _maxCacheEntries) {
    _neededLinesCache.clear();
  }
  _neededLinesCache[key] = lines;
  return lines;
}

/// 文本排成一行时的真实宽度（不折行、不缩放）。
double measureTextWidth({
  required String text,
  required TextStyle style,
  required TextScaler textScaler,
  TextDirection textDirection = TextDirection.ltr,
}) {
  if (text.isEmpty) return 0;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// 边缘值（只差一点就放不下）时的字号的缩放比；不需要缩放返回 null。
///
/// 典型场景：窄列下的教室号「Ⅳ-A410」，真实宽度比可用宽度多出不到 1px。
/// 此时换行会变成难看的两行，打省略号又丢信息——把字号缩 1~3% 就能完整
/// 放进一行，肉眼几乎看不出差别。
///
/// 只在**轻微缩放**时返回比例：缩到小于 [minScale]（默认 0.88）说明文本
/// 明显过长，缩下去会难读，此时返回 null，交给调用方走正常的折行/省略。
double? resolveSingleLineScale({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required TextScaler textScaler,
  TextDirection textDirection = TextDirection.ltr,
  double minScale = 0.88,
}) {
  if (text.isEmpty || maxWidth <= 0) return null;
  final width = measureTextWidth(
    text: text,
    style: style,
    textScaler: textScaler,
    textDirection: textDirection,
  );
  if (width <= maxWidth || width <= 0) return null;
  final scale = maxWidth / width;
  return scale < minScale ? null : scale;
}

/// 按可用空间决定文本显示行数。
///
/// - [availableHeight]：文本实际可用的高度（已扣掉教室行、节次行、间距等
///   必显示区域，由调用方算好）；
/// - [lineHeight]：由 [measureLineHeight] 得到的单行高度；
/// - 返回值 = `min(实际需要行数, 可容纳行数)`，并保证不低于 [minLines]；
///   [maxLines] 只在极端场景（如紧凑模式防止超长文本吃满卡片）下才传。
///
/// 注意：[availableHeight] 不足一行时仍返回 [minLines]（通常为 1），此时调用
/// 方应保留裁剪兜底，避免 0.x 行的极端情况露出半截。
int resolveTextLines({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required double availableHeight,
  required TextScaler textScaler,
  required double lineHeight,
  TextDirection textDirection = TextDirection.ltr,
  int minLines = 1,
  int? maxLines,
}) {
  if (lineHeight <= 0) return minLines;
  final capacity = (availableHeight / lineHeight).floor();
  final needed = measureNeededLines(
    text: text,
    style: style,
    maxWidth: maxWidth,
    textScaler: textScaler,
    textDirection: textDirection,
  );
  var lines = math.min(needed, capacity);
  if (lines < minLines) lines = minLines;
  if (maxLines != null && lines > maxLines) lines = maxLines;
  return lines;
}

/// 该文本按 [lines] 行显示时是否会被省略（需要打省略号）。
bool needsEllipsis({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required TextScaler textScaler,
  required int lines,
  TextDirection textDirection = TextDirection.ltr,
}) {
  return measureNeededLines(
        text: text,
        style: style,
        maxWidth: maxWidth,
        textScaler: textScaler,
        textDirection: textDirection,
      ) >
      lines;
}

/// 标题与副标题（教室）之间的行数分配结果。
class LineAllocation {
  const LineAllocation({required this.titleLines, required this.subLines});

  /// 主文本（课程名）分到的行数。
  final int titleLines;

  /// 副文本（教室）分到的行数；0 表示这一行不显示。
  final int subLines;
}

/// 在「课程名 + 教室」之间分配可用高度。
///
/// ## 优先级：教室优先（用户是学生）
/// 学生看课表首先要回答的是「下一节去哪儿上课」：
/// - 课程名被截断几个字仍然能猜出来（「毛泽东思想和中国特色社会主义…」一看便知）；
/// - 教室号被截断就真的找不到了（「Ⅳ-A1…」无法定位），而且上课地点是**行动必需**。
///
/// 因此空间不够时**先给教室留够它需要的行数**，剩余才给课程名：
///
/// | 可用行数 | 课程名需要 | 教室需要 | 分配结果 |
/// | --- | --- | --- | --- |
/// | 6 | 3 | 2 | 课程名 3（完整），教室 2（完整） |
/// | 4 | 3 | 2 | 教室 **2（完整）**，课程名 1（省略）← 保教室 |
/// | 4 | 9 | 2 | 教室 2（完整），课程名 1（省略） |
/// | 4 | 1 | 5 | 教室 2（省略），课程名 1（完整） |
/// | 2 | 3 | 2 | 教室 **隐藏**（连一行都放不下），课程名 2 |
/// | 1 | 3 | 2 | 教室 **隐藏**，课程名 1（省略） |
///
/// 课程名保底 1 行：完全没有课名的卡片不可接受；教室则是在剩余空间里尽量满足，
/// 连 1 行都放不下时才隐藏。所有结果都按整行取整，占用高度恒为整数行 × 行高，
/// 不会出现半截文字。
LineAllocation allocateLines({
  required double availableHeight,
  required double titleLineHeight,
  required double subLineHeight,
  required int neededTitleLines,
  required int neededSubLines,
  double gap = 0,
  bool hasSub = true,
  int bufferLines = 1,
  bool titleFirst = false,
}) {
  // 没有教室（或它不需要显示）：高度全部给课程名。
  if (!hasSub || neededSubLines <= 0 || availableHeight <= 0) {
    final cap = (availableHeight / titleLineHeight).floor();
    return LineAllocation(
      titleLines: math.min(neededTitleLines + bufferLines, cap < 1 ? 1 : cap),
      subLines: 0,
    );
  }

  if (titleFirst) {
    // 课程名优先：先尽量把课程名要的行数给足，剩余高度再给教室。
    // 课程名读不完整会影响「这是哪门课」的判断，教室行在空间实在不够时收起。
    final cap = (availableHeight / titleLineHeight).floor();
    var titleLines = math.min(neededTitleLines, cap < 1 ? 1 : cap);
    final roomForSub = availableHeight - gap - titleLines * titleLineHeight;
    var subLines = roomForSub >= subLineHeight
        ? math.min(neededSubLines, (roomForSub / subLineHeight).floor())
        : 0;
    // 富余空间优先补教室一行（课程名已经按需给足）。
    final free =
        availableHeight -
        gap -
        titleLines * titleLineHeight -
        subLines * subLineHeight;
    if (subLines > 0 && free >= subLineHeight) {
      subLines += 1;
    }
    return LineAllocation(titleLines: titleLines, subLines: subLines);
  }

  // 先扣掉「课程名保底 1 行 + 间距」，剩下的高度全部优先给教室。
  final roomForSub = availableHeight - gap - titleLineHeight;
  final subCap = (roomForSub / subLineHeight).floor();
  if (subCap < 1) {
    // 连教室一行都放不下：只能显示课程名。
    final cap = (availableHeight / titleLineHeight).floor();
    return LineAllocation(
      titleLines: math.min(neededTitleLines, cap < 1 ? 1 : cap),
      subLines: 0,
    );
  }
  // 先按实际需求分配（教室优先）。
  var subLines = math.min(neededSubLines, subCap);
  final roomForTitle = availableHeight - gap - subLines * subLineHeight;
  final titleCap = (roomForTitle / titleLineHeight).floor();
  var titleLines = math.min(neededTitleLines, titleCap < 1 ? 1 : titleCap);

  // 需求都满足后，若还有富余空间则各追加一行「缓冲」：
  // 文本宽度常常卡在「刚好放下」的临界点——测量判为放得下，真实排版却因
  // 不到 1px 的差异打省略号。多留一行只是多一点空白，省略号则直接损失
  // 信息。缓冲只吃富余空间，绝不挤占对方的实际需求。
  var free =
      availableHeight -
      gap -
      subLines * subLineHeight -
      titleLines * titleLineHeight;
  if (free >= subLineHeight) {
    subLines += 1;
    free -= subLineHeight;
  }
  if (free >= titleLineHeight) {
    titleLines += 1;
  }
  return LineAllocation(titleLines: titleLines, subLines: subLines);
}

/// 单行「课程名 + 分组名」的宽度分配。
///
/// 卡片只剩一行时没有空间把分组名挪到下一行，只能在同一行里取舍：**分组名
/// 优先拿够它需要的宽度**（「哪个班」只有这一处线索，裁掉就再也认不出），
/// 剩下的给课程名——课程名被省略几个字仍然认得出是哪门课。
///
/// 分组名自己比整行还宽时，最多压到「给课程名留一个字」：再压课程名就整段
/// 消失了，那种情况下由调用方对分组名做缩放兜底。
({double subject, double group}) allocateSingleLineTitleWidth({
  required double fullWidth,
  required double groupWidth,
  required double minSubjectWidth,
}) {
  if (fullWidth <= 0) return (subject: 0, group: 0);
  final roomForGroup = math.max(
    0.0,
    fullWidth - math.max(0.0, minSubjectWidth),
  );
  final group = math.min(math.max(0.0, groupWidth), roomForGroup);
  return (subject: math.max(0.0, fullWidth - group), group: group);
}

/// 缓存上限：一屏课程卡片数量级在几十个，给几倍的余量足够。
const int _maxCacheEntries = 256;

/// 测量宽度时预留的安全余量（像素），用于消除「刚好放下」的边界误判。
const double _widthSafetySlack = 1.0;

final Map<String, int> _neededLinesCache = <String, int>{};

/// 参与「卡片内边距弹性收缩」的一条文本。
///
/// 同一张卡片里的课程名与教室行共用同一个可用宽度，所以要放在一起看：任意一条
/// 因此少一行，收缩就有收益。
class FittedText {
  const FittedText({required this.text, required this.style});

  final String text;
  final TextStyle style;
}

/// 卡片左右内边距（可能已收缩）与由此得到的文本可用宽度。
class CardTextFit {
  const CardTextFit({required this.paddingH, required this.textWidth});

  /// 实际使用的左右内边距。
  final double paddingH;

  /// 文本实际可用宽度 = 卡片宽度 - [paddingH] × 2。
  final double textWidth;
}

/// 文本「只差一点点」就放不下时，收紧卡片左右内边距，把它挤回当前行。
///
/// ## 它解决的问题
/// 中文课程名以 4~8 字为主，列宽常常差零点几个字——需要 4 个字宽、只给到 3.8，
/// 第 4 个字被挤到下一行：白占一行高度（课表里一行很贵），还容易被硬截断。
/// 这时把文字距卡片左右边缘的留白各收一点，那一个字就回来了，而留白这点变化
/// 肉眼几乎看不出。
///
/// 判定标准是**确实能减少总行数**，否则原样返回（[CardTextFit.paddingH] 等于
/// [basePaddingH]）：只是想省点边距、却没换来一行，那属于白挤。
///
/// 调用方必须把返回的 [CardTextFit.paddingH] 真正用在渲染的左右内边距上。
/// 只按更宽的 [CardTextFit.textWidth] 去量、却仍按原内边距画，文字会溢出到
/// 卡片边缘外。
CardTextFit fitCardTextWidth({
  required double cardWidth,
  required double basePaddingH,
  required double minPaddingH,
  required List<FittedText> texts,
  required TextScaler textScaler,
  TextDirection textDirection = TextDirection.ltr,
}) {
  final baseTextWidth = math.max(1.0, cardWidth - basePaddingH * 2);
  CardTextFit unchanged() =>
      CardTextFit(paddingH: basePaddingH, textWidth: baseTextWidth);

  // 能借的宽度：左右各一份，最多把内边距收到下限。
  final budget = math.max(0.0, basePaddingH - minPaddingH) * 2;
  if (cardWidth <= 0 || budget <= 0 || texts.isEmpty) return unchanged();

  int linesAt(double extra) {
    final width = baseTextWidth + extra;
    var total = 0;
    for (final item in texts) {
      if (item.text.isEmpty) continue;
      total += measureNeededLines(
        text: item.text,
        style: item.style,
        maxWidth: width,
        textScaler: textScaler,
        textDirection: textDirection,
      );
    }
    return total;
  }

  final baseLines = linesAt(0);
  // 每条文本都已经是一行：没有「换行」可省，别去动内边距。
  if (baseLines <= 1) return unchanged();
  // 内边距收到下限也少不了一行：文本确实长，交给正常折行 / 截断。
  if (linesAt(budget) >= baseLines) return unchanged();

  // 行数对宽度是阶梯函数：二分收敛到「第一个能少一行的宽度」，再补一点余量，
  // 避免停在临界点上——[measureNeededLines] 自己也留了 [_widthSafetySlack]。
  var lo = 0.0;
  var hi = budget;
  for (var round = 0; round < _fitSearchRounds; round++) {
    final mid = (lo + hi) / 2;
    if (linesAt(mid) < baseLines) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  final extra = math.min(budget, hi + _fitWidthSlack);
  final paddingH = basePaddingH - extra / 2;
  return CardTextFit(
    paddingH: paddingH,
    textWidth: math.max(1.0, cardWidth - paddingH * 2),
  );
}

/// 二分「刚好能少一行」的宽度时的迭代轮数：范围最多几个像素，5 轮已收敛到
/// 零点几像素，足够。
const int _fitSearchRounds = 5;

/// 收缩后补的宽度余量（像素）：测量本身留了 [_widthSafetySlack] 的余量，
/// 这里再补一点，确保真实排版时那一个字确实落在当前行。
const double _fitWidthSlack = 1.5;
