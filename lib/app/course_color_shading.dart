import 'package:flutter/material.dart';

/// 把浅色卡片的底色推导成深色主题下的对应底色。
///
/// 以前深色模式靠一张 40 项的手写色表，表外的颜色（其它配色集的色、用户
/// 自定义色）统一走 `alphaBlend(color, 0.28, #3B3655)`，出来是发灰的低对比
/// 颜色，和旁边卡片明显不是一族。这里改成按目标相对亮度反解明度：
///
/// 1. 保留色相，把饱和度压到「能看出颜色但不刺眼」的区间；
/// 2. 二分明度，让结果落在深色卡片的相对亮度带里，保证白色正文有足够对比度；
/// 3. 结果缓存，同一色值只算一次。
///
/// 目标亮度取 0.085 左右：白字对比度约 6.5:1，既够读，又比纯色块更有层次。
Color darkCourseSurface(Color lightColor) {
  final cached = _cache[lightColor.toARGB32()];
  if (cached != null) return cached;

  final hsl = HSLColor.fromColor(lightColor);
  // 高饱和的亮色直接搬进深色会显得刺眼，压到中间偏低；灰度色保留一点颜色倾向。
  final saturation = (hsl.saturation * 0.62 + 0.16).clamp(0.16, 0.46);
  final result = _solveLightness(hsl.hue, saturation);
  _cache[lightColor.toARGB32()] = result;
  return result;
}

const _targetLuminance = 0.085;
const _luminanceTolerance = 0.008;

final _cache = <int, Color>{};

Color _solveLightness(double hue, double saturation) {
  var low = 0.05;
  var high = 0.55;
  var best = HSLColor.fromAHSL(1, hue, saturation, low).toColor();
  for (var i = 0; i < 18; i++) {
    final mid = (low + high) / 2;
    final candidate = HSLColor.fromAHSL(1, hue, saturation, mid).toColor();
    best = candidate;
    final luminance = candidate.computeLuminance();
    if ((luminance - _targetLuminance).abs() <= _luminanceTolerance) {
      return candidate;
    }
    if (luminance > _targetLuminance) {
      high = mid;
    } else {
      low = mid;
    }
  }
  return best;
}

/// 这张深色卡片上应该用白色还是深色的正文色。
Color onDarkCourseSurface(Color surface) =>
    surface.computeLuminance() > 0.35 ? const Color(0xFF241F35) : Colors.white;

/// 深色卡片底色的中间调，用于卡片内的次一级说明文字。
Color secondaryOnDarkCourseSurface(Color surface) {
  final base = onDarkCourseSurface(surface);
  return base == Colors.white
      ? Colors.white.withValues(alpha: 0.78)
      : const Color(0xFF4A4160);
}
