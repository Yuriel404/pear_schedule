import 'package:flutter/widgets.dart';

/// 取页面失败。消息可直接展示给用户。
class MentorFetchException implements Exception {
  const MentorFetchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Web 端的占位实现：浏览器里没有网页视图，两条路都走不通。
///
/// 校内站点不带 CORS 头，网页端用 `http` 直接取会被浏览器拦掉；而网页视图插件
/// 也没有 Web 实现。所以 [isSupported] 恒为 false，页面据此隐藏「在应用内查看」
/// 并提示打开官方页面。
class MentorWebBridge {
  MentorWebBridge._();

  static final MentorWebBridge instance = MentorWebBridge._();

  static bool get isSupported => false;

  Future<String> fetchHtml(
    String url, {
    required List<String> readyMarkers,
  }) {
    return Future<String>.error(
      const MentorFetchException('网页端不支持应用内加载，请用浏览器打开'),
    );
  }

  void attachHost() {}

  void detachHost() {}

  bool get isIdle => true;
}

/// Web 端的宿主：不渲染任何网页视图，原样透传子树。
class MentorWebBridgeHost extends StatelessWidget {
  const MentorWebBridgeHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
