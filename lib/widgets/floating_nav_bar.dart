import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/motion_spec.dart';
import '../app/window_size.dart';
import '../models/nav_bar_style.dart';
import 'bottom_safe_area.dart';
import 'press_scale.dart';

/// 胶囊与屏幕边缘的间距。
///
/// 左右与底部取同一个值：三边等距才是「浮在内容上方」的观感，贴着屏幕边
/// 就退化回一条底部栏了。
const double kFloatingNavBarMargin = 12;

/// 胶囊本体的基础高度（正常字号下）。
const double kFloatingNavBarHeight = 64;

/// 宽屏下胶囊的宽度上限。
///
/// 三颗按钮铺满 900dp 会拉成一条长带，看不出「胶囊」。宽度 600 以上改用
/// 侧边导航（`NavigationRail`，见 `root_page.dart`），这个上限只影响 600
/// 以下的窗口，保留它是为了胶囊本身不随窗口变化而变形。
const double kFloatingNavBarMaxWidth = 420;

/// 胶囊实际高度：系统字体放大时跟着长高，避免标签被压扁或溢出。
double floatingNavBarHeight(BuildContext context) {
  final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
  return kFloatingNavBarHeight + (scale - 1).clamp(0.0, 0.8) * 26;
}

/// 底部导航条是否压在内容上方。
///
/// 只有「悬浮样式 + 允许内容穿过」时才为真：这时底栏不占布局（Scaffold 打开
/// `extendBody`），各页面要自己用 [floatingNavBarInset] 留出底部空间。
/// 贴底样式、或用户关掉「内容延伸到导航栏下方」时，底栏正常占据底部空间，
/// 页面不需要再自己垫高。
bool navBarOverlaysContent(BuildContext context) {
  // 侧边导航形态下没有底栏，自然也不存在「压在内容上方」这回事。判据放在最前，
  // 后面两个函数都基于它，这样各页不需要自己判断宽度。
  if (WindowWidth.of(MediaQuery.sizeOf(context).width).usesSideNavigation) {
    return false;
  }
  final settings = AppScope.maybeOf(context)?.settings;
  if (settings == null) return true;
  return settings.navBarStyle == NavBarStyle.floating &&
      settings.contentUnderNavBar;
}

/// 悬浮导航条压住的高度，页面底部留白用它。
///
/// 与 [BottomNavigationBar] 不同，悬浮条已经不再占布局空间（Scaffold 打开了
/// `extendBody`），内容会从它身后穿过。所以页面**必须自己**留出这一整块：
/// 胶囊高度 + 上下外边距 + 系统导航栏，否则最后一项会永远藏在胶囊下面。
///
/// 底栏不再压内容时（贴底样式，或关掉了「内容延伸到导航栏下方」）返回 0：
/// 那时底部空间由 `bottomNavigationBar` 插槽自己让出来，再垫一次就会多出一大
/// 段空白。
double floatingNavBarInset(BuildContext context) {
  if (!navBarOverlaysContent(context)) return 0;
  return floatingNavBarHeight(context) +
      kFloatingNavBarMargin * 2 +
      bottomSafePadding(context) +
      4;
}

/// 从屏幕底边到胶囊上沿的距离（不含上方的呼吸位）。
///
/// 内容想让卡片**铺到最底、由胶囊浮在上面**时用这个值：它比
/// [floatingNavBarInset] 少一圈呼吸位，是纯粹的遮挡高度。课表就是拿它算
/// 「被挡住多少」的（见 `ScheduleGrid.bottomObstruction`）。底栏不压内容时
/// 同样返回 0。
double floatingNavBarCoverHeight(BuildContext context) {
  if (!navBarOverlaysContent(context)) return 0;
  return bottomSafePadding(context) +
      kFloatingNavBarMargin +
      floatingNavBarHeight(context);
}

