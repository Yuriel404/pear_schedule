import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/app_user_agent.dart';

/// 取页面失败。消息可直接展示给用户。
class MentorFetchException implements Exception {
  const MentorFetchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 用隐藏的网页视图取校内受防护页面的 DOM。
///
/// ## 为什么需要网页视图
///
/// `gsmis.njust.edu.cn` 整站在瑞数动态防护后面：首次请求返回 412，正文是一段
/// 每次都不一样的混淆 JS 虚拟机，执行后才会下发真正的页面。这段脚本依赖
/// `document`、`navigator`、`screen` 等浏览器对象并会做指纹校验，Dart 侧无法
/// 自行计算，纯 HTTP 客户端也拿不到内容。真实浏览器内核通过挑战后，Cookie 就
/// 留在自己的会话里，后续同站请求可以直接拿到页面。
///
/// ## 为什么用 1 个常驻视图
///
/// 挑战通过后串只会付一次代价（实测首次约 1 到 2 秒），所以整个进程共用一个
/// 视图排队取数：列表页与详情页来回切换不会再触发挑战。空闲 90 秒后释放，
/// 不在用户不用这个功能时占着 Chromium 的内存。
///
/// ## 支持的平台
///
/// 安卓、iOS、macOS。桌面端（Windows、Linux）没有官方网页视图实现，
/// [isSupported] 返回 false，页面据此改为打开系统浏览器。
class MentorWebBridge {
  MentorWebBridge._();

  static final MentorWebBridge instance = MentorWebBridge._();

  /// 当前平台能否在应用内渲染网页。
  static bool get isSupported {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  /// 一次取数的最长等待时间。挑战与二次加载实测 1 到 2 秒，留足余量。
  static const Duration _timeout = Duration(seconds: 15);

  /// 空闲多久后释放网页视图。
  static const Duration _idleTimeout = Duration(seconds: 90);

  final Queue<_FetchRequest> _queue = Queue<_FetchRequest>();
  _FetchRequest? _active;
  Timer? _idleTimer;

  /// 队列变化通知；宿主组件据此决定要不要开始下一次加载。
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 宿主是否已挂载。没挂载时直接失败，避免请求永远挂着。
  bool _hostAttached = false;

  /// 取一个页面的完整 HTML。
  ///
  /// [readyMarkers] 是「内容真的到了」的判定依据：HTML 里出现任意一个片段就
  /// 认为加载完成。它们只是页面结构里的稳定字符串，不是业务数据。全部等不到时
  /// 会把最后拿到的 HTML 交出去（挑战页很短，由解析层给出可读的错误）。
  Future<String> fetchHtml(
    String url, {
    required List<String> readyMarkers,
  }) {
    if (!isSupported) {
      return Future<String>.error(
        const MentorFetchException('当前平台不支持应用内加载，请用浏览器打开'),
      );
    }
    if (!_hostAttached) {
      return Future<String>.error(
        const MentorFetchException('网页视图尚未就绪，请退出页面后重试'),
      );
    }

    final request = _FetchRequest(url: url, readyMarkers: readyMarkers);
    _queue.add(request);
    revision.value++;
    return request.completer.future.timeout(
      _timeout,
      onTimeout: () {
        _abandon(request);
        throw const MentorFetchException('加载超时，请稍后重试');
      },
    );
  }

  void attachHost() {
    _hostAttached = true;
    _idleTimer?.cancel();
  }

  void detachHost() {
    _hostAttached = false;
    _active = null;
    while (_queue.isNotEmpty) {
      _queue.removeFirst().fail('页面已关闭');
    }
  }

  /// 宿主取下一个任务；已有任务在跑时返回 null。
  _FetchRequest? _takeNext() {
    if (_active != null) return null;
    if (_queue.isEmpty) {
      _scheduleIdle();
      return null;
    }
    _active = _queue.removeFirst();
    _idleTimer?.cancel();
    return _active;
  }

  /// 超时放弃：必须把在途任务摘掉，否则 [_takeNext] 会一直被它挡住，
  /// 后面的请求只能一个个等到超时。
  void _abandon(_FetchRequest request) {
    if (identical(_active, request)) {
      _active = null;
      revision.value++;
    }
    request.abandon();
  }

  /// 当前任务完成。
  void _complete(_FetchRequest request, String html) {
    if (identical(_active, request)) _active = null;
    request.succeed(html);
    revision.value++;
  }

  void _fail(_FetchRequest request, String message) {
    if (identical(_active, request)) _active = null;
    request.fail(message);
    revision.value++;
  }

  void _scheduleIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleTimeout, () {
      if (_active == null && _queue.isEmpty) revision.value++;
    });
  }

  /// 空闲计时器是否已到期，宿主据此释放网页视图。
  bool get isIdle => _active == null && _queue.isEmpty;
}

/// 挂在应用根部的宿主：负责创建隐藏的网页视图并执行取数。
///
/// 它是一个普通组件，放在 `MaterialApp.builder` 里即可；没有取数任务时不渲染
/// 任何网页视图，因此不产生额外内存。
class MentorWebBridgeHost extends StatefulWidget {
  const MentorWebBridgeHost({super.key, required this.child});

  final Widget child;

