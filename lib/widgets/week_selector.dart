import 'package:flutter/material.dart';

import '../app/app_colors.dart';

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
    final dropdownColor = AppColors.isDark(context)
        ? const Color(0xFF4A4170)
        : AppColors.primaryDeep;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(compact ? 14 : 18),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          dropdownColor: dropdownColor,
          iconEnabledColor: Colors.white,
          borderRadius: BorderRadius.circular(18),
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? 13 : 15,
            fontWeight: FontWeight.w700,
          ),
          onChanged: onChanged == null
              ? null
              : (week) {
                  if (week != null) {
                    onChanged!(week);
                  }
                },
          items: [
            for (var week = minWeek; week <= maxWeek; week++)
              DropdownMenuItem<int>(
                value: week,
                child: Text('\u7b2c $week \u5468'),
              ),
          ],
        ),
      ),
    );
  }
}
