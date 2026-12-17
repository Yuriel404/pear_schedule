import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/app_colors.dart';
import '../services/external_link_service.dart';
import '../services/trusted_web_host.dart';
import '../widgets/app_toast.dart';
import '../widgets/webview_browser_shell.dart';

/// 科学计算器：用内嵌网页视图打开 fx-991CN X 网页版。
///
/// 页面在远端运行，App 只负责容器：不打包 WASM 与 ROM，安装包体积不变。
/// 代价是首次打开必须联网，断网时停在重试界面。
///
/// `embed=1` 是与网页端约定的嵌入模式：隐藏返回首页与页脚、默认大按键外观、
/// 锁定页面缩放、按安全区留白（见 fx991cnx-web 的 frontend/view.js）。
///
/// 容器外壳（[WebViewBrowserShell]）提供当前主机小字与可信提示：计算器本体与它
/// 打开的站外链接都留在应用内浏览；地址不属于 `njust.store` / `*.njust.edu.cn`
/// / `202.119.0.0/16` 时，内容上方会常驻警告条幅，提醒用户不要填写个人信息。
///
/// 上游按 GPL-3.0 发布。这里只以 URL 打开页面，安装包内不分发上游代码、WASM
/// 或 ROM，因此不构成对安装包整体的传染；若要改为内置资源，需要重新评估。
/// 计算器自己的固定布局嵌入页禁止 WebView 缩放，其余网页保持可缩放。
bool calculatorAllowsZoom(Uri uri) {
  final embedded =
      uri.host == 'calc-cnx.njust.store' &&
      (uri.path == '/app' || uri.path.startsWith('/app/'));
  return !embedded;
}

class CalculatorPage extends StatefulWidget {
  const CalculatorPage({super.key});

  /// 计算器线上地址。
  static const String calculatorUrl = 'https://calc-cnx.njust.store/app/';

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  WebViewController? _controller;
  final ValueNotifier<int> _progress = ValueNotifier<int>(0);
  String? _failure;
  late Uri _currentUri;
  bool _isFullscreen = false;

  Uri get _entryUri => Uri.parse(
    CalculatorPage.calculatorUrl,
  ).replace(queryParameters: {'embed': '1'});

  @override
  void initState() {
    super.initState();
    _currentUri = _entryUri;
    if (calculatorWebViewSupported) {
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
    if (!calculatorWebViewSupported) return;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // 与网页底色一致，避免首帧白闪。
      ..setBackgroundColor(const Color(0xFFE9E6DF))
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
            // 子资源失败不影响页面本身，交给网页里的提示。
            if (error.isForMainFrame != true) return;
            _progress.value = 100;
            setState(() => _failure = '页面没能加载，检查网络后重试');
          },
        ),
      );
    if (!mounted) return;
    setState(() => _controller = controller);
    await controller.enableZoom(false);
    await controller.loadRequest(_entryUri);
  }

  /// 只有计算器自己的固定布局嵌入页禁止缩放；跳转到站外链接后恢复缩放。
  Future<void> _applyZoomPolicy(Uri uri) async {
    final controller = _controller;
    if (controller == null) return;
    await controller.enableZoom(calculatorAllowsZoom(uri));
  }

  void _handlePageStarted(String url) {
    if (!mounted) return;
    final uri = Uri.tryParse(url);
    if (uri != null) {
      unawaited(_applyZoomPolicy(uri));
    }
    // 进度只用 ValueNotifier 驱动顶部细条，不触发整页重建，WebView 保持稳定。
    _progress.value = 0;
    _updateCurrentUri(url);
    if (_failure != null) {
      setState(() => _failure = null);
    }
  }

  void _handlePageFinished(String url) {
    if (!mounted) return;
    _progress.value = 100;
    _updateCurrentUri(url);
  }

  void _handleUrlChange(UrlChange change) {
    if (!mounted) return;
    _updateCurrentUri(change.url);
  }

  void _updateCurrentUri(String? url) {
    if (url == null) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return;
    // 同一主机内只更新当前地址（分享/浏览器打开用最新 URL），不必重建页面；
    // 主机变了才 setState，刷新顶部的 host 小字与可信警告。
    if (_currentUri.host == uri.host) {
      _currentUri = uri;
      return;
    }
    if (!mounted) return;
    setState(() => _currentUri = uri);
  }

  /// http(s) 页留在 WebView 内，是否可信由顶部提示与警告条幅负责；其它协议
  /// （mailto / tel / javascript 等）直接拦掉，不把未知 scheme 交给系统拉起。
  NavigationDecision _handleNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http' || scheme == 'https') {
      return NavigationDecision.navigate;
    }
    return NavigationDecision.prevent;
  }

  /// 顶部返回键与系统返回键共用：全屏优先退出，其次回退网页历史，最后退出页面。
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
    if (!mounted || !calculatorWebViewSupported) return;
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

  Future<void> _openInBrowser() async {
    final ok = await ExternalLinkService().open(_currentUri);
    if (!mounted || ok) return;
    AppToast.show(context, '链接打开失败，请检查是否可用浏览器', error: true);
  }

  Future<void> _sharePage() async {
    try {
      await SharePlus.instance.share(
        ShareParams(text: _currentUri.toString(), subject: '计算器'),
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
        title: '计算器',
        host: host,
        trusted: isTrustedWebHost(host),
        progress: _progress,
        fullscreen: _isFullscreen,
        onReload: _reload,
        onOpenInBrowser: () => unawaited(_openInBrowser()),
        onShare: () => unawaited(_sharePage()),
        onToggleFullscreen: _toggleFullscreen,
        onBack: () => unawaited(_handleBack()),
        child: _buildContent(context),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final failure = _failure;
    final controller = _controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (calculatorWebViewSupported)
          // 安全区由网页按 env() 自己留，这里只挡住系统导航栏。
          // WebViewWidget 固定在这个位置与 key 上：警告条幅、加载失败遮罩与
          // 全屏切换都只改上层外壳，不重建底层 WebView。
          SafeArea(
            top: false,
            child: controller == null
                ? const ColoredBox(
                    color: Color(0xFFE9E6DF),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : WebViewWidget(
                    key: const ValueKey<String>('calculator-webview'),
                    controller: controller,
                  ),
          ),
        if (failure != null)
          Positioned.fill(
            child: ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: _RetryView(reason: failure, onRetry: _retry),
            ),
          ),
      ],
    );
  }
}

/// 加载失败时的重试界面。
class _RetryView extends StatelessWidget {
  const _RetryView({required this.reason, required this.onRetry});

  final String reason;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.calculate_outlined,
            size: 44,
            color: AppColors.textSecondary(context),
          ),
          const SizedBox(height: 16),
          Text(
            reason,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 20),
          FilledButton.tonal(onPressed: onRetry, child: const Text('重新加载')),
        ],
      ),
    );
    // 放大字号或小屏横屏时说明文字会超过一屏，留出滚动而不是报溢出。
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: content),
        ),
      ),
    );
  }
}

/// 是否当前平台能用内嵌网页视图跑这个计算器。
///
/// 只覆盖 Android 与 iOS：官方 `webview_flutter` 没有 Windows 与 Linux 实现，
/// macOS 的沙箱还要单独的出网授权，这里不引入那套分支。
bool get calculatorWebViewSupported {
  if (kIsWeb) return false;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };
}
