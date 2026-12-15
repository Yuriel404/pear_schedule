import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/app_colors.dart';
import '../services/external_link_service.dart';

/// 科学计算器：用内嵌网页视图打开 fx-991CN X 网页版。
///
/// 页面在远端运行，App 只负责容器：不打包 WASM 与 ROM，安装包体积不变。
/// 代价是首次打开必须联网，断网时停在重试界面。
///
/// `embed=1` 是与网页端约定的嵌入模式：隐藏返回首页与页脚、默认大按键外观、
/// 锁定页面缩放、按安全区留白（见 fx991cnx-web 的 frontend/view.js）。
///
/// 上游按 GPL-3.0 发布。这里只以 URL 打开页面，安装包内不分发上游代码、WASM
/// 或 ROM，因此不构成对安装包整体的传染；若要改为内置资源，需要重新评估。
class CalculatorPage extends StatefulWidget {
  const CalculatorPage({super.key});

  /// 计算器线上地址。
  static const String calculatorUrl = 'https://calculator.weo.asia/app/';

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  WebViewController? _controller;
  int _progress = 0;
  String? _failure;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  Uri get _entryUri =>
      Uri.parse(CalculatorPage.calculatorUrl).replace(
    queryParameters: {'embed': '1'},
  );

  Future<void> _boot() async {
    if (!calculatorWebViewSupported) {
      // 同步分支：initState 阶段直接赋值，不走 setState。
      _failure = '当前平台不支持内嵌网页视图';
      return;
    }
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // 与网页底色一致，避免首帧白闪。
      ..setBackgroundColor(const Color(0xFFE9E6DF))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (!mounted) return;
            setState(() => _progress = value);
          },
          onNavigationRequest: _handleNavigation,
          onWebResourceError: (error) {
            if (!mounted) return;
            // 子资源失败不影响页面本身，交给网页里的提示。
            if (error.isForMainFrame != true) return;
            setState(() => _failure = '页面没能加载，检查网络后重试');
          },
        ),
      )
      ..loadRequest(_entryUri);
    if (!mounted) return;
    setState(() => _controller = controller);
  }

  /// 站外链接（官方说明书、操作视频）交给系统浏览器，不离开计算器。
  NavigationDecision _handleNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.host.endsWith('weo.asia')) return NavigationDecision.navigate;
    unawaited(ExternalLinkService().open(uri));
    return NavigationDecision.prevent;
  }

  void _retry() {
    setState(() {
      _failure = null;
      _progress = 0;
    });
    final controller = _controller;
    if (controller == null) {
      unawaited(_boot());
      return;
    }
    unawaited(controller.loadRequest(_entryUri));
  }

  @override
  Widget build(BuildContext context) {
    final failure = _failure;
    return Scaffold(
      appBar: AppBar(
        title: const Text('计算器'),
        actions: [
          if (failure == null)
            IconButton(
              onPressed: () => unawaited(_controller?.reload()),
              tooltip: '重新加载',
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: failure == null
          ? _buildWebView()
          : _RetryView(reason: failure, onRetry: _retry),
    );
  }

  Widget _buildWebView() {
    final controller = _controller;
    return Stack(
      children: [
        if (controller != null)
          // 安全区由网页按 env() 自己留，这里只挡住系统导航栏。
          SafeArea(top: false, child: WebViewWidget(controller: controller))
        else
          const Center(child: CircularProgressIndicator()),
        if (_progress < 100)
          const Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(minHeight: 2),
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
