import 'dart:async';

import 'package:flutter/material.dart';

import '../app/motion_spec.dart';

/// 页面内「状态切换」的统一过渡：轻微淡入 + 2% 上移。
///
/// 用于骨架 → 内容、空态 → 列表、加载失败 → 重试结果等。此前各页面直接用
/// `setState` 硬切，或者各写一套 220/300ms 的 `AnimatedSwitcher`；这里统一
/// 走 [MotionSpec.state] / [MotionSpec.short]，并在系统减弱动效时瞬时切换。
///
/// 子节点需要带 [Key]（例如 `ValueKey('content')`），否则 [AnimatedSwitcher]
/// 无法区分前后两个状态。
class AppAnimatedContent extends StatelessWidget {
  const AppAnimatedContent({
    super.key,
    required this.child,
    this.duration = MotionSpec.state,
    this.reverseDuration = MotionSpec.short,
  });

  final Widget child;
  final Duration duration;
  final Duration reverseDuration;

  @override
  Widget build(BuildContext context) {
    if (MotionSpec.reduced(context)) {
      return KeyedSubtree(key: ValueKey(child.key), child: child);
    }
    return AnimatedSwitcher(
      duration: MotionSpec.durationOf(context, duration),
      reverseDuration: MotionSpec.durationOf(context, reverseDuration),
      switchInCurve: MotionSpec.enter,
      switchOutCurve: MotionSpec.exit,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topCenter,
        children: <Widget>[...previousChildren, ?currentChild],
      ),
      transitionBuilder: (child, animation) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: MotionSpec.enter,
          reverseCurve: MotionSpec.exit,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// 列表条目首次出现时的轻微入场：淡入 + 4dp 上移。
///
/// 只给首屏（前 [maxAnimatedIndex] 条）使用，避免长列表滚动时重复播放造成
/// 干扰；分页追加的新条目不再播放入场。系统减弱动效时直接显示。
class AppItemReveal extends StatefulWidget {
  const AppItemReveal({
    super.key,
    required this.child,
    required this.index,
    this.maxAnimatedIndex = 8,
  });

  final Widget child;
  final int index;

  /// 仅 `index < maxAnimatedIndex` 的条目播放入场。
  final int maxAnimatedIndex;

  @override
  State<AppItemReveal> createState() => _AppItemRevealState();
}

class _AppItemRevealState extends State<AppItemReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: MotionSpec.short,
  );
  Timer? _delayTimer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MotionSpec.reduced(context) ||
        widget.index >= widget.maxAnimatedIndex) {
      _controller.value = 1;
      return;
    }
    final delay = Duration(milliseconds: widget.index.clamp(0, 6) * 24);
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _controller,
      curve: MotionSpec.enter,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.04),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}
