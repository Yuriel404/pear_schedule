import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/external_link_service.dart';
import '../services/trusted_web_host.dart';
import '../widgets/app_toast.dart';
import '../widgets/webview_browser_shell.dart';

/// 是否支持 App 内 WebView 打开教务原文。
///
/// 只覆盖 Android 与 iOS；其它平台回退系统浏览器。
bool get jwcWebViewSupported {
  if (kIsWeb) return false;
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}

/// 打开教务通知原文。
///
/// - 原生 Android / iOS：进入 App 内 WebView 页面，并可随时在浏览器中打开；
/// - Web 端和其它原生平台：直接外部浏览器打开。Web 端列表点击原文时也走这里。
Future<void> openJwcOriginal(
  BuildContext context, {
  required String url,
  String? title,
}) async {
  final trimmed = url.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      (uri.scheme.toLowerCase() != 'http' &&
          uri.scheme.toLowerCase() != 'https')) {
    if (context.mounted) {
      AppToast.show(context, '原文地址不可用', error: true);
    }
    return;
  }

  if (kIsWeb || !jwcWebViewSupported) {
    final ok = await ExternalLinkService().open(uri);
    if (!ok && context.mounted) {
      AppToast.show(context, '无法打开原文，请检查浏览器设置', error: true);
    }
    return;
  }

  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) =>
          JwcNoticeWebViewPage(url: trimmed, title: (title ?? '').trim()),
      settings: const RouteSettings(name: '/jwc-notices/webview'),
    ),
  );
}

/// 教务通知原文的 App 内 WebView 页面。
///
/// 只负责展示原站页面等外部兜底，不解析正文；复用了计算器页的浏览器外壳，
/// 提供可信域名提示、刷新、在浏览器打开、分享和全屏。原站里的附件下载链接
/// 交给系统浏览器处理，避免 WebView 无下载监听时点击无反应。
class JwcNoticeWebViewPage extends StatefulWidget {
  const JwcNoticeWebViewPage({super.key, required this.url, this.title = ''});

  final String url;
  final String title;

  @override
  State<JwcNoticeWebViewPage> createState() => _JwcNoticeWebViewPageState();
}

class _JwcNoticeWebViewPageState extends State<JwcNoticeWebViewPage> {
  WebViewController? _controller;
  final ValueNotifier<int> _progress = ValueNotifier<int>(0);
  String? _failure;
  late Uri _entryUri;
  late Uri _currentUri;
  late String _displayTitle;
  bool _isFullscreen = false;

