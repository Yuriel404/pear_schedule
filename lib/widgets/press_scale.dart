import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/motion_spec.dart';

/// 统一的「按下缩小、抬手回弹」反馈。
///
/// 内部自带涟漪（[InkWell]），调用方只需给 [onTap] 和 [child]。
/// 缩放走 [Transform]，不触发重新布局；系统开启「减少动态效果」时退化为瞬时。
///
/// **涟漪的范围**：传 [inkRectKey] 时，涟漪只画在那个子盒子里（通常是图标 +
/// 文字的胶囊），且按下高亮恒为透明——这正是 Material 3 `NavigationBar` 的做法
/// （Flutter 的 `navigation_bar.dart` 里 `_IndicatorInkWell`：`containedInkWell:
/// true` + `customBorder` 取指示器形状 + `highlightColor: transparent`，再用
/// `getRectCallback` 把涟漪收在图标矩形内）。反过来让涟漪铺满整条导航栏，松手
/// 瞬间会把整条栏压暗一下，那是「闪」不是「水波」。
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius,
    this.scale = 0.96,
    this.haptic = false,
    this.inkRectKey,
    this.inkShape,
    this.overlayColor,
  });

  final Widget child;
  final VoidCallback onTap;
  final BorderRadius? borderRadius;

  /// 按下时缩到的比例，默认 0.96。
  final double scale;

  /// 是否在点击时给一次轻触感反馈（导航等「确认型」操作用）。
  final bool haptic;

  /// 涟漪的边界盒子：给一个包在子组件里的 [GlobalKey]，涟漪就被裁在这个盒子的
  /// 位置与大小里，而不是铺满整个可点区域。
  final GlobalKey? inkRectKey;

  /// 涟漪被裁剪成的形状，配合 [inkRectKey] 使用；默认是胶囊。
  final ShapeBorder? inkShape;

  /// 状态层颜色（Material 3：按下 10%、悬停 8%）。为空时用主题默认值。
  final WidgetStateProperty<Color?>? overlayColor;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  void _handleTap() {
    if (widget.haptic) HapticFeedback.selectionClick();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final inkRectKey = widget.inkRectKey;
    final Widget feedback;
    if (inkRectKey == null) {
      feedback = InkWell(
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: _handleTap,
        borderRadius: widget.borderRadius,
        overlayColor: widget.overlayColor,
        child: widget.child,
      );
    } else {
      feedback = _BoundedInkResponse(
        inkRectKey: inkRectKey,
        shape: widget.inkShape ?? const StadiumBorder(),
        overlayColor: widget.overlayColor,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: _handleTap,
        child: widget.child,
      );
    }
    return AnimatedScale(
      scale: _pressed ? widget.scale : 1,
      duration: MotionSpec.durationOf(context, MotionSpec.micro),
      curve: MotionSpec.decelerate,
      child: feedback,
    );
  }
}

/// 涟漪被限制在另一个子盒子里的 [InkResponse]。
///
/// 抄的是 M3 `NavigationBar` 的 `_IndicatorInkWell`：可点区域仍是整格（好点），
/// 但水面只在这个盒子里荡开，形状由 `shape` 决定。
class _BoundedInkResponse extends InkResponse {
  const _BoundedInkResponse({
    required this.inkRectKey,
    required ShapeBorder shape,
    super.overlayColor,
    super.onTap,
    super.onTapDown,
    super.onTapUp,
    super.onTapCancel,
    super.child,
  }) : super(
         containedInkWell: true,
         // M3 导航项的做法：不留按下高亮块，只有涟漪。
         highlightColor: Colors.transparent,
         customBorder: shape,
       );

  final GlobalKey inkRectKey;

  @override
  RectCallback? getRectCallback(RenderBox referenceBox) {
    final box = inkRectKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return () {
      final rect = box.localToGlobal(Offset.zero) & box.size;
      return referenceBox.globalToLocal(rect.topLeft) & box.size;
    };
  }
}
