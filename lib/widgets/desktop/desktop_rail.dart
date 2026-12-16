import 'package:flutter/material.dart';

import '../../app/app_colors.dart';
import '../../app/app_scope.dart';
import '../../app/window_size.dart';
import '../floating_nav_bar.dart';

/// 桌面端左侧导航栏。
///
/// 与底部胶囊共用同一份 [FloatingNavBarItem]，但形态单独实现：
///
/// - 展开 80 宽（图标 + 短标签），折叠 56 宽（仅图标），折叠状态落盘；
/// - 顶部放品牌标识与周次锚点，中间是主模块，底部留给全局动作；
/// - 选中态用浅色底板 + 左侧竖条，鼠标悬停有整块反馈，键盘可达。
///
/// 原来的 `NavigationRail` 也能实现前两点，但它的标签与指示器样式跟随
/// Material 默认值，很难在 80 宽内同时放下品牌、导航和底部动作。这里保留
/// 相同的可达性语义（按钮、选中态、文字标签、提示），只替换外观。
class DesktopNavRail extends StatelessWidget {
  const DesktopNavRail({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.footer = const <Widget>[],
    this.collapsed = false,
    this.onToggleCollapsed,
    this.showWeekAnchor = true,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingNavBarItem> items;

  /// 固定在导航栏底部的全局动作。
  final List<Widget> footer;

  /// 是否折叠为仅图标形态。
  final bool collapsed;

  final VoidCallback? onToggleCollapsed;

  /// 是否显示周次锚点。测试里没有 AppScope 时锚点自动不渲染。
  final bool showWeekAnchor;

  @override
  Widget build(BuildContext context) {
    final width = collapsed
        ? LayoutMetrics.railCollapsedWidth
        : LayoutMetrics.railWidth;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      // 导航栏是固定宽轨道：图标、标签、品牌块的空间有限，跟随系统字号放到
      // 200% 会把标签顶出卡片。这里把栏内文字缩放置顶到 125%，页面正文仍按
      // 用户的字号设置渲染；读屏使用的标签不受影响。
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.25,
        child: _RailCollapseScope(
          collapsed: collapsed,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.navBackground(context),
              border: Border(
                right: BorderSide(
                  color: AppColors.divider(context).withValues(alpha: 0.7),
                  width: 0.8,
                ),
              ),
            ),
            child: Column(
              children: [
                const SizedBox(height: 14),
                const _BrandMark(),
                if (showWeekAnchor) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: DesktopWeekAnchor(collapsed: collapsed),
                  ),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: Column(
                    children: [
                      for (var index = 0; index < items.length; index++)
                        Padding(
                          padding: EdgeInsets.only(bottom: collapsed ? 2 : 6),
                          child: _RailDestination(
                            item: items[index],
                            index: index,
                            selected: index == currentIndex,
                            collapsed: collapsed,
                            onTap: () => onTap(index),
                          ),
                        ),
                    ],
                  ),
                ),
                if (onToggleCollapsed != null)
                  _RailCollapseButton(
                    collapsed: collapsed,
                    onTap: onToggleCollapsed!,
                  ),
                if (footer.isNotEmpty) ...[
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: collapsed ? 8 : 18,
                    ),
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.divider(context).withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final action in footer)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: action,
                    ),
                ],
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 把折叠状态传给导航栏底部动作按钮，让 root 侧不需要知道当前宽度。
class _RailCollapseScope extends InheritedWidget {
  const _RailCollapseScope({required this.collapsed, required super.child});

  final bool collapsed;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_RailCollapseScope>()
          ?.collapsed ??
      false;

