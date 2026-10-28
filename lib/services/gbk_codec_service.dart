import 'dart:convert';

import 'package:flutter/services.dart';

/// GBK 解码。
///
/// Dart 只内置 UTF-8，而教务的部分页面（旧版强智）与 IP 归属地接口
/// （`whois.pconline.com.cn`）都返回 GBK。这里走平台原生解码：
/// Android 用 `Charset.forName("GBK")`，iOS 用 GB18030 转码，比在 Dart 里
/// 内嵌两万多条码表轻得多。平台通道不可用（Web / 桌面）时退回 UTF-8 容错。
class GbkCodecService {
  const GbkCodecService._();

  static const _channel = MethodChannel('njust_schedule/text_codec');

  static Future<String> decode(List<int> bytes) async {
    if (bytes.isEmpty) return '';
    try {
      final text = await _channel.invokeMethod<String>(
        'decodeGbk',
        Uint8List.fromList(bytes),
      );
      if (text != null) return text;
    } catch (_) {
      // 通道不可用或平台未实现：降级处理，不阻塞调用方。
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
