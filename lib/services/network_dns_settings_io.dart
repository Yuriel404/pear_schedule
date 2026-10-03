import 'network_dns_io.dart';

/// 移动 / 桌面端实现：把用户在设置里选的网络偏好写到解析器。
///
/// 赋 `config` 会清空解析缓存，因此开关切换后下一次请求立刻按新偏好解析。
void applyNetworkDnsPreferences({
  required bool preferDoh,
  required bool ipv6Enabled,
}) {
  final resolver = networkDnsResolver;
  resolver.config = resolver.config.copyWith(
    preferDoh: preferDoh,
    ipv6Enabled: ipv6Enabled,
  );
}
