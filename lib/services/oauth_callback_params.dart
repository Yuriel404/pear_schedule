/// 授权回调地址上带回的参数。
class OAuthCallbackParams {
  const OAuthCallbackParams({this.code = '', this.state = '', this.error = ''});

  final String code;
  final String state;

  /// 用户在用户中心取消授权时带回的错误码，正常授权为空串。
  final String error;

  /// 是否可以拿去换票：既要有 code 与 state，也不能带错误。
  bool get canExchange => error.isEmpty && code.isNotEmpty && state.isNotEmpty;

  @override
  String toString() =>
      'OAuthCallbackParams(code=${code.isEmpty ? '空' : '有'}, '
      'state=${state.isEmpty ? '空' : '有'}, error=$error)';
}

/// 从查询参数里取出回调参数；没有 `code` 也没有 `error` 时返回 null。
///
/// 纯函数，不碰浏览器状态，便于直接单测。
OAuthCallbackParams? parseOAuthCallback(Map<String, String> query) {
  final code = (query['code'] ?? '').trim();
  final state = (query['state'] ?? '').trim();
  final error = (query['error'] ?? '').trim();
  if (code.isEmpty && error.isEmpty) return null;
  return OAuthCallbackParams(code: code, state: state, error: error);
}

/// 授权码与状态属于一次性凭据，换完票必须从地址栏抹掉。
///
/// 留在地址栏会带来三个问题：刷新页面重复兑换、授权码进入浏览历史、用户
/// 把带 code 的链接复制出去。这里只保留与授权无关的参数。
Uri cleanCallbackUrl(Uri base) {
  const consumed = <String>{
    'code',
    'state',
    'error',
    'error_description',
    'session_state',
  };
  final remaining = <String, String>{};
  base.queryParameters.forEach((key, value) {
    if (!consumed.contains(key)) remaining[key] = value;
  });
  // 逐项重建而不是 `replace(queryParameters: 空表)`：后者会留下一个孤立的
  // `?`，把干净的首页地址变成 `https://course.njust.store/?`。
  return Uri(
    scheme: base.scheme,
    userInfo: base.userInfo,
    host: base.host,
    port: base.hasPort ? base.port : null,
    path: base.path,
    queryParameters: remaining.isEmpty ? null : remaining,
  );
}
