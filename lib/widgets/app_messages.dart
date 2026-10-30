import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

class AppMessages extends StatefulWidget {
  const AppMessages({super.key, required this.floating, required this.child});

  final bool floating;
  final Widget child;

  static AppMessagesState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MessageScope>()?.state;

  static AppMessagesState of(BuildContext context) => maybeOf(context)!;

  @override
  State<AppMessages> createState() => AppMessagesState();
}

class AppMessagesState extends State<AppMessages> {
  final _host = MiuixSnackbarHostState();

  Future<void> show(
    String message, {
    Duration duration = const Duration(seconds: 4),
    ({String label, VoidCallback onPressed})? action,
  }) async {
    final previous = await _host.newestSnackbarData();
    await previous?.dismiss();
    final result = await _host.showSnackbar(
      message,
      duration: MiuixSnackbarDuration.custom(duration.inMilliseconds),
      actionLabel: action?.label,
    );
    if (result == MiuixSnackbarResult.actionPerformed) action?.onPressed();
  }

  @override
  void dispose() {
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _MessageScope(
    state: this,
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      ),
      child: MiuixSurface(
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            Positioned.fill(
              child: SafeArea(
                minimum: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: MiuixSnackbarHost(
                  state: _host,
                  builder: (context, data) => Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.floating ? 12 : 0,
                    ),
                    child: MiuixSnackbar(
                      data: data,
                      cornerRadius: widget.floating ? 16 : 0,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _MessageScope extends InheritedWidget {
  const _MessageScope({required this.state, required super.child});

  final AppMessagesState state;

  @override
  bool updateShouldNotify(_MessageScope oldWidget) => state != oldWidget.state;
}
