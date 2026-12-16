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

/// 应用中心入口图标的「减淡底色」：保留主题色色相，提亮、降饱和成淡色块。
///
/// 比直接用 `primaryContainer` 更贴主题色——后者经过 M3 色调板映射，某些
/// seed（如红、青）会偏灰或偏粉，看不出是「主题色的淡版」。这里固定取
/// hue，明度锁 0.90、饱和度压到 0.35，得到一族稳定的淡色底。
Color appIconTintFromAccent(Color accent) {
  final hsl = HSLColor.fromColor(accent);
  return HSLColor.fromAHSL(1, hsl.hue, 0.35, 0.90).toColor();
}

/// 全局统一的「次要色 / 淡底」：与应用中心图标底色使用同一套减淡算法。
///
/// 以前用 M3 `primaryContainer`，某些 seed（如青）会被色调板映射成高饱和的
/// 鲜亮浅蓝，和图标那种低饱和淡底放在一起明显不是一族。这里直接复用
/// [appIconTintFromAccent] 的 hue + 固定饱和/明度配方，让导航选中胶囊、
/// 占位底、序号底等所有淡底都跟图标同步。
///
/// 深色主题下浅底会让 M3 的浅色 primary 文字看不清，因此再过一遍
/// [darkCourseSurface] 压到低亮度带（色相仍来自同一套派生）。
Color secondarySurfaceFromAccent(Color accent, {required bool dark}) {
  final tint = appIconTintFromAccent(accent);
  return dark ? darkCourseSurface(tint) : tint;
}

/// 应用中心入口图标的「加深线条色」：保留主题色色相，压暗、提饱和成深线条。
///
/// 与原淡底配对的深紫（0xFF4B3B82）相对：明度锁 0.32、饱和度 0.55，
/// 任意主题色都能得到同色系的深线条，且在淡底上有足够对比度。
Color appIconInkFromAccent(Color accent) {
  final hsl = HSLColor.fromColor(accent);
  return HSLColor.fromAHSL(1, hsl.hue, 0.55, 0.32).toColor();
}

/// 把任意主题色投影成课表顶部 Hero 的表面色。
///
/// 保留色相、压到中低饱和（避免亮黄/荧光绿刺眼），再把相对亮度锁到
/// 「白字 ≥ 4.5:1」的区间：浅色约 0.16、深色约 0.15。原先浅色锁 0.28，
/// 白字只有约 3.0:1，12–14px 的姓名/状态文字不达标。
Color heroSurfaceFromAccent(Color accent, {required bool dark}) {
  final hsl = HSLColor.fromColor(accent);
  final saturation = (hsl.saturation * 0.55 + 0.20).clamp(0.20, 0.55);
  return _solveLightness(hsl.hue, saturation, target: dark ? 0.13 : 0.16);
}

/// 扫码登录卡头部的品牌渐变：从主题色派生同色相的一深一浅两色。
///
/// 两端都锁在中低亮度带（0.12 / 0.18），比 Hero 表面更深一档。这样无论
/// 用户选什么主题色（含亮黄），头部固定用的白色标题都有 >= 4.5:1 的对比度。
List<Color> brandGradientFromAccent(Color accent) {
  final hsl = HSLColor.fromColor(accent);
  final saturation = (hsl.saturation * 0.6 + 0.20).clamp(0.20, 0.60);
  return [
    _solveLightness(hsl.hue, saturation, target: 0.12),
    _solveLightness(hsl.hue, saturation, target: 0.18),
  ];
}

Color _solveLightness(
  double hue,
  double saturation, {
  double target = _targetLuminance,
}) {
  // 上限要够高：紫色这类色相在 lightness=0.55 时相对亮度仅约 0.12，
  // 够不到 Hero 浅色目标 0.28；放宽到 0.95 二分才能收敛到目标亮度带。
  // 二分对亮度单调，放宽上限不影响原课程卡片 0.085 目标的收敛结果。
  var low = 0.05;
  var high = 0.95;
  var best = HSLColor.fromAHSL(1, hue, saturation, low).toColor();
  for (var i = 0; i < 18; i++) {
    final mid = (low + high) / 2;
    final candidate = HSLColor.fromAHSL(1, hue, saturation, mid).toColor();
    best = candidate;
    final luminance = candidate.computeLuminance();
    if ((luminance - target).abs() <= _luminanceTolerance) {
      return candidate;
    }
    if (luminance > target) {
      high = mid;
    } else {
      low = mid;
    }
  }
  return best;
}

