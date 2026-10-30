import 'package:text_spacing/text_spacing.dart';
// Miuix Flutter 移植版 - Button
// 源自 compose-miuix-ui/miuix 的 Button.kt。
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/material.dart';

import '../foundation/miuix_content_color.dart';
import '../foundation/miuix_pressable.dart';
import '../foundation/miuix_squircle.dart';
import '../theme/miuix_text_styles.dart';
import '../theme/miuix_theme.dart';

/// Button 颜色配置。对应 Kotlin `ButtonColors`。
@immutable
class MiuixButtonColors {
  const MiuixButtonColors({
    required this.color,
    required this.disabledColor,
    required this.contentColor,
    required this.disabledContentColor,
  });

  final Color color;
  final Color disabledColor;
  final Color contentColor;
  final Color disabledContentColor;
}

/// Button 默认值。对应 Kotlin `ButtonDefaults`。
class MiuixButtonDefaults {
  MiuixButtonDefaults._();

  static const double minWidth = 58;
  static const double minHeight = 44;
  static const double cornerRadius = 16;
  static const EdgeInsets insideMargin = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 11,
  );

  /// 默认次级按钮颜色。
  static MiuixButtonColors buttonColors(
    BuildContext context, {
    MiuixActionRole role = MiuixActionRole.normal,
    bool selected = false,
  }) {
    final c = MiuixTheme.of(context).colors;
    if (selected) {
      return MiuixButtonColors(
        color: role == MiuixActionRole.destructive
            ? c.errorContainer
            : c.primaryContainer,
        disabledColor: c.disabledSecondaryVariant,
        contentColor: role == MiuixActionRole.destructive
            ? c.onErrorContainer
            : c.onPrimaryContainer,
        disabledContentColor: c.disabledOnSecondaryVariant,
      );
    }
    return MiuixButtonColors(
      color: switch (role) {
        MiuixActionRole.normal => c.secondaryVariant,
        MiuixActionRole.primary => c.primary,
        MiuixActionRole.destructive => c.error,
      },
      disabledColor: c.disabledSecondaryVariant,
      contentColor: switch (role) {
        MiuixActionRole.normal => c.onSecondaryVariant,
        MiuixActionRole.primary => c.onPrimary,
        MiuixActionRole.destructive => c.onError,
      },
      disabledContentColor: c.disabledOnSecondaryVariant,
    );
  }

  /// 主色按钮颜色。
  static MiuixButtonColors buttonColorsPrimary(BuildContext context) {
    return buttonColors(context, role: MiuixActionRole.primary);
  }

  static MiuixButtonColors textButtonColors(
    BuildContext context, {
    MiuixActionRole role = MiuixActionRole.primary,
  }) => MiuixButtonColors(
    color: const Color(0x00000000),
    disabledColor: const Color(0x00000000),
    contentColor: miuixActionColor(context, role),
    disabledContentColor: MiuixTheme.of(context).colors.disabledOnSurface,
  );
}

/// Miuix 风格的按钮。对应 Kotlin `Button`。
class MiuixButton extends StatelessWidget {
  const MiuixButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.enabled = true,
    this.cornerRadius = MiuixButtonDefaults.cornerRadius,
    this.minWidth = MiuixButtonDefaults.minWidth,
    this.minHeight = MiuixButtonDefaults.minHeight,
    this.colors,
    this.role = MiuixActionRole.normal,
    this.selected = false,
    this.insideMargin = MiuixButtonDefaults.insideMargin,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool enabled;
  final double cornerRadius;
  final double minWidth;
  final double minHeight;
  final MiuixButtonColors? colors;
  final MiuixActionRole role;
  final bool selected;
  final EdgeInsetsGeometry insideMargin;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    final c =
        colors ??
        MiuixButtonDefaults.buttonColors(
          context,
          role: role,
          selected: selected,
        );
    final effectiveEnabled = enabled && onPressed != null;
    final containerColor = effectiveEnabled ? c.color : c.disabledColor;
    final txtColor = effectiveEnabled ? c.contentColor : c.disabledContentColor;
    final shape = MiuixSquircleBorder(cornerRadius: cornerRadius);
    final radius = BorderRadius.circular(cornerRadius);

    Widget content = ConstrainedBox(
      constraints: BoxConstraints(minWidth: minWidth, minHeight: minHeight),
      child: Padding(
        padding: insideMargin,
        child: DefaultTextStyle.merge(
          textAlign: TextAlign.center,
          // 显式注入 txtColor，使 Flutter 内置 Text 也能正确取色。
          // MiuixContentColor 仅对 MiuixText / MiuixIcon 生效，对 Text 无效，
          // 不在此 merge 会导致 disabled 态文字色不变（与 enabled 难以区分）。
          style: theme.textStyles.button
              .copyWith(color: txtColor)
              .withMiuixWeight(theme.fontWeightAdjustment),
          child: IconTheme.merge(
            data: IconThemeData(color: txtColor, size: 20),
            child: child,
          ),
        ),
      ),
    );

    content = MiuixContentColor(
      color: txtColor,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: containerColor, shape: shape),
        // factor=1：贴内容尺寸（对应 Compose defaultMinSize 语义；不设 factor
        // 时 Center 在有界宽松约束下会把按钮撑满可用宽度）。
        child: Center(widthFactor: 1, heightFactor: 1, child: content),
      ),
    );

    return MiuixPressable(
      onPressed: effectiveEnabled ? onPressed : null,
      enabled: effectiveEnabled,
      borderRadius: radius,
      overlayColor: txtColor,
      child: Semantics(selected: selected, child: content),
    );
  }
}

/// 文本按钮。对应 Kotlin `TextButton`。
class MiuixTextButton extends StatelessWidget {
  const MiuixTextButton(
    this.text, {
    super.key,
    required this.onPressed,
    this.enabled = true,
    this.cornerRadius = MiuixButtonDefaults.cornerRadius,
    this.minWidth = MiuixButtonDefaults.minWidth,
    this.minHeight = MiuixButtonDefaults.minHeight,
    this.colors,
    this.insideMargin = MiuixButtonDefaults.insideMargin,
    this.textStyle,
    this.role = MiuixActionRole.primary,
  });

  final String text;
  final VoidCallback? onPressed;
  final bool enabled;
  final double cornerRadius;
  final double minWidth;
  final double minHeight;
  final MiuixButtonColors? colors;
  final EdgeInsetsGeometry insideMargin;
  final TextStyle? textStyle;
  final MiuixActionRole role;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    return MiuixButton(
      onPressed: onPressed,
      enabled: enabled,
      cornerRadius: cornerRadius,
      minWidth: minWidth,
      minHeight: minHeight,
      colors:
          colors ?? MiuixButtonDefaults.textButtonColors(context, role: role),
      insideMargin: insideMargin,
      child: AutoSpacingText(
        text,
        style: (textStyle ?? theme.textStyles.button).withMiuixWeight(
          theme.fontWeightAdjustment,
        ),
      ),
    );
  }
}
