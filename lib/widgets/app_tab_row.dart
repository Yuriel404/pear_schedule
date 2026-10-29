import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter_miuix/miuix.dart';

class AppTabRow extends StatelessWidget {
  const AppTabRow({
    super.key,
    required this.tabs,
    required this.selectedTabIndex,
    required this.onTabSelected,
    this.minWidth = 62,
  });

  final List<String> tabs;
  final int selectedTabIndex;
  final ValueChanged<int> onTabSelected;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: constraints.hasBoundedWidth
              ? math.max(constraints.maxWidth, minWidth * tabs.length)
              : minWidth * tabs.length,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: CupertinoSlidingSegmentedControl<int>(
              groupValue: selectedTabIndex,
              proportionalWidth: true,
              onValueChanged: (index) {
                if (index != null) onTabSelected(index);
              },
              children: {
                for (var index = 0; index < tabs.length; index++)
                  index: MiuixText(
                    tabs[index],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    color: CupertinoColors.label.resolveFrom(context),
                    fontWeight: index == selectedTabIndex
                        ? FontWeight.w500
                        : FontWeight.normal,
                    style: theme.textStyles.body2,
                  ),
              },
            ),
          ),
        ),
      ),
    );
  }
}
