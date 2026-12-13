import 'package:flutter/widgets.dart';

/// 页面正文的宽度约束。
///
/// 手机之外（平板 / 桌面 / 浏览器宽窗口）此前所有页面都被拉成整屏宽：
/// 设置页一行 1200dp、成绩卡横跨整个窗口，阅读距离过长，也不像成熟产品。
/// 这里统一把正文居中并限制最大宽度，背景仍铺满，导航/AppBar 不受影响。
///
/// 默认 840：应用中心在 840 内仍能排 4 列卡片，设置/成绩这类单列页面
/// 一行不会超过约 80 个汉字，接近桌面端正文的舒适宽度。
class AppPageBody extends StatelessWidget {
  const AppPageBody({super.key, required this.child, this.maxWidth = 840});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}
