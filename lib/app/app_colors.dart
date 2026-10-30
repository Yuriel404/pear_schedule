import 'package:flutter/cupertino.dart';

import 'package:flutter_miuix/miuix.dart';

class AppColors {
  static const primary = Color(0xFF0091FF);
  static const primaryDeep = Color(0xFF0088FF);
  static const errorLight = Color(0xFFFF383C);
  static const errorDark = Color(0xFFFF4245);

  static bool isDark(BuildContext context) =>
      MiuixTheme.of(context).brightness == Brightness.dark;

  static Color accent(BuildContext context) =>
      MiuixTheme.of(context).colors.primary;

  static Color destructive(BuildContext context) =>
      MiuixTheme.of(context).colors.error;

  static Color warning(BuildContext context) => isDark(context)
      ? CupertinoColors.systemOrange.darkColor
      : CupertinoColors.systemOrange.color;

  static Color success(BuildContext context) => isDark(context)
      ? CupertinoColors.systemGreen.darkColor
      : CupertinoColors.systemGreen.color;

  static Color accentContainer(BuildContext context) =>
      MiuixTheme.of(context).colors.primaryContainer;

  static Color card(BuildContext context) =>
      MiuixTheme.of(context).colors.surfaceContainer;

  static Color cardSoft(BuildContext context) =>
      MiuixTheme.of(context).colors.secondaryVariant;

  static Color textPrimary(BuildContext context) =>
      MiuixTheme.of(context).colors.onSurface;

  static Color textSecondary(BuildContext context) =>
      MiuixTheme.of(context).colors.onSurfaceVariantSummary;

  static Color divider(BuildContext context) =>
      MiuixTheme.of(context).colors.dividerLine;

  static Color shadow(BuildContext context) =>
      isDark(context) ? const Color(0x22000000) : const Color(0x120F172A);

  static Color placeholderTint(BuildContext context) =>
      MiuixTheme.of(context).colors.secondaryVariant;

  static Color appIconBackground(BuildContext context) =>
      MiuixTheme.of(context).colors.primaryContainer;

  static Color appIconForeground(BuildContext context) =>
      MiuixTheme.of(context).colors.primary;

  static Color scheduleOverlay(BuildContext context) =>
      scheduleGridBackground(context).withValues(alpha: 0.55);

  static Color scheduleGridBackground(BuildContext context) => isDark(context)
      ? CupertinoColors.secondarySystemGroupedBackground.darkColor
      : CupertinoColors.secondarySystemGroupedBackground.color;

  static Color courseCardColor(BuildContext context, Color lightColor) {
    if (!isDark(context)) {
      return lightColor;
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

    final mapped = darkPaletteMap[lightColor.toARGB32()];
    if (mapped != null) {
      return mapped;
    }

    return Color.alphaBlend(
      lightColor.withValues(alpha: 0.28),
      CupertinoColors.secondarySystemGroupedBackground.darkColor,
    );
  }
}