  @override
  bool updateShouldNotify(_RailCollapseScope oldWidget) =>
      collapsed != oldWidget.collapsed;
}

/// 导航栏顶部品牌标识：浅色底板上的「梨」字。
///
/// 不放进图片资源：运行时没有加载应用图标的路径，而一个汉字在 40 宽的方块里
/// 反而比缩小到看不清的图标更有辨识度。背景与前景走主题的淡色 / 深色配对，
/// 自定义主题色时跟着变化。
class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '梨课程',
      child: Semantics(
        label: '梨课程',
        excludeSemantics: true,
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.accentTint(context),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: AppColors.accent(context).withValues(alpha: 0.22),
              width: 0.8,
            ),
          ),
          child: Text(
            '梨',
            style: TextStyle(
              color: AppColors.accentDeep(context),
              fontSize: 19,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

/// 左侧导航里的「周次锚点」。
///
/// 显示当前正在看的周次，点击回到真实所在周。数据来自课表 ViewModel；没有
/// AppScope（组件测试）或没有课表数据时不占位。它让用户在任何模块都能看到
/// 当前处于学期的哪一周，而不用切回课表。
class DesktopWeekAnchor extends StatelessWidget {
  const DesktopWeekAnchor({super.key, required this.collapsed});

  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final schedule = AppScope.maybeOf(context)?.schedule;
    if (schedule == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: schedule,
      builder: (context, _) {
        final selected = schedule.selectedWeek;
        final current = schedule.currentWeek;
        final isCurrent = current == null || selected == current;
        final target = current ?? selected;
        final label = isCurrent ? '本周' : '回到本周';
        final tooltip = isCurrent ? '当前第 $selected 周' : '回到本周（第 $target 周）';
        return Tooltip(
          message: tooltip,
          child: Semantics(
            button: true,
            label: '第 $selected 周，$tooltip',
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => schedule.jumpToCurrentWeek(),
                child: Container(
                  width: collapsed ? 38 : 60,
                  padding: EdgeInsets.symmetric(
                    horizontal: collapsed ? 2 : 4,
                    vertical: collapsed ? 5 : 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.cardSoft(context),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.divider(context).withValues(alpha: 0.7),
                      width: 0.8,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!collapsed) ...[
                        Text(
                          label,
                          maxLines: 1,
                          style: TextStyle(
                            color: isCurrent
                                ? AppColors.accentDeep(context)
                                : AppColors.textSecondary(context),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        collapsed ? '$selected 周' : '第 $selected 周',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: collapsed ? 11 : 11.5,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RailCollapseButton extends StatelessWidget {
  const _RailCollapseButton({required this.collapsed, required this.onTap});

  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tip = collapsed ? '展开导航栏' : '折叠为仅图标';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 500),
        child: Semantics(
          button: true,
          label: tip,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap,
              child: SizedBox(
                width: 40,
                height: 32,
                child: Icon(
                  collapsed
                      ? Icons.keyboard_double_arrow_right_rounded
                      : Icons.keyboard_double_arrow_left_rounded,
                  size: 19,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailDestination extends StatelessWidget {
  const _RailDestination({
    required this.item,
    required this.index,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  final FloatingNavBarItem item;
  final int index;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? AppColors.navSelected(context)
        : AppColors.textSecondary(context);
    final shortcut = index < 4 ? '${index + 1}' : null;
    final padding = collapsed ? 6.0 : 10.0;
    final width = collapsed ? 44.0 : 60.0;
    final height = collapsed ? 46.0 : 56.0;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: padding),
      child: Semantics(
        button: true,
        selected: selected,
        label: item.label,
        hint: shortcut == null ? null : '快捷键 $shortcut',
        child: Tooltip(
          message: shortcut == null ? item.label : '${item.label}（$shortcut）',
          waitDuration: const Duration(milliseconds: 500),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              hoverColor: AppColors.accentTint(
                context,
              ).withValues(alpha: AppColors.isDark(context) ? 0.16 : 0.55),
              splashFactory: InkSparkle.splashFactory,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: width,
                height: height,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accentTint(context)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (selected)
                      Positioned(
                        left: 0,
                        top: collapsed ? 12 : 14,
                        bottom: collapsed ? 12 : 14,
                        child: Container(
                          width: 3,
                          decoration: BoxDecoration(
                            color: AppColors.navSelected(context),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          selected ? item.activeIcon : item.icon,
                          size: 22,
                          color: ink,
                        ),
                        if (!collapsed) ...[
                          const SizedBox(height: 3),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 10.5,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              height: 1.1,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 导航栏底部动作按钮。
///
/// 只显示图标 + 短标签；完整说明和快捷键放在 tooltip 里，和页面内的大按钮
/// 区分开。折叠时自动只留图标。
class DesktopRailButton extends StatelessWidget {
  const DesktopRailButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
    this.shortcut,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// 完整说明；为空时用 [label]。
  final String? tooltip;

  /// 例如 `Ctrl+K`。有值时拼进 tooltip，并在标签下方显示一行小字。
  final String? shortcut;

  @override
  Widget build(BuildContext context) {
    final collapsed = _RailCollapseScope.of(context);
    final tip = tooltip ?? label;
    final fullTip = shortcut == null ? tip : '$tip（$shortcut）';
    final ink = AppColors.textSecondary(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: collapsed ? 8 : 16),
      child: Tooltip(
        message: fullTip,
        waitDuration: const Duration(milliseconds: 500),
        child: Semantics(
          button: true,
          label: tip,
          hint: shortcut == null ? null : '快捷键 $shortcut',
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              hoverColor: AppColors.accentTint(
                context,
              ).withValues(alpha: AppColors.isDark(context) ? 0.16 : 0.55),
              child: SizedBox(
                width: collapsed ? 40 : 48,
                height: collapsed ? 38 : 46,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 20, color: ink),
                    if (!collapsed) ...[
                      const SizedBox(height: 2),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
