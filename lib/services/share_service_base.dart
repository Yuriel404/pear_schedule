/// 分享服务的公共定义：地址与错误类型。
///
/// 单独放一个文件，避免「客户端 → 业务服务」的循环依赖。
library;

/// 分享服务的接口地址。
///
/// 正式构建默认使用 `https://share.njust.store`，无需额外构建参数；
/// 本地联调仍可用 `--dart-define=SHARE_SERVICE_URL=http://10.0.2.2:8080` 覆盖。
class ShareServiceEndpoints {
  const ShareServiceEndpoints._();

  static const String baseUrl = String.fromEnvironment(
    'SHARE_SERVICE_URL',
    defaultValue: 'https://share.njust.store',
  );

  static bool get isConfigured => baseUrl.trim().isNotEmpty;
}

/// 分享服务返回的错误。消息直接来自服务端，已面向用户。
class ShareCodeException implements Exception {
  const ShareCodeException(this.message, {this.code = ''});

  final String message;
  final String code;

  @override
  String toString() => message;
}
