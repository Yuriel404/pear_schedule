/// 判断一个主机是否属于梨课程或南京理工大学管理的可信范围。
///
/// 可信范围：
/// - 梨课程：`njust.store` 及其子域名（例如 `calc-cnx.njust.store`）；
/// - 学校：`njust.edu.cn` 及其子域名；
/// - 学校公网 IP：`202.119.0.0/16`。
///
/// 入参应为 [Uri.host]（不含协议、端口与路径）。大小写与末尾根域点会被归一化；
/// 空串、仿冒域名、越界 IP 一律按不可信处理。
bool isTrustedWebHost(String host) {
  final normalized = _normalizeHost(host);
  if (normalized.isEmpty) return false;
  if (_isDomainOrSubdomain(normalized, 'njust.store') ||
      _isDomainOrSubdomain(normalized, 'njust.edu.cn')) {
    return true;
  }
  return _isCampusIpv4(normalized);
}

String _normalizeHost(String host) {
  var normalized = host.trim().toLowerCase();
  while (normalized.endsWith('.')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

bool _isDomainOrSubdomain(String host, String domain) =>
    host == domain || host.endsWith('.$domain');

bool _isCampusIpv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4 || parts[0] != '202' || parts[1] != '119') {
    return false;
  }
  for (final part in parts) {
    if (part.isEmpty || part.length > 3) return false;
    final value = int.tryParse(part);
    if (value == null || value < 0 || value > 255) return false;
  }
  return true;
}
