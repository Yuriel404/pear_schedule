/// Web 端实现：浏览器的请求经代理发出，DNS 由服务器侧完成，
/// 解析偏好在这条路径上没有意义，空实现即可。
void applyNetworkDnsPreferences({
  required bool preferDoh,
  required bool ipv6Enabled,
}) {}
