import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

class WeekSelector extends StatelessWidget {
  const WeekSelector({
    super.key,
    required this.value,
    required this.minWeek,
    required this.maxWeek,
    required this.onChanged,
  });

  final int value;
  final int minWeek;
  final int maxWeek;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return MiuixTabRowWithContour(
      tabs: [for (var week = minWeek; week <= maxWeek; week++) '第 $week 周'],
      selectedTabIndex: value - minWeek,
      onTabSelected: (index) => onChanged(index + minWeek),
      colors: MiuixTabRowColors(
        backgroundColor: colors.surface,
        contentColor: colors.onSurfaceVariantSummary,
        selectedBackgroundColor: colors.primaryContainer,
        selectedContentColor: colors.onPrimaryContainer,
      ),
    );
  }
}
