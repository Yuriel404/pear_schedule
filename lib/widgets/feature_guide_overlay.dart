import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 单个引导步骤：高亮一个目标并给出简短操作说明。
class FeatureGuideStep {
  const FeatureGuideStep({
    required this.targetKey,
    required this.title,
    required this.description,
    this.placement = FeatureGuidePlacement.above,
    this.highlightFraction = 1.0,
    this.highlightInsetTop = 0,
    this.highlightInsetBottom = 0,
  });

  final GlobalKey targetKey;
  final String title;
  final String description;
  final FeatureGuidePlacement placement;

  /// 目标区域内真正高亮的比例（0–1），例如时间轴只高亮上方一段空白区。
  final double highlightFraction;

  /// 在目标区域内再收紧高亮框（例如时间轴顶部让出标题区）。
  final double highlightInsetTop;
  final double highlightInsetBottom;
}

enum FeatureGuidePlacement { above, below }

/// 首次使用某功能时的指向式引导。
///
/// 只负责展示当前步骤，不负责“是否看过”的持久化：调用方根据功能 key 决定
/// 是否打开本组件。目标不在首屏时按 `maxScrollAttempts` 滚动，仍找不到则跳过
/// 该步，避免遮罩卡在一处无法关闭。
class FeatureGuideOverlay extends StatefulWidget {
  const FeatureGuideOverlay({
    super.key,
    required this.steps,
    required this.onFinished,
    this.onSkip,
    this.maxScrollAttempts = 3,
  });

  final List<FeatureGuideStep> steps;
  final VoidCallback onFinished;
  final VoidCallback? onSkip;
  final int maxScrollAttempts;

  @override
  State<FeatureGuideOverlay> createState() => _FeatureGuideOverlayState();
}

class _FeatureGuideOverlayState extends State<FeatureGuideOverlay> {
  int _index = 0;
  int _scrollAttempts = 0;
  bool _settling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisible());
  }

  void _ensureVisible() {
    if (!mounted || _index >= widget.steps.length) return;
    final step = widget.steps[_index];
    final targetContext = step.targetKey.currentContext;
    if (targetContext == null) {
      if (_scrollAttempts < widget.maxScrollAttempts) {
        _scrollAttempts++;
        WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisible());
      }
      return;
    }
    final position = Scrollable.maybeOf(targetContext)?.position;
    if (_settling || position == null) return;
    _settling = true;
    unawaited(() async {
      try {
        await Scrollable.ensureVisible(
          targetContext,
          alignment: 0.5,
          duration: Duration.zero,
        );
      } catch (_) {
        // 引导只辅助展示，无法滚动时保持当前画面。
      } finally {
        if (mounted) setState(() => _settling = false);
      }
    }());
  }

  void _next() {
    if (_index + 1 >= widget.steps.length) {
      widget.onFinished();
      return;
    }
    setState(() {
      _index++;
      _scrollAttempts = 0;
      _settling = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisible());
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.steps[_index];
    final targetBox =
        step.targetKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox = context.findRenderObject() as RenderBox?;
    final overlaySize = overlayBox?.size ?? Size.zero;
    Rect? targetRect;
    if (targetBox != null && targetBox.attached && overlayBox != null) {
      final topLeft = overlayBox.globalToLocal(
        targetBox.localToGlobal(Offset.zero),
      );
      targetRect = topLeft & targetBox.size;
      final insetTop = step.highlightInsetTop;
      final insetBottom = step.highlightInsetBottom;
      final top = targetRect.top + insetTop;
      final bottom = targetRect.bottom - insetBottom;
      var height = bottom - top;
      if (step.highlightFraction < 1.0 && height > 0) {
        height = height * step.highlightFraction;
      }
      if (height > 0) {
        targetRect = Rect.fromLTWH(
          targetRect.left + 12,
          top,
          targetRect.width - 24,
          height,
        );
      }
    }
    // 目标在屏幕下半部时，卡片放在目标上方，避免遮挡被指引的控件。
    final targetInLowerHalf =
        targetRect != null &&
        targetRect.center.dy > overlaySize.height * 0.55;
    // 目标整体在上部时卡片放下面，反之放下面会遮住目标。
    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onSkip ?? widget.onFinished,
              child: CustomPaint(
                painter: _HolePainter(targetRect),
              ),
            ),
          ),
          if (targetRect != null)
            Positioned.fromRect(
              rect: targetRect.inflate(6),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.accent(context),
                      width: 2.5,
                    ),
                  ),
                ),
              ),
            ),
          if (targetInLowerHalf)
            Positioned(
              left: 16,
              right: 16,
              top: 32,
              child: _GuideCard(
                step: step,
                index: _index,
                total: widget.steps.length,
                targetRect: targetRect,
                onNext: _next,
                onSkip: widget.onSkip ?? widget.onFinished,
              ),
            )
          else
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: _GuideCard(
                step: step,
                index: _index,
                total: widget.steps.length,
                targetRect: targetRect,
                onNext: _next,
                onSkip: widget.onSkip ?? widget.onFinished,
              ),
            ),
        ],
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.step,
    required this.index,
    required this.total,
    required this.onNext,
    required this.onSkip,
    required this.targetRect,
  });

  final FeatureGuideStep step;
  final int index;
  final int total;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final Rect? targetRect;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(context);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(18),
      elevation: 12,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${index + 1} / $total',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accentDeep(context),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    step.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onSkip,
                  child: const Text('跳过'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              step.description,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: onNext,
                child: Text(index + 1 == total ? '知道了' : '下一步'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HolePainter extends CustomPainter {
  const _HolePainter(this.targetRect);

  final Rect? targetRect;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black.withValues(alpha: 0.52);
    final hole = targetRect?.inflate(6);
    if (hole == null) {
      canvas.drawRect(Offset.zero & size, paint);
      return;
    }
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            hole.left.clamp(0, size.width),
            hole.top.clamp(0, size.height),
            hole.right.clamp(0, size.width),
            hole.bottom.clamp(0, size.height),
          ),
          const Radius.circular(16),
        ),
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _HolePainter oldDelegate) =>
      oldDelegate.targetRect != targetRect;
}