  @override
  State<MentorWebBridgeHost> createState() => _MentorWebBridgeHostState();
}

class _MentorWebBridgeHostState extends State<MentorWebBridgeHost> {
  final MentorWebBridge _bridge = MentorWebBridge.instance;

  WebViewController? _controller;
  _FetchRequest? _job;

  @override
  void initState() {
    super.initState();
    _bridge.attachHost();
    _bridge.revision.addListener(_onBridgeChanged);
  }

  @override
  void dispose() {
    _bridge.revision.removeListener(_onBridgeChanged);
    _bridge.detachHost();
    super.dispose();
  }

  void _onBridgeChanged() {
    if (!mounted) return;
    if (_bridge.isIdle && _job == null) {
      // 空闲：释放网页视图，把内存还给系统。
      if (_controller != null) {
        setState(() => _controller = null);
      }
      return;
    }
    _startNext();
  }

  Future<void> _startNext() async {
    if (_job != null) return;
    final job = _bridge._takeNext();
    if (job == null) return;

    if (!MentorWebBridge.isSupported) {
      _bridge._fail(job, '当前平台不支持应用内加载，请用浏览器打开');
      return;
    }

    setState(() => _job = job);
    final controller = _controller ??= _createController();
    try {
      await controller.loadRequest(Uri.parse(job.url));
    } catch (_) {
      _finish(job, error: '页面加载失败');
    }
  }

  WebViewController _createController() {
    final controller = WebViewController();
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // 用桌面 Chrome 的 UA：网页视图默认带的 `; wv` 标识会被部分防护策略识别。
      ..setUserAgent(AppUserAgent.desktop)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            final current = _job;
            if (current != null) unawaited(_probe(current));
          },
          onWebResourceError: (error) {
            final current = _job;
            if (current == null || error.isForMainFrame == false) return;
            _finish(current, error: '页面加载失败：${error.description}');
          },
        ),
      );
    return controller;
  }

  /// 轮询页面内容，直到出现 [readyMarkers] 之一。
  ///
  /// 挑战页本身也会触发 `onPageFinished`，所以不能只看一次：挑战通过后页面会
  /// 重新导航，真正的表格才会出现。
  Future<void> _probe(_FetchRequest job) async {
    final controller = _controller;
    if (controller == null) return;

    String? lastHtml;
    for (var attempt = 0; attempt < 24; attempt++) {
      if (!mounted || !identical(_job, job) || job.isSettled) return;
      await Future<void>.delayed(Duration(milliseconds: 300 + attempt * 100));

      String html;
      try {
        html = _decodeResult(
          await controller.runJavaScriptReturningResult(
            'document.documentElement.outerHTML',
          ),
        );
      } catch (_) {
        continue;
      }
      if (html.isEmpty) continue;
      lastHtml = html;
      if (job.isSettled) return;

      if (job.readyMarkers.any(html.contains)) {
        _finish(job, html: html);
        return;
      }
    }

    // 等不到标记：内容足够大就把 DOM 交出去，由解析层判断结构，
    // 这样页面改版时还能报「没有解析到导师」，而不是笼统的超时。
    if (lastHtml != null && lastHtml.length > 5000) {
      _finish(job, html: lastHtml);
      return;
    }
    _finish(job, error: '加载超时，请稍后重试');
  }

  void _finish(_FetchRequest job, {String? html, String? error}) {
    if (!mounted) return;
    if (html != null) {
      _bridge._complete(job, html);
    } else {
      _bridge._fail(job, error ?? '加载失败');
    }
    setState(() => _job = null);
    // 队列里可能还有任务，接着跑。
    unawaited(_startNext());
  }

  /// 安卓的 `runJavaScriptReturningResult` 会把字符串结果再 JSON 编码一次，
  /// 需要解掉外层引号与转义；iOS 直接返回原字符串。
  static String _decodeResult(Object? result) {
    if (result is! String) return '$result';
    final trimmed = result.trim();
    if (trimmed.length >= 2 &&
        trimmed.startsWith('"') &&
        trimmed.endsWith('"')) {
      try {
        return jsonDecode(trimmed) as String;
      } catch (_) {
        return trimmed.substring(1, trimmed.length - 1);
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_job != null && _controller != null)
          // 放在可视区域之外：只为让网页视图挂载并执行脚本，用户看不到。
          Positioned(
            left: -1000,
            top: -1000,
            width: 360,
            height: 640,
            child: IgnorePointer(
              child: WebViewWidget(controller: _controller!),
            ),
          ),
      ],
    );
  }
}

/// 一次取数请求。完成状态由桥管理，页面只等待 Future。
class _FetchRequest {
  _FetchRequest({required this.url, required this.readyMarkers});

  final String url;
  final List<String> readyMarkers;
  final Completer<String> completer = Completer<String>();

  bool get isSettled => completer.isCompleted;

  void succeed(String html) {
    if (completer.isCompleted) return;
    completer.complete(html);
  }

  void fail(String message) {
    if (completer.isCompleted) return;
    completer.completeError(MentorFetchException(message));
  }

  /// 超时后调用：标记已结束，避免宿主后续回调重复完成。
  void abandon() {
    if (completer.isCompleted) return;
    completer.completeError(const MentorFetchException('加载超时，请稍后重试'));
  }
}
