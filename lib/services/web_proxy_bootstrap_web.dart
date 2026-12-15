import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/browser_client.dart';

import 'managed_http_client.dart';

import 'web_proxy_config.dart';
import 'web_network_options.dart';

Future<void> ensureWebProxyReady() async {
  // 临时跳过代理配置读取及 /__proxy__/session 初始化。
  if (!useWebProxy) return;
  final client = ManagedHttpClient(
    BrowserClient()..withCredentials = true,
    lane: 'webControl',
    label: 'Web 代理初始化',
  );
  try {
    final proxyConfig = await getWebProxyConfig();
    final response = await client.post(
      proxyConfig.sessionUri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(const {'reset': false}),
    );
    if (response.statusCode != 200) {
      debugPrint('[web-proxy] Web proxy bootstrap failed: ${response.statusCode}');
    }
  } catch (error) {
    debugPrint('[web-proxy] Web proxy bootstrap failed: $error');
  } finally {
    client.close();
  }
}
