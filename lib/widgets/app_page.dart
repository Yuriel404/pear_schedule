import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

class AppPage extends StatefulWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.content,
    this.subtitle = '',
    this.actions,
    this.showBack = true,
    this.scrollable = false,
    this.maxContentWidth = 840,
  });

  // 示例 GroupCard 的页面外侧边距；组件内部使用各自的默认边距。
  static const contentMargin = EdgeInsets.symmetric(horizontal: 12);

  final String title;
  final String subtitle;
  final Widget Function(EdgeInsets padding) content;
  final List<Widget>? actions;
  final bool showBack;
  final bool scrollable;
  final double maxContentWidth;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  final _scrollBehavior = miuixScrollBehavior();

  @override
  void dispose() {
    _scrollBehavior.state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: constraints.biggest),
          child: MiuixScaffold(
            topBar: MiuixTopAppBar(
              title: widget.title,
              blurred: true,
              subtitle: widget.subtitle,
              scrollBehavior: widget.scrollable ? _scrollBehavior : null,
              navigationIcon: widget.showBack
                  ? MiuixIconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Icon(Icons.arrow_back_rounded),
                    )
                  : null,
              actions: widget.actions,
            ),
            content: (padding) {
              final body = Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widget.maxContentWidth),
                  child: widget.content(padding + AppPage.contentMargin),
                ),
              );
              return widget.scrollable
                  ? MiuixScrollBehaviorListener(
                      behavior: _scrollBehavior,
                      child: body,
                    )
                  : body;
            },
          ),
        ),
      ),
    ),
  );
}
