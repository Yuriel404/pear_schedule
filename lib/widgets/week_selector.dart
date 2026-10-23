import 'package:flutter/material.dart';

/// 周次下拉选择：上下两周按钮夹着它，排在课表页顶部的 primaryContainer
/// 色块里。
///
/// 组件本身是 M3 自带的 [DropdownMenu]（底层是 MenuAnchor + TextField），
/// 过去在此基础上又补了一层手写样式：1px 白色描边、13/15 号 + w700 的白色
/// 文字、写死高度。白色描边在色块上会勾勒出很抢眼的轮廓，和旁边两个圆形
/// 按钮凑在一起时边界互相打架，看着就生硬。
///
/// 现在整条工具条统一成同一种语言：**无描边 + 同一层 state layer**，颜色一律
/// 走 `onPrimaryContainer` 语义角色（不再硬编码白色），字号交给 `labelLarge`。
class WeekSelector extends StatelessWidget {
  const WeekSelector({
    super.key,
    required this.compact,
    required this.value,
    required this.minWeek,
    required this.maxWeek,
    required this.onChanged,
  });

  final bool compact;
  final int value;
  final int minWeek;
  final int maxWeek;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final enabled = onChanged != null;
    final height = compact ? 38.0 : 42.0;
    // 保留胶囊形状但不描边：去掉那圈白线后，填充块自身的边界已经足够清晰。
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(height / 2),
      borderSide: BorderSide.none,
    );
    final foreground = enabled
        ? colorScheme.onPrimaryContainer
        : colorScheme.onPrimaryContainer.withValues(alpha: 0.38);

    return Tooltip(
      message: '选择教学周',
      child: DropdownMenu<int>(
        enabled: enabled,
        expandedInsets: EdgeInsets.zero,
        initialSelection: value,
        requestFocusOnTap: false,
        selectOnly: true,
        enableFilter: false,
        enableSearch: false,
        menuHeight: 320,
        textAlign: TextAlign.center,
        textStyle: theme.textTheme.labelLarge?.copyWith(color: foreground),
        trailingIcon: Icon(
          Icons.expand_more_rounded,
          color: foreground,
          size: compact ? 20 : 22,
        ),
        selectedTrailingIcon: Icon(
          Icons.expand_less_rounded,
          color: foreground,
          size: compact ? 20 : 22,
        ),
        inputDecorationTheme: InputDecorationThemeData(
          constraints: BoxConstraints.tightFor(height: height),
          isDense: true,
          filled: true,
          fillColor: enabled
              ? colorScheme.onPrimaryContainer.withValues(alpha: 0.14)
              : colorScheme.onPrimaryContainer.withValues(alpha: 0.06),
          contentPadding: const EdgeInsets.only(left: 16, right: 8),
          border: fieldBorder,
          enabledBorder: fieldBorder,
          disabledBorder: fieldBorder,
        ),
        // 展开的下拉沿用 M3 Medium 形状：12dp 圆角、surfaceContainerHigh、低
        // 高度投影，与其它菜单、对话框保持同一套。
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(
            colorScheme.surfaceContainerHigh,
          ),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(2),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        onSelected: enabled
            ? (week) {
                if (week != null) {
                  onChanged!(week);
                }
              }
            : null,
        dropdownMenuEntries: [
          for (var week = minWeek; week <= maxWeek; week++)
            DropdownMenuEntry<int>(value: week, label: '第 $week 周'),
        ],
      ),
    );
  }
}
