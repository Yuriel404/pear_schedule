import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';

/// 统一的底部弹层入口。
///
/// 项目里 `showModalBottomSheet` 的调用点很多，圆角/安全区/拖拽条/遮罩色
/// 各写各的：有的 20、有的 28、有的 32，有的没有 `useSafeArea`。新代码统一
/// 走这里，至少保证「同一种空间关系」的默认值一致。
///
/// 需要半屏/全屏 detents 的长列表，在 [builder] 里自己套
/// `DraggableScrollableSheet(snap: true)`；本函数只负责路由层参数，避免把
/// 选择器的滚动逻辑硬编码进公共封装。
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool showDragHandle = true,
  Color? backgroundColor,
  bool enableDrag = true,
}) {
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
  );
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    enableDrag: enableDrag,
    backgroundColor: backgroundColor ?? AppColors.surfaceHigh(context),
    shape: shape,
    clipBehavior: Clip.antiAlias,
    builder: builder,
  );
}
