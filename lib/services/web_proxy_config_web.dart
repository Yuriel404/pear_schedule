import 'dart:convert';

import 'package:http/browser_client.dart';

import 'managed_http_client.dart';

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
const _runtimeConfigCandidatePaths = [
  'assets/assets/runtime_config.json',
  'assets/runtime_config.json',
];

Future<WebProxyConfig> getWebProxyConfig() async {
  final cached = _cachedConfig;
  if (cached != null) {
    return cached;
  }

  final client = ManagedHttpClient(
    BrowserClient()..withCredentials = true,
    lane: 'webControl',
    label: 'Web 代理配置',
  );
  try {
    final cacheBust = DateTime.now().millisecondsSinceEpoch;
    for (final path in _runtimeConfigCandidatePaths) {
      final response = await client.get(Uri.parse('$path?_=$cacheBust'));
      if (response.statusCode != 200) {
        continue;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final proxyBaseUrl = data['proxyBaseUrl']?.toString().trim() ?? '';
      final config = WebProxyConfig(
        useCustomProxy:
            proxyBaseUrl.isNotEmpty && data['useCustomProxy'] != false,
        proxyBaseUrl: proxyBaseUrl,
      );
      _cachedConfig = config;
      return config;
    }
  } catch (_) {
    // Fall back to the built-in local proxy path when runtime config is unavailable.
  } finally {
    client.close();
  }

  const fallback = WebProxyConfig(useCustomProxy: false, proxyBaseUrl: '');
  _cachedConfig = fallback;
  return fallback;
}
