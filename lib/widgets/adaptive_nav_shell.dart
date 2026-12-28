import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_scope.dart';
import '../app/window_size.dart';
import '../models/nav_bar_style.dart';
import 'desktop/desktop_rail.dart';
import 'floating_nav_bar.dart';

/// 应用外壳：宽度 600 以上用侧边导航，以下用底部胶囊。
///
/// 抽成独立 widget 而不是写在 `RootPage.build` 里，是为了让「宽窗换形态」这条
/// 逻辑有地方被测到：`RootPage` 依赖整个 `AppScope`，测试里搭不起来。
///
/// 三个 tab 用不上展开态：展开到 256 会把课表的一列吃掉，折叠又要多记一个
/// 状态。80 宽固定栏是这里最省事也最稳的形态。品牌标识与底部全局动作都收进
/// [DesktopNavRail]，壳层只负责拼装与快捷键。
class AdaptiveNavShell extends StatelessWidget {
  const AdaptiveNavShell({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    required this.child,
    this.railFooter = const <Widget>[],
    this.pinnedItems = const <FloatingNavBarItem>[],
    this.onPinnedTap,
    this.onManagePinnedApps,
    this.onOpenCommandPalette,
    this.onPreviousWeek,
    this.onNextWeek,
    this.onToday,
    this.navItemKeys = const <GlobalKey>[],
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingNavBarItem> items;

  /// 与 [items] 等长的导航项定位键，供首次引导高亮指定 tab。
  final List<GlobalKey> navItemKeys;

  /// 固定在桌面侧栏「我的应用」里的应用；窄屏形态不渲染。
  final List<FloatingNavBarItem> pinnedItems;
  final ValueChanged<int>? onPinnedTap;

  /// 打开侧栏应用选择弹窗；空表示不提供添加/管理入口。
  final VoidCallback? onManagePinnedApps;

  /// 当前 tab 的页面本体。
  final Widget child;

  /// 宽屏导航栏底部的全局动作（命令、设置等）。窄屏不渲染。
  final List<Widget> railFooter;

  /// Ctrl/Cmd+K 与导航栏的「命令」按钮共用这一条回调。
  final VoidCallback? onOpenCommandPalette;

  /// 课表时间轴快捷键：← / → 翻周，T 回到本周。
  /// 只在桌面端且当前停在课表模块时由 RootPage 注入。
  final VoidCallback? onPreviousWeek;
  final VoidCallback? onNextWeek;
  final VoidCallback? onToday;

  /// 当前宽度是否使用侧边导航。
  static bool usesSideNavigation(BuildContext context) =>
      WindowWidth.of(MediaQuery.sizeOf(context).width).usesSideNavigation;

  /// 前四个模块的快捷键：数字 1-4，以及兼容旧习惯的 Ctrl/Cmd+1-4。
  ///
  /// 不带修饰键的数字键只在没有输入框聚焦时生效；正在输入时必须把按键
  /// 原样放行给文本编辑链，否则密码框里的 1-4 会被快捷键吞掉。
  static const List<LogicalKeyboardKey> tabShortcutKeys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
  ];

  /// 切换 tab。越界或原地不动时不回调，免得父层多一次无意义的重建。
  void _selectTab(int index) {
    if (index < 0 || index >= items.length || index == currentIndex) return;
    onTap(index);
  }

  @override
  Widget build(BuildContext context) {
    final useSideNav = usesSideNavigation(context);
    // 底栏是否压在内容上方：悬浮 + 允许内容穿过时才为真。侧边导航形态下没有
    // 底栏，判据恒为假（见 navBarOverlaysContent），extendBody 也不需要打开。
    final navOverlaysContent = navBarOverlaysContent(context);
    final docked =
        AppScope.maybeOf(context)?.settings.navBarStyle == NavBarStyle.docked;
    final bindings = <ShortcutActivator, VoidCallback>{
      // Windows / Linux 用 Ctrl，macOS 用 Cmd。两套都注册：同一份代码跑在
      // 三个桌面平台上，没必要按平台分支。
      for (var i = 0; i < tabShortcutKeys.length; i++)
        _TypingAwareActivator(SingleActivator(tabShortcutKeys[i])):
            _plainShortcut(() => _selectTab(i)),
      for (var i = 0; i < tabShortcutKeys.length; i++)
        SingleActivator(tabShortcutKeys[i], control: true): () => _selectTab(i),
      for (var i = 0; i < tabShortcutKeys.length; i++)
        SingleActivator(tabShortcutKeys[i], meta: true): () => _selectTab(i),
      if (onOpenCommandPalette != null) ...{
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            onOpenCommandPalette!,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            onOpenCommandPalette!,
      },
    };
    if (onPreviousWeek != null) {
      bindings[_TypingAwareActivator(
        const SingleActivator(LogicalKeyboardKey.arrowLeft),
      )] = _plainShortcut(
        onPreviousWeek!,
      );
    }
    if (onNextWeek != null) {
      bindings[_TypingAwareActivator(
        const SingleActivator(LogicalKeyboardKey.arrowRight),
      )] = _plainShortcut(
        onNextWeek!,
      );
    }
    if (onToday != null) {
      bindings[_TypingAwareActivator(
        const SingleActivator(LogicalKeyboardKey.keyT),
      )] = _plainShortcut(
        onToday!,
      );
    }
    return CallbackShortcuts(
      bindings: bindings,
      // 快捷键要有焦点才派发得出去，而应用刚启动时没有任何控件拿焦点。
      // autofocus 只在挂载时请求一次，用户点进输入框之后不会抢回来。
      //
      // Esc 不在这里绑：它要能关掉浮在 Navigator 之上的弹层，而弹层与外壳是
      // 兄弟节点，键事件走的是焦点链、不经过这里。Esc 绑在弹层自己身上
      // （见 course_detail_side_panel.dart）。
      child: Focus(
        autofocus: true,
        child: Scaffold(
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
                      _buildDesktopRail(context),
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
                  itemKeys: navItemKeys,
                ),
        ),
      ),
    );
  }

