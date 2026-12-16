/// 窗口尺寸类。
///
/// 这里只放数值与判定，不承载任何布局。各页面判断整体形态时调用这里的函数，
/// 不再手写 600、840、1200 这类数字。
///
/// 宽度断点取 Material 3 的 600 / 840 / 1200 / 1600 中的前三档加 1200：
/// 600 与 840 与项目里原本零散使用的数值一致；1200 是「课表可以再并一栏」的
/// 位置，也是桌面窗口的默认宽度。不引入 1600 一档：本项目最大场景是 1280 到
/// 1600 的窗口，1600 以上只影响左右留白，不影响列数与字号。
///
/// 高度断点没有 Material 官方建议值，是本项目按「12 节课、行高下限 48、
/// 顶部工具条 48」反推的：低于 620 时均分模式会把行高压到 48 以下。
library;

/// 窗口宽度类。
enum WindowWidth {
  /// 小于 600：手机竖屏与大部分手机横屏。
  compact,

  /// 600 到 839：平板竖屏与大屏手机横屏。
  medium,

  /// 840 到 1199：平板横屏。
  expanded,

  /// 1200 及以上：大平板横屏与桌面窗口。
  large;

  /// [compact] 与 [medium] 的分界。
  static const double mediumWidth = 600;

  /// [medium] 与 [expanded] 的分界。
  static const double expandedWidth = 840;

  /// [expanded] 与 [large] 的分界。
  static const double largeWidth = 1200;

  /// 按窗口逻辑宽度判定。取不到宽度时按 [compact] 处理，宁可少给空间。
  static WindowWidth of(double width) {
    if (width >= largeWidth) return WindowWidth.large;
    if (width >= expandedWidth) return WindowWidth.expanded;
    if (width >= mediumWidth) return WindowWidth.medium;
    return WindowWidth.compact;
  }

  /// 是否使用侧边导航（`NavigationRail`）而不是底部导航条。
  ///
  /// 与 Material 建议一致：`compact` 用底部导航，其余用侧边导航。
  bool get usesSideNavigation => this != WindowWidth.compact;

  /// 是否把课表抬头换成顶部工具条。
  ///
  /// 600 到 839 是平板竖屏与大屏手机横屏，高度通常够用，保留抬头卡片；
  /// 840 以上是平板横屏，高度紧张，抬头卡片（约 96）换成 48 高的工具条。
  bool get replacesHeaderWithToolbar => this == expanded || this == large;

  /// 课表页是否可以常驻右侧详情面板。
  ///
  /// 只有 [large] 才够宽：1200 减 80 的导航与 320 的面板，剩 800 分给 7 列，
  /// 单列约 110，刚好高于卡片文字换档的 88。到 1024 宽只剩 624，单列 84，
  /// 卡片会掉进紧凑档，所以 [expanded] 不开常驻面板。
  bool get canDockDetailPanel => this == WindowWidth.large;
}

/// 窗口高度类。
///
/// 平板横屏是典型的「宽而矮」，只按宽度判断会把行高算错，因此单独给一档。
enum WindowHeight {
  /// 小于 620：手机横屏与平板横屏。
  short,

  /// 620 到 899：手机竖屏与平板竖屏。
  normal,

  /// 900 及以上：桌面窗口。
  tall;

  /// [short] 与 [normal] 的分界。
  static const double normalHeight = 620;

  /// [normal] 与 [tall] 的分界。
  static const double tallHeight = 900;

  /// 按窗口逻辑高度判定。
  static WindowHeight of(double height) {
    if (height >= tallHeight) return WindowHeight.tall;
    if (height >= normalHeight) return WindowHeight.normal;
    return WindowHeight.short;
  }
}

/// 宽屏布局里反复用到的尺寸。
///
/// 数值集中在这里，页面不要各写一份。
abstract final class LayoutMetrics {
  /// 侧边导航宽度。三个导航项不需要更宽，也不再提供展开态。
  /// 桌面左侧导航栏展开宽度（图标 + 文字）。
  static const double railWidth = 80;

  /// 桌面左侧导航栏折叠宽度（仅图标）。
  static const double railCollapsedWidth = 56;

  /// 右侧详情面板宽度。
  static const double detailPanelWidth = 320;

  /// 宽屏课表页顶部工具条高度。
  static const double topBarHeight = 48;

  /// 正文类页面的内容最大宽度。
  static const double contentMaxWidth = 720;

  /// 表格类页面的内容最大宽度。
  static const double dataTableMaxWidth = 1000;

  /// 课表网格允许的最小行高。低于这个值就不再压缩，改为允许滚动。
  static const double minSectionRowHeight = 48;
}
