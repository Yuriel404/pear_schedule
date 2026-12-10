import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/window_size.dart';
import '../models/nav_bar_style.dart';
import 'floating_nav_bar.dart';

/// 应用外壳：宽度 600 以上用侧边导航，以下用底部胶囊。
///
/// 抽成独立 widget 而不是写在 `RootPage.build` 里，是为了让「宽窗换形态」这条
/// 逻辑有地方被测到：`RootPage` 依赖整个 `AppScope`，测试里搭不起来。
///
/// 三个 tab 用不上 [NavigationRail] 的折叠或展开态：展开到 256 会把课表的一列
/// 吃掉，折叠又要多记一个状态。80 宽固定栏是这里最省事也最稳的形态。
class AdaptiveNavShell extends StatelessWidget {
  const AdaptiveNavShell({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    required this.child,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingNavBarItem> items;

  /// 当前 tab 的页面本体。
  final Widget child;

  /// 当前宽度是否使用侧边导航。
  static bool usesSideNavigation(BuildContext context) =>
      WindowWidth.of(MediaQuery.sizeOf(context).width).usesSideNavigation;

  @override
  Widget build(BuildContext context) {
    final useSideNav = usesSideNavigation(context);
    // 底栏是否压在内容上方：悬浮 + 允许内容穿过时才为真。侧边导航形态下没有
    // 底栏，判据恒为假（见 navBarOverlaysContent），extendBody 也不需要打开。
    final navOverlaysContent = navBarOverlaysContent(context);
    final docked =
        AppScope.maybeOf(context)?.settings.navBarStyle == NavBarStyle.docked;
    return Scaffold(
      // 页面铺满整屏，导航条浮在上面：这才有「内容从条子身后穿过」的观感。
      // 各 tab 页自己用 floatingNavBarInset() 留出底部空间（见浮条 widget）。
      extendBody: navOverlaysContent,
      body: SafeArea(
        bottom: false,
        child: useSideNav
            // 侧边导航与内容并排。侧栏不参与「连点个人」的计数：
            // 点导航本身就是切页，跟「在页面里点了别的东西」不是一回事。
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildNavigationRail(context),
                  Expanded(child: child),
                ],
              )
            : child,
      ),
      bottomNavigationBar: useSideNav
          ? null
          : FloatingNavBarSlot(
              docked: docked,
              currentIndex: currentIndex,
              onTap: onTap,
              items: items,
            ),
    );
  }

  Widget _buildNavigationRail(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.navBackground(context),
        border: Border(
          right: BorderSide(
            color: AppColors.divider(context).withValues(alpha: 0.6),
            width: 0.8,
          ),
        ),
      ),
      child: NavigationRail(
        selectedIndex: currentIndex,
        onDestinationSelected: onTap,
        labelType: NavigationRailLabelType.all,
        minWidth: LayoutMetrics.railWidth,
        backgroundColor: Colors.transparent,
        indicatorColor: AppColors.accentTint(context),
        destinations: [
          for (final item in items)
            NavigationRailDestination(
              icon: Icon(item.icon),
              selectedIcon: Icon(
                item.activeIcon,
                color: AppColors.accentDeep(context),
              ),
              label: Text(item.label),
            ),
        ],
      ),
    );
  }
}
