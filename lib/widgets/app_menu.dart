import 'package:flutter/material.dart';

/// 将窗口级菜单纳入当前路由的返回顺序。
class AppMenu extends StatefulWidget {
  const AppMenu({super.key, required this.builder});

  final Widget Function(ValueChanged<bool> onExpandedChange) builder;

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
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey((_anchorState, _generation)),
    child: widget.builder(_expandedChanged),
  );
}
