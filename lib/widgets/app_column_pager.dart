import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/motion_spec.dart';

/// 一个栏目页签：key 用于状态与请求参数，label 是展示文案。
class AppColumnTab {
  const AppColumnTab({required this.key, required this.label});

  final String key;
  final String label;
}

/// 全应用统一的多栏目的分组栏。
///
/// 教务通知、就业信息等内容页共用同一套胶囊筛选样式：同样的高度、圆角、
/// 选中底色与描边、间距和水平边距。选中项变化时自动滚动到可见区域，且
/// 尊重系统「减少动态效果」。
class AppColumnTabs extends StatefulWidget {
  const AppColumnTabs({
    super.key,
    required this.tabs,
    required this.selectedKey,
    required this.onSelected,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 6),
  });

  final List<AppColumnTab> tabs;
  final String selectedKey;
  final ValueChanged<String> onSelected;
  final EdgeInsetsGeometry padding;

  @override
  State<AppColumnTabs> createState() => _AppColumnTabsState();
}

class _AppColumnTabsState extends State<AppColumnTabs> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _tabKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _syncTabKeys();
  }

  @override
  void didUpdateWidget(covariant AppColumnTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    final keysChanged =
        oldWidget.tabs.length != widget.tabs.length ||
        [
          for (var i = 0; i < widget.tabs.length; i++)
            i < oldWidget.tabs.length
                ? oldWidget.tabs[i].key == widget.tabs[i].key
                : false,
        ].any((same) => !same);
    if (keysChanged) _syncTabKeys();
    if (oldWidget.selectedKey != widget.selectedKey || keysChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
    }
  }

  void _syncTabKeys() {
    final keys = widget.tabs.map((tab) => tab.key).toSet();
    _tabKeys.removeWhere((key, _) => !keys.contains(key));
    for (final tab in widget.tabs) {
      _tabKeys.putIfAbsent(tab.key, GlobalKey.new);
    }
  }

  void _revealSelected() {
    if (!mounted) return;
    final context = _tabKeys[widget.selectedKey]?.currentContext;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: MotionSpec.durationOf(context, MotionSpec.state),
      curve: MotionSpec.curveOf(context, MotionSpec.standard),
      alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedColor = AppColors.accentDeep(context);
    return SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: Row(
        children: [
          for (final tab in widget.tabs) ...[
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: ValueKey('column-tab-${tab.key}'),
                label: Text(tab.label),
                selected: tab.key == widget.selectedKey,
                onSelected: (_) => widget.onSelected(tab.key),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                labelStyle: AppType.caption.copyWith(
                  fontWeight: tab.key == widget.selectedKey
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: tab.key == widget.selectedKey
                      ? selectedColor
                      : AppColors.textPrimary(context),
                ),
                backgroundColor: AppColors.cardSoft(context),
                selectedColor: selectedColor.withValues(alpha: 0.12),
                side: BorderSide(
                  color: tab.key == widget.selectedKey
                      ? selectedColor.withValues(alpha: 0.35)
                      : AppColors.divider(context),
                ),
                shape: const StadiumBorder(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 栏目标签 + 内容分页的统一容器：支持点按栏目标签和左右滑动手势切换。
///
/// - 点击标签调用 [onSelected]，由父组件更新 [selectedKey]，内部再动画翻页；
/// - 左右滑动 PageView 时回调 [onSelected]，标签选中态与内容滚动保持同步；
/// - 各个栏目的内容由 [itemBuilder] 提供，页面自行用 `AutomaticKeepAliveClientMixin`
///   决定是否保留滚动状态；
/// - 系统减弱动效时改为瞬时切换。
class AppColumnPager extends StatefulWidget {
  const AppColumnPager({
    super.key,
    required this.tabs,
    required this.selectedKey,
    required this.onSelected,
    required this.itemBuilder,
    this.header,
    this.tabsPadding = const EdgeInsets.fromLTRB(16, 4, 16, 6),
  });

  final List<AppColumnTab> tabs;
  final String selectedKey;
  final ValueChanged<String> onSelected;
  final Widget Function(BuildContext context, AppColumnTab tab, int index)
  itemBuilder;

  /// 栏目标签与内容页之间的附加区域（例如新通知横幅）。
  final Widget? header;
  final EdgeInsetsGeometry tabsPadding;

  @override
  State<AppColumnPager> createState() => _AppColumnPagerState();
}

class _AppColumnPagerState extends State<AppColumnPager> {
  late int _currentIndex;
  late PageController _controller;
  int? _pendingIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = _indexFor(widget.selectedKey);
    _controller = PageController(initialPage: _currentIndex);
  }

  int _indexFor(String key) {
    final index = widget.tabs.indexWhere((tab) => tab.key == key);
    return index < 0 ? 0 : index;
  }

  @override
  void didUpdateWidget(covariant AppColumnPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    final desired = _indexFor(widget.selectedKey);
    if (desired == _currentIndex) return;
    _currentIndex = desired;
    if (_controller.hasClients) {
      _animateTo(desired);
    } else {
      _pendingIndex = null;
      _recreateController(desired);
    }
  }

  bool _recreateController(int page) {
    final old = _controller;
    _controller = PageController(initialPage: page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (old.hasClients) old.dispose();
    });
    return true;
  }

  Future<void> _animateTo(int index) async {
    _pendingIndex = index;
    final duration = MotionSpec.durationOf(context, MotionSpec.medium);
    final curve = MotionSpec.curveOf(context, MotionSpec.emphasizedDecelerate);
    if (duration == Duration.zero) {
      _controller.jumpToPage(index);
      _pendingIndex = null;
      return;
    }
    try {
      await _controller.animateToPage(index, duration: duration, curve: curve);
    } catch (_) {
      // 页面可能已销毁或控制器已被替换；忽略这次过渡即可。
    }
    if (mounted && _pendingIndex == index) _pendingIndex = null;
  }

  void _handlePageChanged(int index) {
    if (_pendingIndex != null) {
      if (_pendingIndex == index) _pendingIndex = null;
      return;
    }
    if (index == _currentIndex) return;
    _currentIndex = index;
    final tab = widget.tabs[index];
    widget.onSelected(tab.key);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs;
    if (tabs.isEmpty) return const SizedBox.shrink();
    final safeIndex = _currentIndex.clamp(0, tabs.length - 1);
    if (_currentIndex != safeIndex) _currentIndex = safeIndex;
    return Column(
      children: [
        AppColumnTabs(
          tabs: tabs,
          selectedKey: widget.selectedKey,
          onSelected: widget.onSelected,
          padding: widget.tabsPadding,
        ),
        if (widget.header != null) widget.header!,
        Expanded(
          child: ScrollConfiguration(
            // 默认桌面端不允许鼠标拖动滚动视图；栏目分页在 Web/桌面也允许
            // 鼠标左右拖动，触屏手势与移动端保持一致。
            behavior: const MaterialScrollBehavior().copyWith(
              dragDevices: PointerDeviceKind.values.toSet(),
            ),
            child: PageView.builder(
              key: const ValueKey('app_column_pager'),
              controller: _controller,
              physics: const PageScrollPhysics(),
              itemCount: tabs.length,
              onPageChanged: _handlePageChanged,
              itemBuilder: (context, index) =>
                  widget.itemBuilder(context, tabs[index], index),
            ),
          ),
        ),
      ],
    );
  }
}
