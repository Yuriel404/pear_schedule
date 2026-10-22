import 'package:flutter/material.dart';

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
    final colorScheme = Theme.of(context).colorScheme;
    final height = compact ? 38.0 : 42.0;
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(height / 2),
      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
    );

    return Tooltip(
      message: '选择教学周',
      child: DropdownMenuTheme(
        data: DropdownMenuThemeData(
          disabledColor: Colors.white.withValues(alpha: 0.56),
        ),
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
            color: Colors.white,
            fontSize: compact ? 13 : 15,
            fontWeight: FontWeight.w700,
          ),
          trailingIcon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Colors.white,
            size: compact ? 18 : 20,
          ),
          selectedTrailingIcon: Icon(
            Icons.keyboard_arrow_up_rounded,
            color: Colors.white,
            size: compact ? 18 : 20,
          ),
          inputDecorationTheme: InputDecorationThemeData(
            constraints: BoxConstraints.tightFor(height: height),
            isDense: true,
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.10),
            contentPadding: EdgeInsets.only(
              left: compact ? 12 : 14,
              right: compact ? 4 : 6,
            ),
            border: fieldBorder,
            enabledBorder: fieldBorder,
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(height / 2),
              borderSide: BorderSide(
                color: Colors.white.withValues(alpha: 0.12),
              ),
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
              DropdownMenuEntry<int>(value: week, label: '\u7b2c $week \u5468'),
          ],
        ),
      ),
    );
  }
}
