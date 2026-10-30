/// 进行中文案尾部的循环省略号：「同步中」后面的点会依次点亮，再回到起点。
///
/// 三个点**始终占位**，未点亮的那个用完全透明绘制，所以整段文字的宽度恒定——
/// 按钮与标题不会因为点的增减而左右抖动，也不会把旁边的控件推来推去。
///
/// 系统开启「减少动画」时不再循环，直接显示完整的三个点。
library;

import 'app_text.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Colors;

/// [text] 只给省略号前面的部分（传「同步中」，不要自带「...」），点由组件渲染。
class AnimatedEllipsis extends StatefulWidget {
  const AnimatedEllipsis({
    super.key,
    required this.text,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.dotCount = 3,
    this.step = const Duration(milliseconds: 300),
  });

  /// 省略号前面的文案；点由本组件负责，不要再自带「...」。
  final String text;

  /// 文字样式；为空时沿用上层（按钮主题、DefaultTextStyle）给出的样式。
  final TextStyle? style;

  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  /// 点的个数。
  final int dotCount;

  /// 每点亮一个点停留的时长。
  final Duration step;

  @override
  State<AnimatedEllipsis> createState() => _AnimatedEllipsisState();
}

class _AnimatedEllipsisState extends State<AnimatedEllipsis>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<int> _litDots;

  @override
  void initState() {
    super.initState();
    // 多留一拍：点满之后停一下再回到起点。点满立刻清空会显得"闪一下就没了"，
    // 留一拍才像呼吸的节奏。
    _controller = AnimationController(
      vsync: this,
      duration: widget.step * (widget.dotCount + 1),
    )..repeat();
    _litDots = StepTween(
      begin: 0,
      end: widget.dotCount + 1,
    ).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final int lit = MediaQuery.disableAnimationsOf(context)
            ? widget.dotCount
            : _litDots.value.clamp(0, widget.dotCount).toInt();
        final base = widget.style;
        final color = base?.color ?? DefaultTextStyle.of(context).style.color;
        return AppText.rich(
          TextSpan(
            style: base,
            children: [
              TextSpan(text: widget.text),
              for (var index = 0; index < widget.dotCount; index++)
                TextSpan(
                  text: '.',
                  // 未点亮的点照样占位，只是完全透明：宽度恒定才不会抖动。
                  style: index < lit
                      ? null
                      : TextStyle(
                          // 基准色为空（上层没给颜色）时也要藏住，否则点会按默认色画出来。
                          color:
                              color?.withValues(alpha: 0) ?? Colors.transparent,
                        ),
                ),
            ],
          ),
          textAlign: widget.textAlign,
          maxLines: widget.maxLines,
          overflow: widget.overflow,
        );
      },
    );
  }
}
