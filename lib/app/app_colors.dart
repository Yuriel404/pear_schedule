import 'package:flutter/material.dart';

import '../data/course_color_sets.dart';
import 'course_color_shading.dart';

class AppColors {
  static const primary = Color(0xFF9A8AE6);
  static const primaryDeep = Color(0xFF7F6DCE);
  static const primaryTint = Color(0xFFE9E3FF);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color card(BuildContext context) =>
      isDark(context) ? const Color(0xFF322E48) : Colors.white;

  static Color cardSoft(BuildContext context) =>
      isDark(context) ? const Color(0xFF3B3655) : const Color(0xFFF7F4FF);

  static Color navBackground(BuildContext context) =>
      isDark(context) ? const Color(0xFF302C45) : Colors.white;

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? const Color(0xFFF7F4FF) : const Color(0xFF30264C);

  static Color textSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFFD2CBE8) : const Color(0xFF7E719C);

  static Color divider(BuildContext context) =>
      isDark(context) ? const Color(0xFF4B4566) : const Color(0xFFE7E0F6);

  static Color shadow(BuildContext context) =>
      isDark(context) ? const Color(0x22000000) : const Color(0x120F172A);

  static Color placeholderTint(BuildContext context) =>
      isDark(context) ? const Color(0xFFE5DDF8) : const Color(0xFFEDE7FF);

  static Color dropdownSurface(BuildContext context) =>
      isDark(context) ? const Color(0xFF433D61) : const Color(0xFFF7F4FF);

  /// 应用中心入口图标块的统一底色。
  ///
  /// 以前每个入口自带一个相近但不同的淡紫，浅色模式下直接当底色用，十张卡片
  /// 摆在一起深浅肉眼可辨，像是色值没对齐。这里收敛成品牌浅紫一个色值，
  /// 入口之间只靠图标形状和文字区分。
  static Color appIconBackground(BuildContext context) {
    if (!isDark(context)) {
      return primaryTint;
    }
    return Color.alphaBlend(
      primaryTint.withValues(alpha: 0.16),
      const Color(0xFF433D61),
    );
  }

  /// 应用中心入口图标的前景色，与统一底色配套，全部入口共用一个色值。
  static Color appIconForeground(BuildContext context) {
    if (!isDark(context)) {
      return const Color(0xFF4B3B82);
    }
    return Color.lerp(primaryTint, const Color(0xFFD8CDF8), 0.55)!;
  }

  /// 顶部信息区底色：取原渐变里最深的一端，保留品牌观感但不再使用渐变。
  ///
  /// Material 3 的大面积容器用纯色表面表达层级，渐变既不属于 surface 层级，
  /// 也会让同一行文字的对比度随位置变化，故这里收敛成单一色值。
  static Color heroSurface(BuildContext context) =>
      isDark(context) ? const Color(0xFF6F61A8) : const Color(0xFF9988E6);

  static Color scheduleOverlay(BuildContext context) =>
      isDark(context) ? const Color(0x84322E48) : const Color(0x8CFBF8FF);

  static Color scheduleGridBackground(BuildContext context) =>
      isDark(context) ? const Color(0xFF322E48) : const Color(0xFFFBF8FF);

  /// 课程卡片底色。
  ///
  /// 顺序是：先按当前配色集把「基准色」解析成浅色主题下的实际颜色，如果这门课
  /// 被单独指定过颜色则直接用它；深色主题再统一过一遍 [darkCourseSurface]。
  ///
  /// 深色这一层以前是一张 40 项手写色表 + `alphaBlend` 兜底，表外的颜色（其它
  /// 配色集的色、自定义色）会变成发灰的低对比色块，和旁边卡片明显不是一族。
  /// 现在统一按目标亮度反解，任意色值都有稳定的对比度和可辨认的色相。
  static Color courseCardColor(
    BuildContext context,
    Color lightColor, {
    CourseColorSet? colorSet,
    int? customColorValue,
  }) {
    final mappedLightColor = customColorValue == null
        ? (colorSet == null
              ? lightColor
              : courseColorInSet(lightColor, colorSet))
        : Color(customColorValue);
    if (!isDark(context)) {
      return mappedLightColor;
    }
    return darkCourseSurface(mappedLightColor);
  }
}
