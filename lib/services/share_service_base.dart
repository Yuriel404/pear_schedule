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

  /// 是否在分享服务 API 请求中携带账号中心 Bearer 令牌。
  ///
  /// 当前版本先关闭 OAuth，默认不读取/刷新令牌；服务端修复并开启
  /// USER_CENTER_REQUIRED 后，用 --dart-define=SHARE_AUTH_ENABLED=true 重新构建。
  static bool authEnabled = const bool.fromEnvironment(
    'SHARE_AUTH_ENABLED',
    defaultValue: false,
  );

  /// 账号中心 access_token 提供者；仅用于分享服务 API，不用于 S3 预签名请求。
  /// 由 AccountCenterController 在应用启动时注册。
  static Future<String?> Function()? accessTokenProvider;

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
