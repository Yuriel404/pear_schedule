import 'dart:async';

import 'package:flutter/services.dart';

import 'oauth_link_service.dart';

/// 接收 `likecheng://oauth/github?code=...&state=...` 原生回调。
///
/// 与百度网盘那份共用 [OAuthLinkService]，这里只固定通道名与回调路径段，
/// 保留既有类名与构造参数，调用方与单测不必改动。
class GitHubOAuthLinkService {
  GitHubOAuthLinkService({MethodChannel? channel})
    : _inner = OAuthLinkService(
        channelName: 'njust_schedule/github_oauth',
        provider: 'github',
        channel: channel,
      );

  final OAuthLinkService _inner;

  Stream<Uri> get links => _inner.links;

  Future<void> start() => _inner.start();

  Future<Uri?> consumeInitial() => _inner.consumeInitial();

  void dispose() => _inner.dispose();
}