/// 悬浮导航条的一项。
class FloatingNavBarItem {
  const FloatingNavBarItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// 可被首次引导高亮的导航项：`key` 挂在单个 tab 的内容上，供
/// `FeatureGuideOverlay` 定位矩形。
class FloatingNavBarItemKeys {
  const FloatingNavBarItemKeys(this.keys);

  final List<GlobalKey> keys;
}

/// 悬浮在页面内容上方的胶囊导航条。
///
/// 不用 [BottomNavigationBar]：它自带 Material 背景与矩形裁剪，套上圆角后
/// 阴影会被一起裁掉，只剩一圈「贴底的色带」。这里自己画：
/// 圆角胶囊 + 双层柔和投影 + 选中项淡色胶囊底，才有真正浮起来的层次。
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.docked = false,
    this.itemKeys = const <GlobalKey>[],
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingNavBarItem> items;

  /// 贴在屏幕底部的一条（无圆角、无投影、横贯整宽）。
  final bool docked;

  /// 与 [items] 等长的引导定位键；为空时不附加 key。
  final List<GlobalKey> itemKeys;

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark(context);
    final radius = BorderRadius.circular(28);
    final row = Row(
      children: [
        for (var i = 0; i < items.length; i++)
          _NavItem(
            item: items[i],
            selected: i == currentIndex,
            onTap: () => onTap(i),
            targetKey: i < itemKeys.length ? itemKeys[i] : null,
          ),
      ],
    );
    if (docked) {
      // 贴底形态：整宽一条，靠顶部一根细线交代边界；不画投影，也不裁圆角。
      //
      // 底色**始终整宽**（这是导航栏的通行做法：它是界面外壳，不跟内容的左右
      // 留白对齐，否则又变成一条浮起来的窄条）。但三颗按钮在宽屏上会被拉得很
      // 散——平板横屏下每颗能摊到 400dp——所以给按钮组封一个与悬浮胶囊相同的
      // 宽度上限，宽屏上居中，手机上没有影响。
      return DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.navBackground(context),
          border: Border(
            top: BorderSide(
              color: AppColors.divider(context).withValues(alpha: 0.8),
              width: 0.8,
            ),
          ),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: kFloatingNavBarMaxWidth,
            ),
            child: row,
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          // 大而淡的一层负责「离地感」，小的一层负责贴合处的实边。
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.38 : 0.10),
            blurRadius: 26,
            spreadRadius: -4,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.22 : 0.05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: AppColors.navBackground(context),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          // 深色下底色与页面背景太接近，补一圈极淡的描边把轮廓托出来。
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: AppColors.divider(context).withValues(alpha: 0.5),
              width: 0.8,
            ),
          ),
          child: row,
        ),
      ),
    );
  }
}

