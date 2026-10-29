import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import 'app_colors.dart';

class AppTheme {
  static final _textStyles = defaultTextStyles().copy(
    subtitle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
  );

  static final light = MiuixThemeData.light(
    textStyles: _textStyles,
    colors: lightColorScheme().copy(
      primary: AppColors.primaryDeep,
      primaryVariant: AppColors.primaryDeep,
      onPrimaryVariant: AppColors.primaryTint,
      primaryContainer: AppColors.primaryTint,
      onPrimaryContainer: const Color(0xFF30264C),
      disabledPrimary: AppColors.primaryTint,
      disabledPrimaryButton: AppColors.primaryTint,
      disabledPrimarySlider: AppColors.primaryTint,
      tertiaryContainer: AppColors.primaryTint,
      onTertiaryContainer: AppColors.primaryDeep,
    ),
  );
  static final dark = MiuixThemeData.dark(
    textStyles: _textStyles,
    colors: darkColorScheme().copy(
      primary: AppColors.primary,
      onPrimary: const Color(0xFF242038),
      primaryVariant: AppColors.primaryDeep,
      onPrimaryVariant: AppColors.primaryTint,
      primaryContainer: const Color(0xFF40365E),
      onPrimaryContainer: AppColors.primaryTint,
      disabledPrimary: const Color(0xFF40365E),
      disabledPrimaryButton: const Color(0xFF40365E),
      disabledPrimarySlider: const Color(0xFF40365E),
      tertiaryContainer: const Color(0xFF40365E),
      onTertiaryContainer: AppColors.primary,
    ),
  );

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
