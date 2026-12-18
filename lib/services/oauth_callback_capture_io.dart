import 'oauth_callback_params.dart';

/// 原生端没有地址栏，授权结果由系统通过自定义 scheme 回投，走独立的回调通道。
///
/// 该通道由 `AccountOAuthLinkService` 在应用启动后异步接收，这里返回 null，
/// 表示没有可同步取走的地址栏回调参数。
OAuthCallbackParams? takeOAuthCallbackParams() => null;
