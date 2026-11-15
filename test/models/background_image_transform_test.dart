import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/background_image_transform.dart';

void main() {
  test('背景图变换可持久化并限制异常范围', () {
    final transform = const BackgroundImageTransform(
      scale: 8,
      offsetX: -3,
      offsetY: 2,
      rotationDegrees: 450,
    ).normalized();
    final restored = BackgroundImageTransform.decode(transform.encode());

    expect(restored.scale, 4);
    expect(restored.offsetX, -1.5);
    expect(restored.offsetY, 1.5);
    expect(restored.rotationDegrees, 90);
  });

  test('损坏的变换存档回退到默认显示', () {
    final restored = BackgroundImageTransform.decode('{broken');

    expect(restored.scale, 1);
    expect(restored.offsetX, 0);
    expect(restored.offsetY, 0);
    expect(restored.rotationDegrees, 0);
  });
}