/// 桌面宽屏课程卡的「低饱和」表面色。
///
/// 桌面观看距离近、颜色面积大，保留可辨色的相但把饱和度压低、明度抬高，
/// 让相邻课程卡不再是一排荧光色块。用于桌面宽屏卡片；手机卡片保持原色，
/// 避免把移动端一起改掉。
Color desktopCourseSurface(Color lightColor, {required bool dark}) {
  final hsl = HSLColor.fromColor(lightColor);
  if (dark) {
    final saturation = (hsl.saturation * 0.72).clamp(0.0, 0.32);
    return HSLColor.fromAHSL(1, hsl.hue, saturation, hsl.lightness).toColor();
  }
  final saturation = (hsl.saturation * 0.45 + 0.04).clamp(0.04, 0.30);
  final lightness = (hsl.lightness * 0.30 + 0.68).clamp(0.84, 0.93);
  return HSLColor.fromAHSL(1, hsl.hue, saturation, lightness).toColor();
}

/// 宽屏课程卡左侧 3px 指示条的颜色。
///
/// 与低饱和底色同一色相，但抬高对比度，让人靠左侧竖条就能扫出课程 Identity。
Color desktopCourseIndicator(Color cardSurface) {
  final hsl = HSLColor.fromColor(cardSurface);
  final lightSurface = cardSurface.computeLuminance() > 0.32;
  final saturation = (hsl.saturation * 0.8 + 0.35).clamp(0.35, 0.70);
  // 浅底上的 3px 竖条要能一眼扫出来，明度压到 0.34；深底上用更亮的同色相。
  final lightness = lightSurface ? 0.34 : 0.76;
  return HSLColor.fromAHSL(1, hsl.hue, saturation, lightness).toColor();
}

/// 这张深色卡片上应该用白色还是深色的正文色。
Color onDarkCourseSurface(Color surface) =>
    surface.computeLuminance() > 0.35 ? const Color(0xFF241F35) : Colors.white;

/// 对比度（WCAG 相对亮度公式），仅用于在两种墨色里挑更清楚的那个。
double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// 课程卡片正文墨色：按卡片实际亮度在深/浅两种墨色里选对比更高的那个。
///
/// 不能按「深色主题就白字、浅色主题就深字」硬分：浅色主题的课程卡是各种
/// 柔和色（从浅黄到中紫都有），用户还能给单门课自选任意 Hex，同一个
/// `textPrimary` 在蓝卡上够、在紫卡上就不够。这里对每张卡的实际底色算一次，
/// 哪种墨色对比度高用哪种（分界约在亮度 0.24，两端都能做到 ≥4.5:1）。
Color courseCardInk(Color surface) {
  const darkInk = Color(0xFF241F35);
  return _contrastRatio(darkInk, surface) >=
          _contrastRatio(Colors.white, surface)
      ? darkInk
      : Colors.white;
}

/// 课程卡片次要文字（教室 / 节次）墨色，比正文弱一档但仍要能读。
///
/// 深底用 84% 白（在深色卡 ≈6.6:1），浅底用压深的灰紫（最深的柔和色卡上也有
/// 4.6:1 以上）。此前直接复用 `AppColors.textSecondary`（#665C7E），在蓝/紫
/// 课程卡上只有 2.4~3.9:1。
Color courseCardMutedInk(Color surface) {
  final ink = courseCardInk(surface);
  return ink == Colors.white
      ? Colors.white.withValues(alpha: 0.84)
      : const Color(0xFF3F3557);
}
