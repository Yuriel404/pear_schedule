import 'oauth_callback_params.dart';

/// 原生端没有地址栏，授权结果由系统通过自定义 scheme 回投，走独立的回调通道。
///
/// 该通道尚未接入，先返回 null：调用方据此跳过回调处理，不影响其他功能。
OAuthCallbackParams? takeOAuthCallbackParams() => null;
