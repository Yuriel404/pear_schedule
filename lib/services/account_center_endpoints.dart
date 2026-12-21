import 'package:flutter/foundation.dart';

/// 账号中心相关的外部地址，集中一处，避免散落在界面里。
///
/// 回调地址必须与 Casdoor 后台「梨课程」应用（Client ID 见 controller）的 Redirect URLs 完全一致：多一个
/// 尾斜杠、少一个路径段都会被拒。
class AccountCenterEndpoints {
  const AccountCenterEndpoints._();

  /// 用户中心（Casdoor 实例）。
  static const String issuer = 'https://auth2.njust.store';

  /// 用户中心账号页入口，供「前往账号中心」外链使用。
  ///
  /// Casdoor 未登录访问 `/account` 会固定跳到 `/login`（built-in 组织的登录页），
  /// 而学号账号都在 `njust-group`，直接打开会落到错误组织。改走组织登录页
  /// `/login/njust-group`，并用 `from=/account` 让 Casdoor 登录成功后跳回账号页；
  /// 已有 Casdoor 会话时也会经同一入口直接落到 `/account`。
  static const String accountPage =
      'https://auth2.njust.store/login/njust-group?from=%2Faccount';

  /// 学籍认证服务。
  static const String verifyBaseUrl = 'https://verify.njust.store';

  /// Web 端回调地址。
  ///
  /// 固定用根路径：站点托管在对象存储加 CDN 上，没有配置 SPA 的 404 回退，
  /// 访问 `/callback` 这类子路径会直接拿到静态存储的 404，而不是 `index.html`。
  /// 根路径必定命中首页，应用启动时从查询串里取 `code` 与 `state` 即可。
  static const String webRedirectUri = 'https://course.njust.store/';

  /// 原生客户端回调地址。
  ///
  /// 沿用应用已有的 `likecheng://oauth/<provider>` 约定（现有 `/github`、
  /// `/baidu` 两路，见 Android `MainActivity.routeOAuthUri` 与 iOS
  /// `AppDelegate`），账号中心取 `/account`。原生层把回调转交给 Dart 的
  /// `njust_schedule/account_oauth` 通道，由 `AccountOAuthLinkService` 接收。
  static const String nativeRedirectUri = 'likecheng://oauth/account';

  /// 当前平台应使用的回调地址。
  static Uri get redirectUri =>
      Uri.parse(kIsWeb ? webRedirectUri : nativeRedirectUri);
}
