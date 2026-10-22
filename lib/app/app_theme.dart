import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';

/// 应用级 Material 3 主题。
///
/// 视觉细节逐步向组件主题和 `ColorScheme` 收敛，页面内不再各自拼装基础样式。
abstract final class AppTheme {
  static ThemeData light({required SnackBarBehavior snackBarBehavior}) {
    return _build(
      brightness: Brightness.light,
      snackBarBehavior: snackBarBehavior,
    );
  }

  static ThemeData dark({required SnackBarBehavior snackBarBehavior}) {
    return _build(
      brightness: Brightness.dark,
      snackBarBehavior: snackBarBehavior,
    );
  }

  static ThemeData _build({
    required Brightness brightness,
    required SnackBarBehavior snackBarBehavior,
  }) {
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: brightness,
      ),
      scaffoldBackgroundColor: isDark
          ? const Color(0xFF2A263D)
          : const Color(0xFFF8F4FF),
      snackBarTheme: SnackBarThemeData(behavior: snackBarBehavior),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
    );
  }
}
