import '../app/window_size.dart';

/// 课表在宽屏下的尺寸档位。
///
/// 三条取值都**只在宽屏生效**：窗口宽度 600 以下、或列宽落进紧凑档（每列不到
/// 88dp）时一律返回改动前的常量，手机上的排版与改动前逐像素一致。
///
/// 抽成纯函数而不是写在 `ScheduleGrid.build` 里，是因为那里每一档都要拿真实
/// 视口跑一遍才知道结果，档位本身的对错反而看不见。
abstract final class ScheduleWideLayout {
  /// 字号上限的放大系数。
  ///
  /// 只放大**上限**，下限不动：窄列里字号由列宽等比推导，本来就没到上限，
  /// 缩放系数对它们没有影响。
  static double fontScale(WindowWidth width) => switch (width) {
    WindowWidth.compact => 1.0,
    WindowWidth.medium => 1.06,
    WindowWidth.expanded => 1.13,
    WindowWidth.large => 1.2,
  };

  /// 时间轴的最大宽度。
  ///
  /// 手机上是 28–34：时间栏只放「08:00」这类五个字符，宽了纯粹浪费课程列的
  /// 宽度。840 以上给到 40，是为了「08:00 / 10:25」上下两行同时出现时不必
  /// 折行——宽屏下课表层数多，时间栏能不能容下两行比省那 6dp 重要。
  static double timeAxisMaxWidth(WindowWidth width) =>
      width == WindowWidth.compact || width == WindowWidth.medium ? 34.0 : 40.0;

  /// 均分模式下的行高下限（0 表示不设下限）。
  ///
  /// 「刚好铺满一屏、不出滚动条」在高度不足 620 的窗口里会把每节压到 40 以下，
  /// 卡片里的课程名与教室行挤成一团。改为守 48 的下限，多出来的高度交给滚动。
  ///
  /// 只在**侧边导航形态**启用：那种宽度下没有浮在内容上方的底栏，滚到最后一
  /// 节不会被挡住。窄窗口（600 以下）里底栏浮在内容上方，此时若让内容变长，
  /// 最后一节会永久藏在胶囊下面——那正是 `bottomObstruction` 存在的原因，
  /// 不能在这条路径上绕开它。
  static double minRowHeight(WindowWidth width, WindowHeight height) =>
      width.usesSideNavigation && height == WindowHeight.short
      ? LayoutMetrics.minSectionRowHeight
      : 0.0;

  /// 一屏显示模式在侧边导航矮窗口里的行高下限。
  ///
  /// 默认诉求是「尽可能一屏看到全部节次」：窗口只有 700 逻辑高时，12 节均分
  /// 大约剩 35 左右；守 48 会让最后两节掉到屏幕外。这里允许压到 32，保证
  /// 常见桌面高度下能一屏放下；更矮才滚动。自适应/自定义模式仍走 48 下限。
  static const double oneScreenMinRowHeight = 32.0;

  /// 一屏显示（even）的基准行高下限；其余模式继续用 [minRowHeight]。
  static double minRowHeightForOneScreen(
    WindowWidth width,
    WindowHeight height,
  ) => width.usesSideNavigation && height == WindowHeight.short
      ? oneScreenMinRowHeight
      : 0.0;
}

/// 课表网格的三个字号与「是否紧凑档」。
///
/// 三者只取决于课程列宽与窗口宽度档位，与行高无关。自适应行高按这套字号反推
/// 卡片需要多高，所以「算」与「画」必须取同一个实例——分开写过一次，结果是
/// 行高按小字号算、卡片按大字号画，文字溢出卡片下沿。
class ScheduleGridTypography {
  const ScheduleGridTypography._({
    required this.compact,
    required this.title,
    required this.body,
    required this.meta,
  });

  /// 是否落进紧凑档（每列不到 88dp）。
  final bool compact;

  /// 课程名的上限字号（卡片内部实际画的是它 +1，见 `_CourseCardTitle`）。
  final double title;

  /// 正文（备注等）字号。
  final double body;

  /// 教室与节次行字号。与正文同层级，比正文大一点。
  final double meta;

  /// 列宽不到 88 就是紧凑档：一列放不下「Ⅳ-A410」这种教室名，字号只能按比例
  /// 往下压，上限本身也要跟着降。
  static const double compactColumnWidth = 88.0;

  factory ScheduleGridTypography.of({
    required double dayColumnWidth,
    required WindowWidth width,
  }) {
    final compact = dayColumnWidth < compactColumnWidth;
    // 紧凑档不参与宽屏放大：手机上列窄的真正原因是屏幕窄，跟「窗口够不够宽」
    // 不是一回事，乘上系数只会把手机排版一起改掉。
    final scale = compact ? 1.0 : ScheduleWideLayout.fontScale(width);
    final title = (dayColumnWidth * (compact ? 0.17 : 0.13))
        .clamp(compact ? 8.5 : 12.0, (compact ? 12.0 : 15.0) * scale)
        .toDouble();
    final body = (dayColumnWidth * (compact ? 0.14 : 0.1))
        .clamp(compact ? 7.5 : 10.0, (compact ? 10.0 : 12.5) * scale)
        .toDouble();
    // 教室与下方「x-x节」共用同一字号，保持卡片内的信息层级一致。
    final meta = body + (compact ? 0.6 : 1.0);
    return ScheduleGridTypography._(
      compact: compact,
      title: title,
      body: body,
      meta: meta,
    );
  }
}
