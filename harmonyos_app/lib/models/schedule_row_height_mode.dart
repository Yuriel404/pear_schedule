/// 课表行高（每一小节横向格子的高度）的取值方式。
///
/// 三种模式都以「按屏幕高度均分」的基准行高为起点，区别只在**会不会拉长**、
/// **由谁决定拉长多少**：
///
/// - [even]：永远是均分，任何情况都不拉长——课表刚好铺满一屏，内容放不下
///   的卡片按省略号截断（这是行高可配置之前的原始行为）；
/// - [adaptive]：默认就等于均分；只有当某张课程卡片里的信息（课程名、教室、
///   备注、节次）在当前高度下显示不全时，才等比拉长横格，直到全部显示完整。
///   内容本来就放得下的课表与均分模式完全一样，不会无故变高；
/// - [custom]：不看内容，直接按用户设定的倍率拉长，纯粹是"想看得更大"。
///
/// 后两种一旦总高度超过屏幕，课表区域就变成可上下滚动——这也是它们存在的
/// 前提：拉长必然挤占屏幕，滚动把"想看全"和"屏幕只有这么高"调和起来。
enum ScheduleRowHeightMode {
  /// 自适应：内容放不下时才等比拉长横格。
  adaptive,

  /// 自定义比例：按设定倍率拉长横格。
  custom,

  /// 均分：任何情况都不拉长。
  even;

  /// 存档值（存 [Enum.name]，读回时未知值一律回落到 [adaptive]）。
  String get storageValue => name;

  /// 设置页上的短标签。
  String get label => switch (this) {
    adaptive => '自适应',
    custom => '自定义比例',
    even => '均分',
  };

  /// 设置页上的说明：说清"什么时候会变高"，避免用户以为这是个缩放开关。
  String get description => switch (this) {
    adaptive =>
      '默认按屏幕高度均分；只有课程信息显示不全时才等比拉长横格，'
          '拉长后课表可上下滚动。',
    custom => '按下方倍率拉长每一节的高度，课表可上下滚动。',
    even =>
      '按屏幕高度均分每一节，任何情况下都不拉长：课表始终刚好铺满一屏，'
          '显示不全的卡片按省略号截断。',
  };

  /// 从存档值还原；未知/空值回落到 [adaptive]。
  static ScheduleRowHeightMode fromStorage(String? value) {
    for (final mode in values) {
      if (mode.name == value) return mode;
    }
    return adaptive;
  }
}

/// 自定义比例的允许范围与步进。
///
/// 上限 2.5 倍：再往上，一屏只剩两节课，"课表"变成"放大镜"，失去概览意义；
/// 下限 1.0 倍就是「均分」（不拉长），保留它是为了让用户能回到基准对照。
abstract final class ScheduleRowHeightScale {
  static const double min = 1.0;
  static const double max = 2.5;
  static const double defaultValue = 1.5;

  /// 滑杆步进：0.1 倍一档，拖动时高度变化肉眼可辨又不至于跳变。
  static const double step = 0.1;

  static double clampValue(double value) => value.clamp(min, max).toDouble();
}
