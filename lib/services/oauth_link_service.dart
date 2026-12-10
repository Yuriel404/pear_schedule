import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 接收 `likecheng://oauth/<provider>` 原生回调的共用实现。
///
/// 启用第三方备份（百度网盘、GitHub Releases）时各需要一个：原生层在 App
/// 未打开时也会先把 URI 暂存住，页面启动后再主动取走，因此不要求 OAuth 回到
/// 前台时用户恰好停在备份页。
///
/// 各 provider 之间只差三件事：MethodChannel 名、回调路径段（`/baidu`、
/// `/github`）与诊断日志前缀。这里把三者参数化，百度网盘与 GitHub Releases
/// 各留一个薄封装，只为保留既有类名——调用方与单测因此不必随本实现改动。
class OAuthLinkService {
  OAuthLinkService({
    required String channelName,
    required String provider,
    MethodChannel? channel,
  }) : _provider = provider,
       _channel = channel ?? MethodChannel(channelName);

  /// 回调路径段，同时也是日志前缀（`/baidu` → `[baidu-oauth]`）。
  final String _provider;
  final MethodChannel _channel;
  final StreamController<Uri> _links = StreamController<Uri>.broadcast();
  bool _started = false;

  /// 原生层转交过来的回调 URI。
  Stream<Uri> get links => _links.stream;

  /// 开始监听原生层的 `available` 通知。
  ///
  /// 重复调用无副作用；Web 端没有原生层，直接返回。
  Future<void> start() async {
    if (_started || kIsWeb) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') {
        await consumeInitial();
      }
    });
  }

  /// 取走原生层暂存的回调 URI；没有暂存、格式不符或平台不支持时返回 null。
  Future<Uri?> consumeInitial() async {
    if (kIsWeb) return null;
    try {
      final raw = await _channel.invokeMethod<String>('takeInitial');
      final uri = raw == null ? null : Uri.tryParse(raw);
      if (uri != null &&
          uri.scheme.toLowerCase() == 'likecheng' &&
          uri.host.toLowerCase() == 'oauth' &&
          uri.path == '/$_provider') {
        _links.add(uri);
        return uri;
      }
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('[$_provider-oauth] ${error.code}: ${error.message}');
    }
    return null;
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_links.close());
  }
}
