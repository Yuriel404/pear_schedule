import 'app_menu.dart';
import 'package:flutter/material.dart';

import 'package:flutter_miuix/miuix.dart';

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
    return AppMenu(
      builder: (onExpandedChange, maxHeight) => MiuixWindowSpinnerPreference(
        maxHeight: maxHeight,
        onExpandedChange: onExpandedChange,
        title: '第 $value 周',
        showValue: false,
        items: [
          for (var week = minWeek; week <= maxWeek; week++)
            MiuixDropdownItem(text: '第 $week 周'),
        ],
        selectedIndex: value - minWeek,
        enabled: onChanged != null,
        insideMargin: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 12,
          vertical: 10,
        ),
        onSelectedIndexChange: (index) => onChanged?.call(minWeek + index),
      ),
    );
  }
}
