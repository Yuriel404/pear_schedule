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
    // 下拉面板挂在顶部 Hero 上，底色与它同源，跟随主题色；深色模式不再写死紫。
    final dropdownColor = AppColors.heroSurface(context);
    // 文字与箭头按 Hero 底色亮度自动选白/深，亮色主题下也不会看不清。
    final onDropdown = AppColors.heroOnSurface(context);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(compact ? 14 : 18),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          dropdownColor: dropdownColor,
          iconEnabledColor: onDropdown,
          borderRadius: BorderRadius.circular(18),
          style: TextStyle(
            color: onDropdown,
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
