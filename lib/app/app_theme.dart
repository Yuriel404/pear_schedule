import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import 'app_colors.dart';

class AppTheme {
  static final _textStyles = defaultTextStyles().copy(
    subtitle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
  );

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
      textStyles: _textStyles,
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

  // Material 页面与 Miuix 控件共享配色，路由和业务组件沿用现有接口。
  static ThemeData material(
    Brightness brightness, {
    required bool floatingSnackBar,
  }) {
    final miuixTheme = miuix(brightness);
    final colors = miuixTheme.colors;
    return ThemeData(
      useMaterial3: true,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: AppColors.primary,
            brightness: brightness,
          ).copyWith(
            primary: colors.primary,
            onPrimary: colors.onPrimary,
            primaryContainer: colors.primaryContainer,
            onPrimaryContainer: colors.onPrimaryContainer,
            secondary: colors.secondary,
            onSecondary: colors.onSecondary,
            secondaryContainer: colors.secondaryContainer,
            onSecondaryContainer: colors.onSecondaryContainer,
            surface: colors.surface,
            onSurface: colors.onSurface,
            surfaceContainer: colors.surfaceContainer,
            surfaceContainerHigh: colors.surfaceContainerHigh,
            surfaceContainerHighest: colors.surfaceContainerHighest,
            onSurfaceVariant: colors.onSurfaceVariantSummary,
            outline: colors.outline,
            outlineVariant: colors.dividerLine,
            error: colors.error,
            onError: colors.onError,
            errorContainer: colors.errorContainer,
            onErrorContainer: colors.onErrorContainer,
          ),
      scaffoldBackgroundColor: colors.surface,
      snackBarTheme: SnackBarThemeData(
        behavior: floatingSnackBar
            ? SnackBarBehavior.floating
            : SnackBarBehavior.fixed,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
    );
  }
}
