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
    if (proxyBaseUrl.isEmpty) {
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

Future<WebProxyConfig> getWebProxyConfig() async {
  return const WebProxyConfig(useCustomProxy: false, proxyBaseUrl: '');
}
