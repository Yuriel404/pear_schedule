import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/motion_spec.dart';

/// 应用内 WebView 的统一浏览器外壳。
///
/// 顶部显示页面标题与当前主机名小字；刷新、在浏览器中打开、分享、全屏统一收进
/// 右上角「更多」菜单；当前主机不可信时，在内容上方常驻一条警告条幅。进入全屏后
/// 隐藏标题栏，只保留右上角的退出全屏按钮。
///
/// 外壳只负责展示，不持有 [WebViewController]；当前主机、是否可信、加载进度与
/// 全屏状态都由调用方驱动。这样切换全屏或弹出可信警告时，WebView 在元素树里的
/// 位置保持不变，底层平台视图不会被重建或重新加载。
class WebViewBrowserShell extends StatelessWidget {
  const WebViewBrowserShell({
    super.key,
    required this.title,
    required this.host,
    required this.trusted,
    required this.progress,
    required this.child,
    required this.onReload,
    required this.onOpenInBrowser,
    required this.onShare,
    required this.onToggleFullscreen,
    required this.fullscreen,
    this.onBack,
  });

  final String title;

  /// 当前网页的主机名（`Uri.host`）。普通浏览时也保留在标题下方的小字里。
  final String host;

  /// 当前主机是否可信；为 false 时在内容上方显示警告条幅。
  final bool trusted;

  /// 0..100 的加载进度。单独用 [ValueListenable] 驱动顶部细进度条，避免每次
  /// 进度变化都重建整个页面（包含 WebView）。
  final ValueListenable<int> progress;

  final Widget child;
  final VoidCallback onReload;
  final VoidCallback onOpenInBrowser;
  final VoidCallback onShare;
  final VoidCallback onToggleFullscreen;
  final bool fullscreen;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: fullscreen ? null : _buildAppBar(context, scheme),
      body: Stack(
        children: [
          Column(
            children: [
              _HostWarningBanner(
                host: host,
                visible: !trusted && host.isNotEmpty,
                useTopSafeArea: fullscreen,
                rightInset: fullscreen ? 68 : 12,
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _LoadingBar(progress: progress),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (fullscreen)
            Positioned(
              top: 0,
              right: 0,
              child: SafeArea(
                minimum: const EdgeInsets.all(8),
                child: Material(
                  color: Colors.black.withValues(alpha: 0.56),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: IconButton(
                    tooltip: '退出全屏',
                    onPressed: onToggleFullscreen,
                    icon: const Icon(
                      Icons.fullscreen_exit_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, ColorScheme scheme) {
    return AppBar(
      backgroundColor: Colors.transparent,
      leading: onBack == null
          ? null
          : IconButton(
              tooltip: '返回',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
      titleSpacing: 4,
      title: _PageTitle(
        title: title,
        host: host,
        trusted: trusted,
        scheme: scheme,
      ),
      actions: [
        PopupMenuButton<_BrowserAction>(
          tooltip: '更多',
          icon: const Icon(Icons.more_vert_rounded),
          onSelected: (action) {
            switch (action) {
              case _BrowserAction.reload:
                onReload();
              case _BrowserAction.openInBrowser:
                onOpenInBrowser();
              case _BrowserAction.share:
                onShare();
              case _BrowserAction.fullscreen:
                onToggleFullscreen();
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: _BrowserAction.reload,
              child: _MenuActionRow(icon: Icons.refresh_rounded, label: '刷新'),
            ),
            PopupMenuItem(
              value: _BrowserAction.openInBrowser,
              child: _MenuActionRow(
                icon: Icons.open_in_browser_rounded,
                label: '在浏览器中打开',
              ),
            ),
            PopupMenuItem(
              value: _BrowserAction.share,
              child: _MenuActionRow(icon: Icons.share_outlined, label: '分享'),
            ),
            PopupMenuItem(
              value: _BrowserAction.fullscreen,
              child: _MenuActionRow(
                icon: Icons.fullscreen_rounded,
                label: '全屏',
              ),
            ),
          ],
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

enum _BrowserAction { reload, openInBrowser, share, fullscreen }

class _PageTitle extends StatelessWidget {
  const _PageTitle({
    required this.title,
    required this.host,
    required this.trusted,
    required this.scheme,
  });

  final String title;
  final String host;
  final bool trusted;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            height: 1.15,
          ),
        ),
        if (host.isNotEmpty) ...[
          const SizedBox(height: 1),
          Text(
            host,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: trusted ? scheme.onSurfaceVariant : scheme.error,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              height: 1.2,
            ),
          ),
        ],
      ],
    );
  }
}

class _MenuActionRow extends StatelessWidget {
  const _MenuActionRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
    );
  }
}

class _LoadingBar extends StatelessWidget {
  const _LoadingBar({required this.progress});

  final ValueListenable<int> progress;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: progress,
      builder: (context, value, child) {
        final visible = value < 100;
        return IgnorePointer(
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: MotionSpec.durationOf(context, MotionSpec.short),
            curve: MotionSpec.curveOf(context, MotionSpec.standard),
            child: LinearProgressIndicator(
              minHeight: 2,
              value: value <= 0 ? null : value.clamp(0, 100) / 100,
            ),
          ),
        );
      },
    );
  }
}

class _HostWarningBanner extends StatelessWidget {
  const _HostWarningBanner({
    required this.host,
    required this.visible,
    required this.useTopSafeArea,
    required this.rightInset,
  });

  final String host;
  final bool visible;
  final bool useTopSafeArea;
  final double rightInset;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final content = Padding(
      padding: EdgeInsets.fromLTRB(12, 8, rightInset, 8),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '内容来自 $host，不是梨课程或南京理工大学管理的可信网站，'
              '请谨慎填写个人信息。',
              style: TextStyle(
                color: scheme.onErrorContainer,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      liveRegion: true,
      child: Material(
        color: scheme.errorContainer,
        child: useTopSafeArea
            ? SafeArea(bottom: false, child: content)
            : content,
      ),
    );
  }
}