/// 把胶囊装进 `Scaffold.bottomNavigationBar` 插槽。
///
/// **这个插槽的约束是 loose 的**（`maxHeight` = 整屏高度），Scaffold 只是量一下
/// 子节点的实际高度。所以壳子上不能出现 `Center` / `Align` / `SizedBox.expand`
/// 这类默认「填满可用空间」的容器——它们会把插槽撑成整屏高，胶囊随之被摆到屏幕
/// 正中间，看着就像飘在半空中。这里唯一的尺寸来源是 [SizedBox] 的定高，
/// `Center` 只能出现在它**内部**（此时高度已经被收紧）。
///
/// 键盘升起时整条淡出并下沉：登录页本身就是三个 tab 之一，条会跟着键盘浮到
/// 表单下方，倒不如让位。
class FloatingNavBarSlot extends StatelessWidget {
  const FloatingNavBarSlot({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.docked = false,
    this.itemKeys = const <GlobalKey>[],
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingNavBarItem> items;

  /// 贴底一条：横贯整宽、不留给四周的间距，背景铺到系统导航栏。
  final bool docked;

  /// 与 [items] 等长的引导定位键。
  final List<GlobalKey> itemKeys;

  @override
  Widget build(BuildContext context) {
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final Widget bar = docked
        ?
          // 底色铺在 SafeArea 之外，系统手势条那一段也跟着同色，否则贴底
          // 形态会在导航栏下面露出一条 Scaffold 底色。
          DecoratedBox(
            decoration: BoxDecoration(color: AppColors.navBackground(context)),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: floatingNavBarHeight(context),
                child: FloatingNavBar(
                  currentIndex: currentIndex,
                  onTap: onTap,
                  items: items,
                  docked: true,
                  itemKeys: itemKeys,
                ),
              ),
            ),
          )
        : SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(
              kFloatingNavBarMargin,
              0,
              kFloatingNavBarMargin,
              kFloatingNavBarMargin,
            ),
            child: SizedBox(
              height: floatingNavBarHeight(context),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: kFloatingNavBarMaxWidth,
                  ),
                  child: FloatingNavBar(
                    currentIndex: currentIndex,
                    onTap: onTap,
                    items: items,
                    itemKeys: itemKeys,
                  ),
                ),
              ),
            ),
          );
    return IgnorePointer(
      ignoring: keyboardVisible,
      child: AnimatedSlide(
        offset: keyboardVisible ? const Offset(0, 1.2) : Offset.zero,
        duration: MotionSpec.durationOf(context, MotionSpec.short),
        curve: MotionSpec.decelerate,
        child: AnimatedOpacity(
          opacity: keyboardVisible ? 0 : 1,
          duration: MotionSpec.durationOf(context, MotionSpec.micro),
          child: bar,
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.item,
    required this.selected,
    required this.onTap,
    this.targetKey,
  });

  final FloatingNavBarItem item;
  final bool selected;
  final VoidCallback onTap;

  /// 引导定位键：挂在本项可点击区域的外层。
  final GlobalKey? targetKey;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  /// 涟漪只圈在图标 + 文字这颗胶囊里（M3 NavigationBar 的做法）。
  ///
  /// 必须是每个实例自己的 key：共用一个 key 会直接报
  /// 「Multiple widgets used the same GlobalKey」。
  final GlobalKey _capsuleKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected;
    final dark = AppColors.isDark(context);
    final color = selected
        ? AppColors.navSelected(context)
        : AppColors.textSecondary(context);
    final targetKey = widget.targetKey;
    final Widget content = Expanded(
      child: PressScale(
        onTap: widget.onTap,
        haptic: true,
        scale: 0.94,
        borderRadius: BorderRadius.circular(20),
        // 涟漪收在胶囊里：形状跟胶囊一致、颜色取内容的 10%（M3 按下状态层），
        // 按下不留高亮块。整条栏不再因为一次快速点击而整体压暗。
        inkRectKey: _capsuleKey,
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.focused)) {
            return color.withValues(alpha: 0.10);
          }
          if (states.contains(WidgetState.hovered)) {
            return color.withValues(alpha: 0.08);
          }
          return null;
        }),
        child: Center(
          child: AnimatedContainer(
            key: _capsuleKey,
            duration: MotionSpec.durationOf(context, MotionSpec.state),
            curve: MotionSpec.decelerate,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              // 选中项包一层淡色胶囊：不靠换底色，靠「一小块被点亮」来指示位置。
              color: selected
                  ? AppColors.accentTint(
                      context,
                    ).withValues(alpha: dark ? 0.34 : 0.9)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: MotionSpec.durationOf(context, MotionSpec.state),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.82, end: 1).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: MotionSpec.decelerate,
                        ),
                      ),
                      child: child,
                    ),
                  ),
                  child: Icon(
                    selected ? item.activeIcon : item.icon,
                    key: ValueKey<bool>(selected),
                    size: 22,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.micro.copyWith(
                    fontSize: 11.5,
                    height: 1.15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return targetKey == null
        ? content
        : KeyedSubtree(key: targetKey, child: content);
  }
}
