import 'app_text.dart';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_miuix/miuix.dart';

import '../app/app_typography.dart';

class AppNavigationBar extends StatelessWidget {
  const AppNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    this.rail = false,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    Color itemColor(int index) =>
        currentIndex == index ? colors.primary : colors.onSurfaceVariantSummary;
    const destinations = [
      (0, '应用', Icons.apps_outlined, Icons.apps_rounded),
      (
        1,
        '课表',
        Icons.calendar_view_week_outlined,
        Icons.calendar_view_week_rounded,
      ),
      (2, '个人', Icons.person_outline_rounded, Icons.person_rounded),
    ];
    if (rail) {
      return MiuixNavigationRail(
        expandContentDescription: '展开导航',
        collapseContentDescription: '折叠导航',
        children: [
          for (final (index, label, icon, activeIcon) in destinations)
            MiuixNavigationRailItem(
              selected: currentIndex == index,
              onPressed: () => onSelected(index),
              icon: Icon(
                currentIndex == index ? activeIcon : icon,
                color: itemColor(index),
              ),
              label: label,
            ),
        ],
      );
    }
    final sigma = 24 * MiuixBlurDefaults.blurRadiusToSigma;
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: MiuixNavigationBar(
          color: MiuixTheme.of(context).colors.surface.withValues(alpha: 0.55),
          children: [
            for (final (index, label, icon, activeIcon) in destinations)
              MiuixNavigationBarItem(
                selected: currentIndex == index,
                onPressed: () => onSelected(index),
                icon: Icon(
                  currentIndex == index ? activeIcon : icon,
                  color: itemColor(index),
                ),
                label: label,
                labelWidget: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight:
                        MiuixNavigationBarDefaults.itemHeight -
                        MiuixNavigationBarDefaults.iconTopPadding -
                        MiuixNavigationBarDefaults.iconSize -
                        MiuixNavigationBarDefaults.bottomPadding,
                  ),
                  child: AppText(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: AppTypography.caption
                        .copyWith(
                          color: itemColor(index),
                          fontWeight: FontWeight.w400,
                        )
                        .withMiuixWeight(
                          MiuixTheme.of(context).fontWeightAdjustment,
                        ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
