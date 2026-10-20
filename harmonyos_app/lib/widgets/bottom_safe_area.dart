import 'package:flutter/widgets.dart';

/// 系统导航栏占据的底部高度。
///
/// 老式三键导航（返回 / Home / 多任务）会在屏幕底部压掉一条系统栏，
/// 全面屏手势导航时为 0。页面底部的按钮、末项卡片与悬浮按钮的留白都要
/// 在原有间距上再加这个值，否则会被系统栏盖住或点错。
///
/// 用 [MediaQuery.viewPaddingOf] 而不是 `MediaQuery.of`：后者会把键盘等
/// 其它 insets 也算进来，页面滚动时数值会跳。
double bottomSafePadding(BuildContext context) =>
    MediaQuery.viewPaddingOf(context).bottom;
