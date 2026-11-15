import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 接收 `likecheng://oauth/baidu?...` 原生回调。
///
/// 原生层在 App 未打开时也会先把 URI 暂存住；备份页启动后再主动取走，
/// 因此不要求 OAuth 回到前台时用户恰好停留在备份页。
class BaiduOAuthLinkService {
  BaiduOAuthLinkService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('njust_schedule/baidu_oauth');

  final MethodChannel _channel;
  final StreamController<Uri> _links = StreamController<Uri>.broadcast();
  bool _started = false;

  Stream<Uri> get links => _links.stream;

  Future<void> start() async {
    if (_started || kIsWeb) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') {
        await consumeInitial();
      }
    });
  }

  Future<Uri?> consumeInitial() async {
    if (kIsWeb) return null;
    try {
      final raw = await _channel.invokeMethod<String>('takeInitial');
      final uri = raw == null ? null : Uri.tryParse(raw);
      if (uri != null &&
          uri.scheme.toLowerCase() == 'likecheng' &&
          uri.host.toLowerCase() == 'oauth' &&
          uri.path == '/baidu') {
        _links.add(uri);
        return uri;
      }
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('[baidu-oauth] ${error.code}: ${error.message}');
    }
    return null;
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_links.close());
  }
}
