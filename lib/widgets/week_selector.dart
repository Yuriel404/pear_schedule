import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_miuix/miuix.dart';

import '../app/app_typography.dart';
import 'app_dialog.dart';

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

  Future<void> _pickWeek(BuildContext context) async {
    var selected = value;
    final result = await showAppDialog<int>(
      context: context,
      builder: (context) => AppDialog(
        title: '选择周次',
        content: StatefulBuilder(
          builder: (context, setState) => MiuixNumberPicker(
            value: selected,
            min: minWeek,
            max: maxWeek,
            visibleItemCount: 3,
            textStyle: AppTypography.body,
            label: (week) => '第 $week 周',
            onValueChanged: (week) => setState(() => selected = week),
          ),
        ),
        actions: [
          MiuixTextButton(
            '取消',
            role: MiuixActionRole.normal,
            onPressed: () => Navigator.of(context).pop(),
          ),
          MiuixTextButton(
            '确定',
            colors: MiuixButtonDefaults.buttonColorsPrimary(context),
            onPressed: () => Navigator.of(context).pop(selected),
          ),
        ],
      ),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      MiuixIconButton(
        onPressed: value > minWeek ? () => onChanged(value - 1) : null,
        child: const Icon(Icons.chevron_left_rounded, semanticLabel: '上一周'),
      ),
      MiuixTextButton(
        '第 $value 周',
        textStyle: AppTypography.body,
        insideMargin: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
        onPressed: () => _pickWeek(context),
      ),
      MiuixIconButton(
        onPressed: value < maxWeek ? () => onChanged(value + 1) : null,
        child: const Icon(Icons.chevron_right_rounded, semanticLabel: '下一周'),
      ),
    ],
  );
}
