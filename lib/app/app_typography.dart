import 'package:flutter/widgets.dart';

/// 全应用统一的排版令牌。
///
/// 背景：项目里曾有 950 处 `fontSize:`、28 种字号，同一层级的标题在不同页面
/// 是 15/16/17/18/28 混用。这里按「语义」而不是「像素」定义 8 档样式：
///
/// - [display]：主 tab 页标题（应用中心 / 个人）；
/// - [pageTitle]：二级页 AppBar 标题；
/// - [section]：卡片 / 分区标题；
/// - [body]：阅读型正文（设置说明、公告、协议）；
/// - [bodyDense]：列表与表单正文；
/// - [secondary]：副标题、说明、辅助信息；
/// - [caption]：标签、时间、计数；
/// - [micro]：角标、极短标签（不应再小）。
///
/// 数字统一用 [number] 叠加 tabular figures，避免倒计时/成绩变化时抖动。
///
/// 迁移策略：新代码与正在改的组件优先使用这里的样式；不要一次性替换全部
/// 硬编码，避免大面积视觉回归。`ThemeData.textTheme` 仍保持 M3 默认值，
/// 需要与 Material 默认组件对齐时再逐步映射。
abstract final class AppType {
  static const display = TextStyle(
    fontSize: 28,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
  );

  static const pageTitle = TextStyle(
    fontSize: 22,
    height: 1.3,
    fontWeight: FontWeight.w700,
  );

  static const section = TextStyle(
    fontSize: 18,
    height: 1.4,
    fontWeight: FontWeight.w600,
  );

  static const body = TextStyle(fontSize: 15, height: 1.55);

  static const bodyDense = TextStyle(fontSize: 14, height: 1.45);

  static const secondary = TextStyle(fontSize: 13, height: 1.5);

  static const caption = TextStyle(fontSize: 12, height: 1.4);

  static const micro = TextStyle(fontSize: 11, height: 1.3);

  /// 数字样式：等宽数字，供倒计时、成绩、统计数字叠加使用。
  static const number = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
    fontWeight: FontWeight.w700,
  );
}
