import 'package:web/web.dart' as web;

import 'oauth_callback_params.dart';

/// 从地址栏取授权回调参数，并立即把 `code` 与 `state` 抹掉。
///
/// 清理放在读取之后、换票之前：换票是异步的，若等它完成再清理，用户中途刷新
/// 会带着旧 code 重新加载，兑换必然失败且会留下一条误导性的错误。
OAuthCallbackParams? takeOAuthCallbackParams() {
  final base = Uri.base;
  final params = parseOAuthCallback(base.queryParameters);
  if (params == null) return null;

  final cleaned = cleanCallbackUrl(base);
  web.window.history.replaceState(null, '', cleaned.toString());
  return params;
}
