import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter_miuix/miuix.dart';

import 'app_colors.dart';
import 'app_typography.dart';

class AppTheme {
  static final light = _theme(Brightness.light);
  static final dark = _theme(Brightness.dark);

  static MiuixThemeData _theme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    Color resolve(CupertinoDynamicColor color) =>
        isDark ? color.darkColor : color.color;

    final accent = isDark ? AppColors.primary : AppColors.primaryDeep;
    final background = resolve(CupertinoColors.systemGroupedBackground);
    final card = resolve(CupertinoColors.secondarySystemGroupedBackground);
    final fill = resolve(CupertinoColors.tertiarySystemGroupedBackground);
    final controlFill = Color.alphaBlend(
      resolve(CupertinoColors.secondarySystemFill),
      card,
    );
    final label = resolve(CupertinoColors.label);
    final secondaryLabel = resolve(CupertinoColors.secondaryLabel);
    final tertiaryLabel = resolve(CupertinoColors.tertiaryLabel);
    final tinted = Color.alphaBlend(accent.withValues(alpha: 0.12), card);
    final error = isDark ? AppColors.errorDark : AppColors.errorLight;
    final defaults = isDark ? darkColorScheme() : lightColorScheme();
    return MiuixThemeData(
      brightness: brightness,
      textStyles: AppTypography.miuix,
      colors: defaults.copy(
        primary: accent,
        onPrimary: Colors.white,
        primaryVariant: accent,
        onPrimaryVariant: Colors.white,
        primaryContainer: tinted,
        onPrimaryContainer: accent,
        disabledPrimary: fill,
        disabledOnPrimary: tertiaryLabel,
        disabledPrimaryButton: controlFill,
        disabledOnPrimaryButton: tertiaryLabel,
        disabledPrimarySlider: fill,
        secondary: resolve(CupertinoColors.systemGrey4),
        onSecondary: Colors.white,
        secondaryVariant: controlFill,
        onSecondaryVariant: label,
        disabledSecondary: fill,
        disabledOnSecondary: tertiaryLabel,
        disabledSecondaryVariant: controlFill,
        disabledOnSecondaryVariant: tertiaryLabel,
        secondaryContainer: controlFill,
        onSecondaryContainer: secondaryLabel,
        secondaryContainerVariant: fill,
        onSecondaryContainerVariant: secondaryLabel,
        tertiaryContainer: tinted,
        onTertiaryContainer: accent,
        tertiaryContainerVariant: tinted,
        background: card,
        onBackground: label,
        onBackgroundVariant: secondaryLabel,
        surface: background,
        onSurface: label,
        surfaceVariant: card,
        onSurfaceSecondary: label,
        onSurfaceVariantSummary: secondaryLabel,
        onSurfaceVariantActions: tertiaryLabel,
        disabledOnSurface: tertiaryLabel,
        surfaceContainer: card,
        onSurfaceContainer: label,
        onSurfaceContainerVariant: secondaryLabel,
        surfaceContainerHigh: fill,
        onSurfaceContainerHigh: secondaryLabel,
        surfaceContainerHighest: isDark
            ? CupertinoColors.systemGrey4.darkColor
            : Colors.white,
        onSurfaceContainerHighest: label,
        outline: resolve(CupertinoColors.opaqueSeparator),
        dividerLine: resolve(CupertinoColors.separator),
        error: error,
        onError: Colors.white,
        errorContainer: Color.alphaBlend(error.withValues(alpha: 0.12), card),
        onErrorContainer: error,
        sliderKeyPoint: tertiaryLabel,
        sliderKeyPointForeground: accent,
        sliderBackground: resolve(CupertinoColors.tertiarySystemFill),
      ),
    );
  }

  static MiuixThemeData miuix(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}
