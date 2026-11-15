import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../data/course_color_sets.dart';
import 'app_dialog.dart';

/// 色环取色器。
///
/// 三个滑块能调出任意颜色，但调不出「在色轮上看起来是哪个方向」：色相是一条
/// 0~360 的直线，用户得先在脑子里把它折成圆。这里改成色环 + 明度条：绕一圈
/// 选色相、往外拉选浓度，和画图软件里的取色器是同一套手感。
///
/// 返回 `null` 表示用户取消。
Future<Color?> showHsvColorPicker(
  BuildContext context, {
  required Color initial,
  String title = '自定义颜色',
}) {
  final picked = ValueNotifier<Color>(initial);
  return showAppDialog<Color>(
    context: context,
    title: title,
    icon: Icons.colorize_rounded,
    showCloseButton: true,
    barrierDismissible: true,
    content: _HsvWheel(
      initial: initial,
      onChanged: (color) => picked.value = color,
    ),
    actions: [
      AppDialogAction(
        label: '取消',
        onPressed: () => Navigator.of(context).pop(),
      ),
      AppDialogAction(
        label: '使用',
        variant: AppDialogActionVariant.primary,
        onPressed: () => Navigator.of(context).pop(picked.value),
      ),
    ],
  ).whenComplete(picked.dispose);
}

class _HsvWheel extends StatefulWidget {
  const _HsvWheel({required this.initial, required this.onChanged});

  final Color initial;
  final ValueChanged<Color> onChanged;

  @override
  State<_HsvWheel> createState() => _HsvWheelState();
}

class _HsvWheelState extends State<_HsvWheel> {
  late HSVColor _value = HSVColor.fromColor(widget.initial);

  void _update(HSVColor next) {
    setState(() => _value = next);
    widget.onChanged(next.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final preview = _value.toColor();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 216,
          height: 216,
          child: _HueSaturationWheel(
            value: _value,
            onChanged: (hue, saturation) =>
                _update(_value.withHue(hue).withSaturation(saturation)),
          ),
        ),
        const SizedBox(height: 16),
        _ValueBar(
          color: _value.withValue(1).toColor(),
          value: _value.value,
          onChanged: (value) => _update(_value.withValue(value)),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.courseCardColor(
                  context,
                  preview,
                  customColorValue: preview.toARGB32(),
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.divider(context)),
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '#${formatHexColor(preview)}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '深色模式下会压到同一档亮度',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// 色相 + 浓度圆盘：绕圈是色相，半径是浓度。
class _HueSaturationWheel extends StatelessWidget {
  const _HueSaturationWheel({required this.value, required this.onChanged});

  final HSVColor value;
  final void Function(double hue, double saturation) onChanged;

  void _handle(Offset local, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 10;
    final delta = local - center;
    final distance = delta.distance;
    if (distance > radius + 14) return;
    // atan2 的 0 在右侧、顺时针为正，与 SweepGradient 的起点一致。
    var hue = delta.direction * 180 / math.pi;
    if (hue < 0) hue += 360;
    onChanged(hue, (distance / radius).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => _handle(details.localPosition, size),
          onPanUpdate: (details) => _handle(details.localPosition, size),
          child: CustomPaint(
            size: size,
            painter: _WheelPainter(
              value: value,
              trackColor: AppColors.isDark(context)
                  ? const Color(0xFF4B4566)
                  : const Color(0xFFE7E0F6),
            ),
          ),
        );
      },
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter({required this.value, required this.trackColor});

  final HSVColor value;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 10;
    final circle = Rect.fromCircle(center: center, radius: radius);

    // 12 段足够让肉眼看不到断层，又不用为每个像素建渐变。
    final hues = <Color>[
      for (var i = 0; i <= 360; i += 30)
        HSVColor.fromAHSV(1, (i % 360).toDouble(), 1, 1).toColor(),
    ];
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = SweepGradient(colors: hues).createShader(circle),
    );
    // 中心往边缘由白转透明 = 浓度从 0 到 1。
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white, Colors.white.withValues(alpha: 0)],
        ).createShader(circle),
    );
    // 明度用一层黑罩子压暗整块圆盘，和实际渲染一致。
    if (value.value < 1) {
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = Colors.black.withValues(alpha: 1 - value.value),
      );
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = trackColor,
    );

    // 当前色位置：角度方向是色相，半径方向是浓度。
    final radians = value.hue * math.pi / 180;
    final thumb =
        center +
        Offset(math.cos(radians), math.sin(radians)) *
            (value.saturation * radius);
    canvas.drawCircle(
      thumb,
      9,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white,
    );
    canvas.drawCircle(
      thumb,
      10.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black26,
    );
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.trackColor != trackColor;
}

/// 明度条：左黑右亮，指示点跟着拖动。
class _ValueBar extends StatelessWidget {
  const _ValueBar({
    required this.color,
    required this.value,
    required this.onChanged,
  });

  /// 当前色相 + 满明度时的颜色，用来画渐变右端。
  final Color color;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void handle(Offset local) =>
            onChanged((local.dx / width).clamp(0.0, 1.0));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => handle(details.localPosition),
          onPanUpdate: (details) => handle(details.localPosition),
          child: SizedBox(
            height: 28,
            width: width,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 14,
                  width: width,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [Colors.black, color]),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: AppColors.divider(context)),
                  ),
                ),
                Positioned(
                  left: (value * (width - 18)).clamp(0.0, width - 18),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black26),
                      boxShadow: const [
                        BoxShadow(color: Color(0x33000000), blurRadius: 4),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
