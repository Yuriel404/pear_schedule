import 'package:flutter/material.dart';

import '../data/course_color_palette.dart';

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

  static Color courseCardColor(
    BuildContext context,
    Color lightColor, {
    CourseColorScheme scheme = CourseColorScheme.fresh,
    int? customColorValue,
  }) {
    final mappedLightColor = customColorValue == null
        ? courseColorForScheme(lightColor, scheme)
        : Color(customColorValue);
    if (!isDark(context)) {
      return mappedLightColor;
    }

    const darkPaletteMap = {
      0xFF8FD3C7: Color(0xFF2E5E5A),
      0xFFF6C177: Color(0xFF7A5A22),
      0xFF8DB6F7: Color(0xFF31558F),
      0xFFA9D18E: Color(0xFF446B34),
      0xFFB39DDB: Color(0xFF57437A),
      0xFFF4A7A7: Color(0xFF7A4343),
      0xFF9CC5E7: Color(0xFF385D7A),
      0xFFF2B8A0: Color(0xFF7C4E3C),
      0xFFAED9A0: Color(0xFF47683C),
      0xFFFFD6A5: Color(0xFF7A6034),
      0xFFA0C4FF: Color(0xFF375986),
      0xFFCDB4DB: Color(0xFF5D486E),
      0xFF90DBF4: Color(0xFF2F6376),
      0xFFFFC8DD: Color(0xFF7A4860),
      0xFFBDE0FE: Color(0xFF45627C),
      0xFFD9ED92: Color(0xFF63702F),
      0xFFFFADAD: Color(0xFF7B4343),
      0xFFCAFFBF: Color(0xFF466C41),
      0xFFFDFFB6: Color(0xFF76753B),
      0xFFA8DADC: Color(0xFF366568),
      0xFFE9C46A: Color(0xFF735B24),
      0xFFD6C7FF: Color(0xFF52407A),
      0xFFBFD9FF: Color(0xFF3E5E86),
      0xFFFFD6E5: Color(0xFF764B63),
      0xFFCDECCF: Color(0xFF45644A),
      0xFFFFE0B8: Color(0xFF78603A),
      0xFFFFD9C0: Color(0xFF7A5644),
      0xFFB8E1FF: Color(0xFF3D6388),
      0xFFE6D0FF: Color(0xFF5D4979),
      0xFFB7E4C7: Color(0xFF41634D),
      0xFFFFE8A3: Color(0xFF7B7134),
      0xFFFFC6D9: Color(0xFF7A4A5F),
      0xFFC7F0DB: Color(0xFF3C6655),
      0xFFC9D7FF: Color(0xFF425A84),
      0xFFFFD7BA: Color(0xFF7C573C),
      0xFFD6F5B0: Color(0xFF587033),
      0xFFBEE9E8: Color(0xFF3B6767),
      0xFFF9C89B: Color(0xFF7B5336),
      0xFFE3C8FF: Color(0xFF624680),
      0xFFFFDCE8: Color(0xFF764E63),
    };

    final mapped = darkPaletteMap[mappedLightColor.toARGB32()];
    if (mapped != null) {
      return mapped;
    }

    return Color.alphaBlend(
      mappedLightColor.withValues(alpha: 0.28),
      const Color(0xFF3B3655),
    );
  }
}
