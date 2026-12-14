import 'package:flutter/widgets.dart';

import 'app_colors.dart';

/// 圆角、间距与卡片阴影的统一取值。
///
/// 取值参照 Material 3 的 shape scale（4 / 8 / 12 / 16 / 20 / 28）与 `settings_page`
/// 里已经用了十几处的卡片写法：内容卡片取 16（M3 的 large），内边距取 18，阴影统一
/// 为 blur 18 + offset(0, 10)。此前同一个卡片外壳在六个页面里分别写成 16 / 18 / 20 /
/// 24 四种圆角、内边距 16 或 18、有阴影或无阴影，看起来就不像同一套界面。
///
/// 新增卡片、空态、内嵌容器时请引用这里的常量，不要再写字面量。弹窗保持 28，
/// 那是既有规范里单独定过的一档。
abstract final class AppRadius {
  /// 小控件：输入框、按钮内嵌层。
  static const double small = 8;

  /// 卡片内的次级容器、图标底板。
  static const double medium = 12;

  /// 输入框。夹在 M3 的 extra small（8）与 small（12）之上、large（16）之下。
  ///
  /// 全项目此前同时存在 11 / 12 / 14 / 18 四种输入框圆角，同一个应用里点开两个
  /// 页面看到的框不一样圆。统一取 14：比卡片（16）略方一点，比次级容器（12）
  /// 略圆，贴在卡片里不会和卡片轮廓打架。
  static const double field = 14;

  /// 内容卡片。M3 对应 large。
  static const double card = 16;

  /// 大容器：弹窗、底部弹层、整块空态。既有规范单独定过，不与卡片混用。
  static const double large = 28;

  /// 胶囊形（chip、状态标签）。
  static const double pill = 999;
}

/// 4 的倍数间距，与 M3 的 4dp 网格一致。
abstract final class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  /// 内容卡片内边距。与 `settings_page` 的卡片一致。
  static const double cardPadding = 18;
}

/// 卡片阴影。定位与模糊半径沿用页面既有卡片，只是收成一处。
///
/// 内容卡默认还带 0.5px 描边（见 `AppSectionCard`），所以阴影只负责一点点
/// 悬浮感，不再用 blur 18 + offset 10 把每张卡都托得很高。
abstract final class AppElevation {
  static const double blur = 10;
  static const Offset offset = Offset(0, 4);

  /// 内容卡片的阴影列表。
  static List<BoxShadow> card(BuildContext context) => <BoxShadow>[
    BoxShadow(
      color: AppColors.shadow(context),
      blurRadius: blur,
      offset: offset,
    ),
  ];
}
