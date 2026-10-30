import 'app_preference.dart';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

/// 共用菜单触发区、弹层边界与路由返回行为。
class AppMenu extends StatefulWidget {
  const AppMenu({
    super.key,
    required this.title,
    required this.items,
    this.alignLeading = false,
    this.summary,
    this.value,
    this.enabled = true,
    this.collapseOnSelection = true,
    this.insideMargin = MiuixBasicComponentDefaults.insideMargin,
  }) : icon = null;

  const AppMenu.icon({
    super.key,
    required this.icon,
    required this.items,
    this.enabled = true,
    this.collapseOnSelection = true,
  }) : alignLeading = false,
       title = null,
       summary = null,
       value = null,
       insideMargin = EdgeInsets.zero;

  final bool alignLeading;
  final String? title;
  final String? summary;
  final String? value;
  final Widget? icon;
  final List<MiuixDropdownItem> items;
  final bool enabled;
  final bool collapseOnSelection;
  final EdgeInsetsGeometry insideMargin;

  @override
  State<AppMenu> createState() => _AppMenuState();
}

class _AppMenuState extends State<AppMenu> with WidgetsBindingObserver {
  final _anchorKey = GlobalKey();
  LocalHistoryEntry? _history;
  Rect _anchorBounds = Rect.zero;
  bool _expanded = false;

  bool get _enabled => widget.enabled && widget.items.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    _close();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_expanded && !TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _close();
      });
    }
  }

  @override
  void didUpdateWidget(AppMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_expanded && !_enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _close();
      });
    }
  }

  void _removeHistory() {
    final history = _history;
    _history = null;
    history?.remove();
  }

  void _close() {
    if (!_expanded) return;
    setState(() => _expanded = false);
    _removeHistory();
  }

  void _open() {
    final box = _anchorKey.currentContext!.findRenderObject() as RenderBox;
    final overlay =
        Overlay.of(context, rootOverlay: true).context.findRenderObject()
            as RenderBox;
    setState(() {
      _anchorBounds =
          box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
      _expanded = true;
    });
    final route = ModalRoute.of(context);
    if (route != null) {
      final history = LocalHistoryEntry(onRemove: _close);
      _history = history;
      route.addLocalHistoryEntry(history);
    }
    HapticFeedback.selectionClick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expanded = false;
    _removeHistory();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    final colors = theme.colors;
    final onPressed = _enabled ? (_expanded ? _close : _open) : null;
    final actionColor = _enabled
        ? colors.onSurfaceVariantActions
        : colors.disabledOnSecondaryVariant;
    final trigger = widget.icon != null
        ? MiuixIconButton(
            onPressed: onPressed,
            selected: _expanded,
            child: widget.icon!,
          )
        : ClipPath(
            clipper: const ShapeBorderClipper(
              shape: MiuixSquircleBorder(cornerRadius: 16),
            ),
            child: AppPreference(
              title: widget.title,
              alignLeading: widget.alignLeading,
              summary: widget.summary,
              insideMargin: widget.insideMargin,
              enabled: _enabled,
              holdDownState: _expanded,
              onClick: onPressed,
              role: MiuixBasicComponentRole.dropdownList,
              endActions: [
                if (widget.value != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: MiuixText(
                        widget.value!,
                        style: theme.textStyles.body2,
                        color: colors.onSurfaceVariantSummary,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                MiuixDropdownArrowEndAction(actionColor: actionColor),
              ],
            ),
          );
    // 窗口弹层使用根 Overlay 的尺寸，支持侧栏和嵌套路由。
    final media = MediaQuery.of(Overlay.of(context, rootOverlay: true).context);
    final availableHeight = math.max(
      0.0,
      media.size.height - media.padding.vertical - media.viewInsets.bottom,
    );
    final availableWidth = math.max(
      0.0,
      media.size.width - media.viewPadding.horizontal - 24,
    );
    return Stack(
      children: [
        KeyedSubtree(key: _anchorKey, child: trigger),
        MiuixWindowListPopup(
          show: _expanded,
          anchorBounds: _anchorBounds,
          alignment: MiuixPopupAlign.end,
          popupPositionProvider:
              MiuixListPopupDefaults.dropdownPositionProvider(
                horizontalMargin: 12,
              ),
          onDismissRequest: _close,
          maxHeight: math.min(
            MiuixBasicComponentDefaults.minHeight * 5,
            availableHeight / 2,
          ),
          minWidth: math.min(MiuixListPopupDefaults.minWidth, availableWidth),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: availableWidth),
            child: MiuixListPopupColumn(
              children: [
                MiuixDropdownEntriesPopupContent(
                  entries: [MiuixDropdownEntry(items: widget.items)],
                  dropdownColors: MiuixDropdownDefaults.dropdownColors(context),
                  onItemClick: (_, index) {
                    if (widget.collapseOnSelection) _close();
                    HapticFeedback.selectionClick();
                    widget.items[index].onClick?.call();
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
