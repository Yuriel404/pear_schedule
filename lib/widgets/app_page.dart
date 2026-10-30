import 'package:text_spacing/text_spacing.dart';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_miuix/miuix.dart';

import '../app/app_typography.dart';

class AppPage extends StatefulWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.content,
    this.subtitle = '',
    this.actions,
    this.showBack = true,
    this.scrollable = false,
    this.resizeToAvoidBottomInset = true,
    this.maxContentWidth = 840,
  });

  static const contentMargin = EdgeInsets.symmetric(horizontal: 12);

  final String title;
  final String subtitle;
  final Widget Function(EdgeInsets padding) content;
  final List<Widget>? actions;
  final bool showBack;
  final bool scrollable;
  final bool resizeToAvoidBottomInset;
  final double maxContentWidth;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  final _scrollController = ScrollController(keepScrollOffset: false);
  final _headerState = MiuixTopAppBarState();
  double _titleHeight = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_syncHeader);
  }

  void _syncHeader() {
    _headerState.heightOffset =
        widget.scrollable && _scrollController.hasClients
        ? -_scrollController.position.pixels
        : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measureTitle();
  }

  @override
  void didUpdateWidget(AppPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.title != oldWidget.title ||
        widget.subtitle != oldWidget.subtitle) {
      _measureTitle();
    }
  }

  void _measureTitle() {
    final theme = MiuixTheme.of(context);
    double height(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpacing.span(
          text: text,
          textScaler: MediaQuery.textScalerOf(context),
          style: DefaultTextStyle.of(
            context,
          ).style.merge(style.withMiuixWeight(theme.fontWeightAdjustment)),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      final result = painter.height;
      painter.dispose();
      return result;
    }

    _titleHeight = height(widget.title, theme.textStyles.title1);
    if (widget.subtitle.isNotEmpty) {
      _titleHeight += height(widget.subtitle, theme.textStyles.body2);
    }
    _headerState.heightOffsetLimit = -_titleHeight;
    _syncHeader();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _headerState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      bottom:
          widget.resizeToAvoidBottomInset &&
              TickerMode.valuesOf(context).enabled
          ? MediaQuery.viewInsetsOf(context).bottom
          : 0,
    ),
    child: SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: constraints.biggest),
          child: MiuixSurface(child: MiuixPopupScope(child: _buildLayout())),
        ),
      ),
    ),
  );

  Widget _buildLayout() => AnimatedBuilder(
    animation: _headerState,
    builder: (context, _) {
      final insets = MediaQuery.paddingOf(context);
      final collapsed = -_headerState.heightOffset;
      final bottomPadding = widget.subtitle.isEmpty
          ? MiuixTopAppBarDefaults.largeTitleBottomPadding
          : MiuixTopAppBarDefaults.subtitleBottomPadding;
      // 顶栏与正文共享同帧计算的高度，首帧预留标题区域。
      final headerHeight =
          insets.top +
          MiuixTopAppBarDefaults.collapsedHeight +
          _titleHeight -
          collapsed +
          bottomPadding;
      return Stack(
        fit: StackFit.expand,
        children: [
          PrimaryScrollController(
            controller: _scrollController,
            automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (notification) {
                if (notification.depth == 0 &&
                    notification.metrics.axis == Axis.vertical) {
                  _syncHeader();
                }
                return false;
              },
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widget.maxContentWidth),
                  child: widget.content(
                    EdgeInsets.only(top: headerHeight, bottom: insets.bottom) +
                        AppPage.contentMargin,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _AppPageTopBar(
              title: widget.title,
              subtitle: widget.subtitle,
              actions: widget.actions,
              showBack: widget.showBack,
              titleHeight: _titleHeight,
              collapsed: collapsed,
              topInset: insets.top,
              bottomPadding: bottomPadding,
            ),
          ),
          const MiuixPopupHost(),
        ],
      );
    },
  );
}

class _AppPageTopBar extends StatelessWidget {
  const _AppPageTopBar({
    required this.title,
    required this.subtitle,
    required this.actions,
    required this.showBack,
    required this.titleHeight,
    required this.collapsed,
    required this.topInset,
    required this.bottomPadding,
  });

  final String title;
  final String subtitle;
  final List<Widget>? actions;
  final bool showBack;
  final double titleHeight;
  final double collapsed;
  final double topInset;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    final fraction = collapsed / titleHeight;
    final largeOpacity =
        (1 - fraction * MiuixTopAppBarDefaults.largeTitleFadeRate).clamp(
          0.0,
          1.0,
        );
    final smallVisible =
        fraction >= MiuixTopAppBarDefaults.smallTitleRevealFraction;
    final sigma = 24 * MiuixBlurDefaults.blurRadiusToSigma;
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: ColoredBox(
          color: theme.colors.surface.withValues(alpha: 0.55),
          child: Padding(
            padding: EdgeInsets.only(top: topInset, bottom: bottomPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: MiuixTopAppBarDefaults.collapsedHeight,
                  child: NavigationToolbar(
                    centerMiddle: true,
                    leading: showBack
                        ? Padding(
                            padding: const EdgeInsets.only(
                              left:
                                  MiuixTopAppBarDefaults.navigationIconPadding,
                            ),
                            child: MiuixIconButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                              child: const Icon(Icons.arrow_back_rounded),
                            ),
                          )
                        : null,
                    middle: TweenAnimationBuilder<double>(
                      tween: Tween(end: smallVisible ? 1 : 0),
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      builder: (context, opacity, child) => Opacity(
                        opacity: opacity,
                        child: Transform.translate(
                          offset: Offset(
                            0,
                            MiuixTopAppBarDefaults.smallTitleRisePx *
                                (1 - opacity),
                          ),
                          child: child,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MiuixText(
                            title,
                            style: AppTypography.headline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (subtitle.isNotEmpty)
                            MiuixText(
                              subtitle,
                              style: theme.textStyles.body2,
                              color: theme.colors.onSurfaceVariantSummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    trailing: actions == null || actions!.isEmpty
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(
                              right: MiuixTopAppBarDefaults.actionIconPadding,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: actions!,
                            ),
                          ),
                  ),
                ),
                SizedBox(
                  height: titleHeight - collapsed,
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned(
                        top: -collapsed,
                        left: MiuixTopAppBarDefaults.titlePadding,
                        right: MiuixTopAppBarDefaults.titlePadding,
                        child: Opacity(
                          opacity: largeOpacity,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MiuixText(
                                title,
                                style: theme.textStyles.title1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (subtitle.isNotEmpty)
                                MiuixText(
                                  subtitle,
                                  style: theme.textStyles.body2,
                                  color: theme.colors.onSurfaceVariantSummary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
