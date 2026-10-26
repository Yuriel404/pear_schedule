import 'package:flutter/material.dart';

/// 周次下拉选择。
///
/// 颜色默认沿用「紫色药丸顶部栏」那套白色半透明样式；顶部栏切成 MD 风格时，
/// 由调用方传入 [foreground] / [fillColor] / [borderColor] 换成浅色表面配色，
/// 避免深色文字落在浅底上看不清。
class WeekSelector extends StatelessWidget {
  const WeekSelector({
    super.key,
    required this.compact,
    required this.value,
    required this.minWeek,
    required this.maxWeek,
    required this.onChanged,
    this.foreground,
    this.fillColor,
    this.borderColor,
  });

  final bool compact;
  final int value;
  final int minWeek;
  final int maxWeek;
  final ValueChanged<int>? onChanged;

  /// 文字与箭头颜色，默认白色。
  final Color? foreground;

  /// 输入框填充色，默认白色 10%。
  final Color? fillColor;

  /// 输入框描边色，默认白色 22%。
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fg = foreground ?? Colors.white;
    final fill = fillColor ?? Colors.white.withValues(alpha: 0.10);
    final border = borderColor ?? Colors.white.withValues(alpha: 0.22);
    final height = compact ? 38.0 : 42.0;
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(height / 2),
      borderSide: BorderSide(color: border),
    );

    return Tooltip(
      message: '选择教学周',
      child: DropdownMenuTheme(
        data: DropdownMenuThemeData(disabledColor: fg.withValues(alpha: 0.56)),
        child: DropdownMenu<int>(
          enabled: onChanged != null,
          expandedInsets: EdgeInsets.zero,
          initialSelection: value,
          requestFocusOnTap: false,
          selectOnly: true,
          enableFilter: false,
          enableSearch: false,
          menuHeight: 320,
          textAlign: TextAlign.center,
          textStyle: TextStyle(
            color: fg,
            fontSize: compact ? 13 : 15,
            fontWeight: FontWeight.w700,
          ),
          trailingIcon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: fg,
            size: compact ? 18 : 20,
          ),
          selectedTrailingIcon: Icon(
            Icons.keyboard_arrow_up_rounded,
            color: fg,
            size: compact ? 18 : 20,
          ),
          inputDecorationTheme: InputDecorationThemeData(
            constraints: BoxConstraints.tightFor(height: height),
            isDense: true,
            filled: true,
            fillColor: fill,
            contentPadding: EdgeInsets.only(
              left: compact ? 12 : 14,
              right: compact ? 4 : 6,
            ),
            border: fieldBorder,
            enabledBorder: fieldBorder,
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(height / 2),
              borderSide: BorderSide(color: border.withValues(alpha: 0.55)),
            ),
          ),
          menuStyle: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(
              colorScheme.surfaceContainerHigh,
            ),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            elevation: const WidgetStatePropertyAll(1),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
          onSelected: onChanged == null
              ? null
              : (week) {
                  if (week != null) {
                    onChanged!(week);
                  }
                },
          dropdownMenuEntries: [
            for (var week = minWeek; week <= maxWeek; week++)
              DropdownMenuEntry<int>(value: week, label: '第 $week 周'),
          ],
        ),
      ),
    );
  }
}
