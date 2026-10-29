import 'package:flutter/widgets.dart';

/// 当前布局尚未消费的系统导航栏边距。
double bottomSafePadding(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom;
