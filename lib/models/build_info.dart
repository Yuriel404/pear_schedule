/// 隐藏「构建信息」面板要展示的内容。
///
/// 只包含与本次构建/安装有关、且不敏感的元信息（版本号、构建时间、包名、平台）。
/// 刻意**不**包含构建路径、Git 远端地址、凭据等可能泄露开发者环境的内容。
class BuildInfo {
  const BuildInfo({
    required this.version,
    required this.buildTime,
    required this.packageName,
    required this.platform,
  });

  /// 版本号，形如 `1.1.5-10106`（与「关于」里显示的一致）。
  final String version;

  /// 构建完成时间；开发构建未注入时为 null。
  final DateTime? buildTime;

  /// 应用包名（Android 的 applicationId）。
  final String packageName;

  /// 运行平台（Android / iOS / Windows / macOS / Linux / Web）。
  final String platform;
}

/// 解析构建期注入的 ISO8601 构建时间。
///
/// 未注入、或内容无法解析时返回 null——调用方据此显示「开发构建（未注入）」，
/// 而不是显示一个错误的时间。注入值按 UTC 写入，这里固定加上 8 小时，
/// 统一按 UTC+8（北京时间）展示，与查看设备的时区无关。
DateTime? parseBuildTime(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = DateTime.tryParse(trimmed);
  if (parsed == null) return null;
  // 保持 isUtc：加 8 小时后的 UTC 字段恰好就是 UTC+8 的墙钟时间，
  // 展示层直接取 year/hour 等字段即可，不经过设备本地时区换算。
  return parsed.toUtc().add(const Duration(hours: 8));
}
