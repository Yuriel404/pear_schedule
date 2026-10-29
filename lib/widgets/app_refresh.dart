import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

import '../app/app_typography.dart';

class AppRefresh extends StatefulWidget {
  const AppRefresh({super.key, required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  State<AppRefresh> createState() => _AppRefreshState();
}

class _AppRefreshState extends State<AppRefresh> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) => MiuixPullToRefresh(
    isRefreshing: _refreshing,
    onRefresh: _refresh,
    color: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
    refreshTexts: const ['下拉刷新', '松开刷新', '正在刷新', '刷新完成'],
    refreshTextStyle: AppTypography.footnote,
    child: widget.child,
  );
}
