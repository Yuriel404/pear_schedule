import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/motion_spec.dart';
import '../app/window_size.dart';

/// 课程详情的呈现形态。
enum CourseDetailPresentation {
  /// 底部弹层：宽度 600 以下，以及竖着拿的平板。
  bottomSheet,

  /// 右侧滑出面板：840 以上的窗口，平板横屏与桌面。
  sidePanel,
}

/// 840 以上改右侧滑出，以下保持底部弹层。
///
/// 判据取窗口宽度而不是课表本页的可用宽度：本页宽度已经扣掉侧边导航栏，
/// 840 的窗口在这里只剩 760，会把这一档判丢（与顶部工具条同一个坑）。
CourseDetailPresentation courseDetailPresentationFor(WindowWidth width) {
  return switch (width) {
    WindowWidth.compact ||
    WindowWidth.medium => CourseDetailPresentation.bottomSheet,
    WindowWidth.expanded ||
    WindowWidth.large => CourseDetailPresentation.sidePanel,
  };
}

/// 右侧滑出面板的宽度。
///
/// 360 让课表剩下的部分仍能看清课程名：1200 窗口扣掉 80 导航与 360 面板后，
/// 每列还有 108。
const double kCourseDetailSidePanelWidth = 360;

/// 右侧滑出面板。
///
/// 不用底部弹层拉伸成整屏宽：平板横屏与桌面上那样会盖住整张课表，用户读详情
/// 时看不到「这门课在星期几的哪几节」，而那正是判断详情对不对的前提。改成贴
/// 右侧、按内容宽度滑出，时间轴的左半边始终露着。
///
/// 与常驻三栏的区别：常驻面板在 1200 上会把每列压到 108，且没有选中课程时是
/// 一块空槽。滑出面板不改课表布局，选中即开、按 Esc 或点空白即关。
Future<void> showCourseDetailSidePanel(
  BuildContext context, {
  required WidgetBuilder builder,
  double width = kCourseDetailSidePanelWidth,
}) {
  final duration = MotionSpec.durationOf(context, MotionSpec.medium);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭课程详情',
    // 桌面端只压暗一层，不抢走课表；面板本身带描边与浅阴影。
    barrierColor: Colors.black.withValues(alpha: 0.18),
    transitionDuration: duration,
    pageBuilder: (context, animation, secondaryAnimation) {
      // Esc 绑在面板自己身上，不绑在外壳上：弹层与外壳是 Navigator 下的兄弟
      // 节点，键事件沿焦点链派发，外壳收不到。焦点在面板内，这里一定收得到。
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).maybePop(),
        },
        child: Focus(
          autofocus: true,
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(width: width, child: builder(context)),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: MotionSpec.curveOf(context, MotionSpec.decelerate),
        reverseCurve: MotionSpec.curveOf(context, MotionSpec.accelerate),
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}
