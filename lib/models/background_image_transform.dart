import 'dart:convert';

/// 课表背景图的显示变换。
///
/// 偏移使用预览区域宽高的比例，避免横竖屏或不同尺寸控件上位置漂移。
class BackgroundImageTransform {
  const BackgroundImageTransform({
    this.scale = 1,
    this.offsetX = 0,
    this.offsetY = 0,
    this.rotationDegrees = 0,
  });

  static const identity = BackgroundImageTransform();

  final double scale;
  final double offsetX;
  final double offsetY;
  final double rotationDegrees;

  double get rotationRadians => rotationDegrees * 3.141592653589793 / 180;

  BackgroundImageTransform copyWith({
    double? scale,
    double? offsetX,
    double? offsetY,
    double? rotationDegrees,
  }) {
    return BackgroundImageTransform(
      scale: scale ?? this.scale,
      offsetX: offsetX ?? this.offsetX,
      offsetY: offsetY ?? this.offsetY,
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
    ).normalized();
  }

  BackgroundImageTransform normalized() {
    var rotation = rotationDegrees % 360;
    if (rotation > 180) rotation -= 360;
    if (rotation < -180) rotation += 360;
    return BackgroundImageTransform(
      scale: scale.clamp(1.0, 4.0).toDouble(),
      offsetX: offsetX.clamp(-1.5, 1.5).toDouble(),
      offsetY: offsetY.clamp(-1.5, 1.5).toDouble(),
      rotationDegrees: rotation,
    );
  }

  Map<String, Object?> toJson() => {
    'scale': scale,
    'offsetX': offsetX,
    'offsetY': offsetY,
    'rotationDegrees': rotationDegrees,
  };

  String encode() => jsonEncode(toJson());

  static BackgroundImageTransform fromJson(Map<String, dynamic> json) {
    double value(String key, double fallback) {
      final raw = json[key];
      if (raw is num) return raw.toDouble();
      return double.tryParse(raw?.toString() ?? '') ?? fallback;
    }

    return BackgroundImageTransform(
      scale: value('scale', 1),
      offsetX: value('offsetX', 0),
      offsetY: value('offsetY', 0),
      rotationDegrees: value('rotationDegrees', 0),
    ).normalized();
  }

  static BackgroundImageTransform decode(String? raw) {
    if (raw == null || raw.isEmpty) return identity;
    try {
      final value = jsonDecode(raw);
      return value is Map<String, dynamic>
          ? fromJson(value)
          : value is Map
          ? fromJson(Map<String, dynamic>.from(value))
          : identity;
    } catch (_) {
      return identity;
    }
  }
}
