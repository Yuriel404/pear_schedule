import 'app_menu.dart';

import 'package:flutter/widgets.dart';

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
      title: '第 $value 周',
      enabled: onChanged != null,
      insideMargin: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 12,
        vertical: 8,
      ),
      items: [
        for (var week = minWeek; week <= maxWeek; week++)
          MiuixDropdownItem(
            text: '第 $week 周',
            selected: week == value,
            onClick: () => onChanged?.call(week),
          ),
      ],
    );
  }
}
