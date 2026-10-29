import 'package:flutter/widgets.dart';

import 'package:flutter_miuix/miuix.dart';

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => Navigator.of(context, rootNavigator: true).push<T>(
  _AppOverlayRoute<T>(builder: builder, dismissible: barrierDismissible),
);

Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => Navigator.of(context, rootNavigator: true).push<T>(
  _AppOverlayRoute<T>(builder: builder, dismissible: true, sheet: true),
);

class _AppOverlayRoute<T> extends PopupRoute<T> {
  _AppOverlayRoute({
    required this.builder,
    required this.dismissible,
    this.sheet = false,
  });

  final WidgetBuilder builder;
  final bool dismissible;
  final bool sheet;
  final visible = ValueNotifier(true);
  bool _closing = false;
  bool _finishing = false;
  T? _result;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => false;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => Duration.zero;

  @override
  bool didPop(T? result) {
    if (_finishing || willHandlePopInternally) return super.didPop(result);
    if (_closing) return false;
    _closing = true;
    _result = result;
    visible.value = false;
    return false;
  }

  void finish() {
    final owner = navigator;
    if (owner == null) return;
    _finishing = true;
    if (isCurrent) {
      owner.pop(_result);
    } else {
      owner.removeRoute(this, _result);
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _AppOverlayScope(
    route: this,
    child: SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: constraints.biggest),
          child: MiuixPopupScope(
            establishRoot: true,
            child: MiuixPopupHost(
              child: sheet
                  ? ValueListenableBuilder<bool>(
                      valueListenable: visible,
                      builder: (context, show, _) => MiuixOverlayBottomSheet(
                        show: show,
                        outsideMargin: MiuixDialogDefaults.outsideMargin,
                        insideMargin: Size.zero,
                        onDismissRequest: () => Navigator.of(context).pop(),
                        onDismissFinished: finish,
                        content: SafeArea(
                          top: false,
                          left: false,
                          right: false,
                          child: Builder(builder: builder),
                        ),
                      ),
                    )
                  : Builder(builder: builder),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  void dispose() {
    visible.dispose();
    super.dispose();
  }
}

class _AppOverlayScope extends InheritedWidget {
  const _AppOverlayScope({required this.route, required super.child});
  final _AppOverlayRoute<dynamic> route;
  static _AppOverlayRoute<dynamic> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AppOverlayScope>()!.route;
  @override
  bool updateShouldNotify(_AppOverlayScope oldWidget) =>
      route != oldWidget.route;
}

/// 短确认使用对话框，滚动内容使用抽屉；外观与转场由 Miuix 处理。
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    this.title,
    this.icon,
    this.content,
    this.actions = const [],
    this.sheet = true,
    this.dismissible = true,
    this.endAction,
  });
  final String? title;
  final Widget? icon;
  final Widget? content;
  final List<Widget> actions;
  final bool sheet;
  final bool dismissible;
  final Widget? endAction;

  @override
  Widget build(BuildContext context) {
    final route = _AppOverlayScope.of(context);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!sheet) ?icon,
        if (content != null)
          if (sheet) Flexible(child: content!) else content!,
        if (actions.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
              top: MiuixDialogDefaults.insideMargin.height,
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: MiuixDialogDefaults.outsideMargin.width,
              runSpacing: MiuixDialogDefaults.outsideMargin.height,
              children: actions,
            ),
          ),
      ],
    );
    return ValueListenableBuilder<bool>(
      valueListenable: route.visible,
      builder: (context, show, _) => sheet
          ? MiuixOverlayBottomSheet(
              show: show,
              title: title,
              startAction: icon,
              endAction: endAction,
              sheetMaxWidth: MiuixDialogDefaults.maxWidth,
              outsideMargin: MiuixDialogDefaults.outsideMargin,
              insideMargin: MiuixDialogDefaults.insideMargin,
              allowDismiss: route.dismissible && dismissible,
              onDismissRequest: () => Navigator.of(context).pop(),
              onDismissFinished: route.finish,
              content: SafeArea(
                top: false,
                left: false,
                right: false,
                child: body,
              ),
            )
          : MiuixOverlayDialog(
              show: show,
              title: title,
              onDismissRequest: route.dismissible
                  ? () => Navigator.of(context).pop()
                  : null,
              onDismissFinished: route.finish,
              content: body,
            ),
    );
  }
}
