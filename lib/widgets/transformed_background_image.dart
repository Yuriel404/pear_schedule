import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/background_image_transform.dart';
import 'background_video_surface.dart';

/// 课表背景图的统一渲染层。
///
/// 图片先按 cover 填满控件，再应用位置、缩放与旋转。旋转时额外放大，
/// 避免画面四角露出空白。
class TransformedBackgroundImage extends StatelessWidget {
  const TransformedBackgroundImage({
    super.key,
    this.bytes,
    this.videoPath,
    required this.transform,
    this.opacity = 1,
  }) : assert(bytes != null || videoPath != null);

  final Uint8List? bytes;
  final String? videoPath;
  final BackgroundImageTransform transform;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final radians = transform.rotationRadians;
        final rotationCover = 1 + 0.42 * math.sin(2 * radians).abs();
        final effectiveScale = transform.scale * rotationCover;
        final matrix = Matrix4.identity()
          ..translateByDouble(
            transform.offsetX * width,
            transform.offsetY * height,
            0,
            1,
          )
          ..rotateZ(radians)
          ..scaleByDouble(effectiveScale, effectiveScale, 1, 1);
        return ClipRect(
          child: ColoredBox(
            color: Colors.transparent,
            child: Transform(
              alignment: Alignment.center,
              transform: matrix,
              child: Opacity(
                opacity: opacity.clamp(0.0, 1.0).toDouble(),
                child: _media(width: width, height: height),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _media({required double width, required double height}) {
    final path = videoPath?.trim() ?? '';
    if (path.isNotEmpty) {
      return BackgroundVideoSurface(key: ValueKey(path), path: path);
    }
    final imageBytes = bytes;
    if (imageBytes == null) return const SizedBox.shrink();
    return Image.memory(
      imageBytes,
      width: width,
      height: height,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
    );
  }
}
