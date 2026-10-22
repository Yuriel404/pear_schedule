import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_theme.dart';

void main() {
  test('浅色和深色主题沿用当前的 Material 3 基础配置', () {
    final light = AppTheme.light(snackBarBehavior: SnackBarBehavior.fixed);
    final dark = AppTheme.dark(snackBarBehavior: SnackBarBehavior.floating);

    expect(light.useMaterial3, isTrue);
    expect(light.brightness, Brightness.light);
    expect(light.scaffoldBackgroundColor, const Color(0xFFF8F4FF));
    expect(light.snackBarTheme.behavior, SnackBarBehavior.fixed);
    expect(light.navigationBarTheme.backgroundColor, Colors.white);
    expect(light.navigationBarTheme.height, 72);
    expect(
      light.segmentedButtonTheme.style?.minimumSize?.resolve({}),
      const Size(0, 36),
    );
    expect(
      light.segmentedButtonTheme.style?.shape?.resolve({}),
      isA<StadiumBorder>(),
    );
    expect(
      light.segmentedButtonTheme.style?.foregroundColor?.resolve({
        WidgetState.selected,
      }),
      light.colorScheme.primary,
    );
    expect(
      light.segmentedButtonTheme.style?.backgroundColor?.resolve({
        WidgetState.selected,
      }),
      light.colorScheme.surface,
    );

    expect(dark.useMaterial3, isTrue);
    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF2A263D));
    expect(dark.snackBarTheme.behavior, SnackBarBehavior.floating);
  });
}
