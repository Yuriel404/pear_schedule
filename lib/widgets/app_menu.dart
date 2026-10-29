import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

/// 将窗口级菜单纳入当前路由的返回顺序。
class AppMenu extends StatefulWidget {
  const AppMenu({super.key, required this.builder});

  final Widget Function(ValueChanged<bool> onExpandedChange, double maxHeight)
  builder;

  @override
  State<AppMenu> createState() => _AppMenuState();
}

class _AppMenuState extends State<AppMenu> {
  LocalHistoryEntry? _history;
  (Size, bool)? _anchorState;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final anchorState = (
      MediaQuery.sizeOf(context),
      TickerMode.valuesOf(context).enabled,
    );
    if (_anchorState != null && _anchorState != anchorState) {
      final history = _history;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_history, history)) _removeHistory();
      });
    }
    _anchorState = anchorState;
  }

  void _removeHistory() {
    final history = _history;
    _history = null;
    history?.remove();
  }

  void _expandedChanged(bool expanded) {
    if (!expanded) {
      _removeHistory();
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || _history != null) return;
    late final LocalHistoryEntry history;
    history = LocalHistoryEntry(
      onRemove: () {
        if (!identical(_history, history)) return;
        _history = null;
        if (mounted) setState(() => _generation++);
      },
    );
    _history = history;
    route.addLocalHistoryEntry(history);
  }

  @override
  void dispose() {
    _removeHistory();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final availableHeight = math.max(
      0.0,
      media.size.height - media.padding.vertical - media.viewInsets.bottom,
    );
    final maxHeight = math.min(256.0, availableHeight / 2);
    return ClipPath(
      clipper: const ShapeBorderClipper(
        shape: MiuixSquircleBorder(cornerRadius: 16),
      ),
      child: KeyedSubtree(
        key: ValueKey((_anchorState, _generation)),
        child: widget.builder(_expandedChanged, maxHeight),
      ),
    );
  }
}