  /// 输入框聚焦时，1-4、T、←/→ 属于正在编辑的文字，不应该切模块或翻周。
  /// 带 Ctrl / Cmd 的组合不受影响：那些本来就不会输入字符。
  VoidCallback _plainShortcut(VoidCallback action) {
    return () {
      if (!_isEditingText()) action();
    };
  }

  /// 当前焦点是否落在文本编辑控件里。
  static bool _isEditingText() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    return focusContext?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// 导航栏折叠状态落在主题设置里，切页、重启后保持；组件测试没有 AppScope
  /// 时退回不折叠的只读形态。
  Widget _buildDesktopRail(BuildContext context) {
    final settings = AppScope.maybeOf(context)?.settings;
    if (settings == null) {
      return DesktopNavRail(
        currentIndex: currentIndex,
        onTap: onTap,
        items: items,
        pinnedItems: pinnedItems,
        onPinnedTap: onPinnedTap,
        onManagePinnedApps: onManagePinnedApps,
        footer: railFooter,
      );
    }
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        return DesktopNavRail(
          currentIndex: currentIndex,
          onTap: onTap,
          items: items,
          pinnedItems: pinnedItems,
          onPinnedTap: onPinnedTap,
          onManagePinnedApps: onManagePinnedApps,
          footer: railFooter,
          collapsed: settings.desktopNavCollapsed,
          onToggleCollapsed: () => unawaited(
            settings.setDesktopNavCollapsed(!settings.desktopNavCollapsed),
          ),
        );
      },
    );
  }
}

/// 包装 [SingleActivator]：正在输入文字时直接拒绝匹配，让按键原样传给文本
/// 编辑链。只在回调里判断已经太晚——`CallbackShortcuts` 匹配成功就会把事件
/// 标成已处理，输入框再也收不到对应的字符。
class _TypingAwareActivator implements ShortcutActivator {
  const _TypingAwareActivator(this._inner);

  final SingleActivator _inner;

  @override
  Iterable<LogicalKeyboardKey> get triggers => _inner.triggers;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) {
    if (AdaptiveNavShell._isEditingText()) return false;
    return _inner.accepts(event, state);
  }

  @override
  String debugDescribeKeys() => _inner.debugDescribeKeys();
}
