import 'package:flutter/services.dart';

import 'oauth_link_service.dart';

/// 接收 `likecheng://oauth/account?code=...&state=...` 原生回调。
///
/// 与百度网盘、GitHub 的回调共用 [OAuthLinkService]，只固定账号中心的通道名
/// 与回调路径段。
class AccountOAuthLinkService {
  AccountOAuthLinkService({MethodChannel? channel})
    : _inner = OAuthLinkService(
        channelName: 'njust_schedule/account_oauth',
        provider: 'account',
        channel: channel,
      );

  final OAuthLinkService _inner;

  Stream<Uri> get links => _inner.links;

  Future<void> start() => _inner.start();

  Future<Uri?> consumeInitial() => _inner.consumeInitial();

  void dispose() => _inner.dispose();
}
