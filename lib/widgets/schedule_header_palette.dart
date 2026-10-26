import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 课表页顶部栏两套风格所需的配色。
///
/// - 药丸风格：深紫渐变底 + 白字，用 [AppColors.heroGradient]；
/// - MD 风格：浅色 surface 底 + onSurface 体系。
///
/// 顶部栏内部的学期名、学生信息、上下周按钮、周次下拉、日/周/期切换都从这里
/// 取色，避免出现「换了底色但内部仍是硬编码白」的割裂。
@immutable
class ScheduleHeaderPalette {
  const ScheduleHeaderPalette({
    required this.title,
    required this.secondary,
    required this.controlBg,
    required this.controlBorder,
    required this.controlFg,
    required this.segmentSelectedBg,
    required this.segmentSelectedFg,
    required this.segmentFg,
  });

  /// 主文字（学期名）。
  final Color title;

  /// 次要文字与图标（学生信息、状态提示）。
  final Color secondary;

  /// 步进按钮 / 周次下拉 / 日期方框的填充。
  final Color controlBg;

  /// 上述控件的描边。
  final Color controlBorder;

  /// 上述控件的前景（图标与文字）。
  final Color controlFg;

  final Color segmentSelectedBg;
  final Color segmentSelectedFg;
  final Color segmentFg;

  static ScheduleHeaderPalette of(BuildContext context, {required bool isMd}) {
    final scheme = Theme.of(context).colorScheme;
    if (isMd) {
      return ScheduleHeaderPalette(
        title: scheme.onSurface,
        // 次要文字保持足够对比，同时不抢主标题。
        secondary: scheme.onSurfaceVariant,
        controlBg: scheme.surfaceContainerHighest,
        controlBorder: scheme.outlineVariant,
        controlFg: scheme.onSurface,
        segmentSelectedBg: scheme.secondaryContainer,
        segmentSelectedFg: scheme.onSecondaryContainer,
        segmentFg: scheme.onSurfaceVariant,
      );
    }
    return ScheduleHeaderPalette(
      title: Colors.white,
      secondary: AppColors.placeholderTint(context),
      controlBg: Colors.white.withValues(alpha: 0.10),
      controlBorder: Colors.white.withValues(alpha: 0.22),
      controlFg: Colors.white,
      segmentSelectedBg: Colors.white,
      segmentSelectedFg: scheme.primary,
      segmentFg: Colors.white.withValues(alpha: 0.88),
    );
  }
}
