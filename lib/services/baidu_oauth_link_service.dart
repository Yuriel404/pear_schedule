import 'dart:async';

import 'package:flutter/services.dart';

import 'oauth_link_service.dart';

/// 接收 `likecheng://oauth/baidu?...` 原生回调。
///
/// 与 GitHub Releases 那份共用 [OAuthLinkService]，这里只固定通道名与回调
/// 路径段，保留既有类名与构造参数，调用方与单测不必改动。
///
/// 原生层在 App 未打开时也会先把 URI 暂存住；备份页启动后再主动取走，
/// 因此不要求 OAuth 回到前台时用户恰好停留在备份页。
class BaiduOAuthLinkService {
  BaiduOAuthLinkService({MethodChannel? channel})
    : _inner = OAuthLinkService(
        channelName: 'njust_schedule/baidu_oauth',
        provider: 'baidu',
        channel: channel,
      );

  final OAuthLinkService _inner;

  Stream<Uri> get links => _inner.links;

  Future<void> start() => _inner.start();

  Future<Uri?> consumeInitial() => _inner.consumeInitial();

  void dispose() => _inner.dispose();
}
