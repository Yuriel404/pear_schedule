import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 课表页的三种视图形态。
///
/// 周课表与整学期、单日视图本来散落在「更多」菜单里；桌面工具条有足够横向
/// 空间，把它们收进一个分段控件，切视图不再需要先找菜单。
enum ScheduleViewMode { week, day, semester }

extension ScheduleViewModeLabel on ScheduleViewMode {
  String get shortLabel => switch (this) {
    ScheduleViewMode.week => '周',
    ScheduleViewMode.day => '单日',
    ScheduleViewMode.semester => '整学期',
  };

  String get fullLabel => switch (this) {
    ScheduleViewMode.week => '周课表',
    ScheduleViewMode.day => '单日视图',
    ScheduleViewMode.semester => '整学期课表',
  };
}

/// 宽屏课表工具条里的视图切换。
///
/// 不用 Material 的 `SegmentedButton`：它默认高度与内边距更适合表单，放进
/// 48 高的工具条里会显得笨重。这里做一枚 32 高的轻量分段控件，选中段用
/// 主题淡底，未选中段保持透明，视觉重量与旁边的周次下拉一致。
class ScheduleViewSwitch extends StatelessWidget {
  const ScheduleViewSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ScheduleViewMode value;
  final ValueChanged<ScheduleViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final divider = AppColors.divider(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '课表视图',
      child: Container(
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: divider.withValues(alpha: 0.7), width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in ScheduleViewMode.values)
              _ViewSegment(
                mode: mode,
                selected: mode == value,
                onTap: () {
                  if (mode != value) onChanged(mode);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ViewSegment extends StatelessWidget {
  const _ViewSegment({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final ScheduleViewMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? AppColors.accentDeep(context)
        : AppColors.textSecondary(context);
    return Semantics(
      button: true,
      selected: selected,
      label: mode.fullLabel,
      child: Tooltip(
        message: mode.fullLabel,
        waitDuration: const Duration(milliseconds: 500),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              height: 28,
              constraints: const BoxConstraints(minWidth: 38),
              padding: const EdgeInsets.symmetric(horizontal: 9),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? AppColors.card(context) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: AppColors.shadow(context),
                          blurRadius: 5,
                          offset: const Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                mode.shortLabel,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  color: ink,
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
