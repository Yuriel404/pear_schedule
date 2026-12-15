import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'diagnostic_http_client.dart';

class WebProxyConfig {
  const WebProxyConfig({
    required this.useCustomProxy,
    required this.proxyBaseUrl,
  });

  final bool useCustomProxy;
  final String proxyBaseUrl;

  Uri get sessionUri => _resolve('/__proxy__/session');
  Uri get requestUri => _resolve('/__proxy__/request');

  Uri _resolve(String path) {
    if (!useCustomProxy || proxyBaseUrl.isEmpty) {
      return Uri.parse(path);
    }
    final normalizedBase = proxyBaseUrl.endsWith('/')
        ? proxyBaseUrl
        : '$proxyBaseUrl/';
    return Uri.parse(
      normalizedBase,
    ).resolve(path.startsWith('/') ? path.substring(1) : path);
  }
}

WebProxyConfig? _cachedConfig;
const _fallbackConfig = WebProxyConfig(useCustomProxy: false, proxyBaseUrl: '');
const _runtimeConfigCandidatePaths = [
  'assets/assets/runtime_config.json',
  'assets/runtime_config.json',
];

Future<WebProxyConfig> getWebProxyConfig() async {
  final cached = _cachedConfig;
  if (cached != null) {
    return cached;
  }

  if (!kIsWeb) {
    _cachedConfig = _fallbackConfig;
    return _fallbackConfig;
  }

  final cacheBust = DateTime.now().millisecondsSinceEpoch;
  for (final path in _runtimeConfigCandidatePaths) {
    final resolvedUri = Uri.base.resolve('$path?_=$cacheBust');
    final client = DiagnosticHttpClient(label: '网页代理配置');
    try {
      final response = await client.get(resolvedUri);
      if (response.statusCode != 200) {
        debugPrint(
          '[web-proxy] Web proxy config not found: '
          '$resolvedUri (${response.statusCode})',
        );
        continue;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final proxyBaseUrl = data['proxyBaseUrl']?.toString().trim() ?? '';
      final config = WebProxyConfig(
        useCustomProxy:
            proxyBaseUrl.isNotEmpty && data['useCustomProxy'] != false,
        proxyBaseUrl: proxyBaseUrl,
      );
      debugPrint(
        '[web-proxy] Web proxy config loaded from '
        '$resolvedUri, useCustomProxy=${config.useCustomProxy}',
      );
      _cachedConfig = config;
      return config;
    } catch (error) {
      debugPrint(
        '[web-proxy] Web proxy config load failed from $resolvedUri: $error',
      );
    } finally {
      client.close();
    }
  }

  debugPrint('[web-proxy] Web proxy config fallback to built-in proxy path');
  _cachedConfig = _fallbackConfig;
  return _fallbackConfig;
}