  @override
  void initState() {
    super.initState();
    _entryUri = Uri.tryParse(widget.url.trim()) ?? Uri();
    _currentUri = _entryUri;
    final initialTitle = widget.title.trim();
    _displayTitle = initialTitle.isEmpty ? '查看原文' : initialTitle;
    if (jwcWebViewSupported) {
      unawaited(_boot());
    } else {
      _failure = '当前平台不支持内嵌网页视图';
      _progress.value = 100;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    if (_isFullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  Future<void> _boot() async {
    if (!jwcWebViewSupported) return;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: _handlePageStarted,
          onPageFinished: _handlePageFinished,
          onUrlChange: _handleUrlChange,
          onProgress: (value) {
            if (!mounted) return;
            _progress.value = value;
          },
          onNavigationRequest: _handleNavigation,
          onWebResourceError: (error) {
            if (!mounted) return;
            if (error.isForMainFrame != true) return;
            _progress.value = 100;
            setState(() => _failure = '页面没能加载，检查网络后重试');
          },
        ),
      );
    if (!mounted) return;
    setState(() => _controller = controller);
    await controller.loadRequest(_entryUri);
  }

  void _handlePageStarted(String url) {
    if (!mounted) return;
    _progress.value = 0;
    _updateCurrentUri(url);
    if (_failure != null) {
      setState(() => _failure = null);
    }
  }

  Future<void> _handlePageFinished(String url) async {
    _progress.value = 100;
    _updateCurrentUri(url);
    await _refreshPageTitle();
  }

  Future<void> _refreshPageTitle() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final pageTitle = (await controller.getTitle())?.trim() ?? '';
      if (!mounted || pageTitle.isEmpty || pageTitle == _displayTitle) {
        return;
      }
      setState(() => _displayTitle = pageTitle);
    } catch (_) {
      // 某些页面拿不到 document.title 时保留文章标题兜底。
    }
  }

  void _handleUrlChange(UrlChange change) {
    _updateCurrentUri(change.url);
  }

  void _updateCurrentUri(String? url) {
    if (url == null) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return;
    if (_currentUri.host == uri.host) {
      _currentUri = uri;
      return;
    }
    if (!mounted) return;
    setState(() => _currentUri = uri);
  }

  /// http(s) 页面留在 WebView；其它协议（mailto / tel / javascript 等）拦掉。
  /// 原站附件链接交给外部浏览器，避免 Android WebView 没有下载监听时无反应。
  NavigationDecision _handleNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return NavigationDecision.prevent;
    }
    if (_looksLikeDownloadPath(uri.path)) {
      unawaited(_openExternal(uri));
      return NavigationDecision.prevent;
    }
    return NavigationDecision.navigate;
  }

  bool _looksLikeDownloadPath(String path) {
    final lower = path.toLowerCase();
    for (final extension in const [
      '.pdf',
      '.doc',
      '.docx',
      '.xls',
      '.xlsx',
      '.ppt',
      '.pptx',
      '.zip',
      '.rar',
      '.7z',
      '.txt',
      '.csv',
      '.apk',
    ]) {
      if (lower.endsWith(extension)) return true;
    }
    return false;
  }

  Future<void> _handleBack() async {
    if (_isFullscreen) {
      await _setFullscreen(false);
      return;
    }
    final controller = _controller;
    if (controller != null && await controller.canGoBack()) {
      await controller.goBack();
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _setFullscreen(bool value) async {
    if (_isFullscreen == value) return;
    setState(() => _isFullscreen = value);
    if (value) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _toggleFullscreen() {
    unawaited(_setFullscreen(!_isFullscreen));
  }

  void _reload() {
    if (!mounted) return;
    final controller = _controller;
    if (controller == null) {
      _retry();
      return;
    }
    if (_failure != null) {
      setState(() => _failure = null);
    }
    _progress.value = 0;
    unawaited(controller.reload());
  }

  void _retry() {
    if (!mounted || !jwcWebViewSupported) return;
    final controller = _controller;
    if (controller == null) {
      setState(() {
        _failure = null;
        _progress.value = 0;
      });
      unawaited(_boot());
      return;
    }
    setState(() => _failure = null);
    _progress.value = 0;
    unawaited(controller.loadRequest(_currentUri));
  }

  Future<void> _openInBrowser() => _openExternal(_currentUri);

  Future<void> _openExternal(Uri uri) async {
    final ok = await ExternalLinkService().open(uri);
    if (!mounted || ok) return;
    AppToast.show(context, '链接打开失败，请检查是否可用浏览器', error: true);
  }

  Future<void> _sharePage() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: _currentUri.toString(),
          subject: widget.title.isEmpty ? '教务通知原文' : widget.title,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '分享失败，请稍后重试', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final host = _currentUri.host;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        unawaited(_handleBack());
      },
      child: WebViewBrowserShell(
        title: _displayTitle,
        host: host,
        trusted: isTrustedWebHost(host),
        progress: _progress,
        fullscreen: _isFullscreen,
        onReload: _reload,
        onOpenInBrowser: () => unawaited(_openInBrowser()),
        onShare: () => unawaited(_sharePage()),
        onToggleFullscreen: _toggleFullscreen,
        onBack: () => unawaited(_handleBack()),
        child: _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    final failure = _failure;
    final controller = _controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (jwcWebViewSupported)
          SafeArea(
            top: false,
            child: controller == null
                ? const Center(child: CircularProgressIndicator())
                : WebViewWidget(
                    key: const ValueKey<String>('jwc-notice-webview'),
                    controller: controller,
                  ),
          ),
        if (failure != null)
          Positioned.fill(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 44,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        failure,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.tonal(
                            onPressed: _retry,
                            child: const Text('重新加载'),
                          ),
                          OutlinedButton(
                            onPressed: () => unawaited(_openInBrowser()),
                            child: const Text('在浏览器中打开'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
