/// 生成远程图片在磁盘缓存中使用的文件名。
///
/// 采用「稳定哈希 + 可读的原始文件名」组合：哈希保证不同 URL 不会互相覆盖，
/// 文件名部分便于人工排查缓存目录内容。
///
/// 这里没有使用 `String.hashCode`，因为它在不同 Dart 版本之间不保证稳定，
/// 一旦变化会让已有缓存整体失效。
String imageCacheFileName(String url) {
  return '${_fnv1a32(url)}_${_sanitizeBaseName(url)}';
}

/// 存放校验信息（ETag / Last-Modified / 上次校验时间）的旁路文件名。
///
/// 与图片本体分开存放，避免为了记录校验信息而改写图片字节。
String imageCacheMetaFileName(String url) {
  return '${imageCacheFileName(url)}.meta';
}

String _sanitizeBaseName(String url) {
  final path = Uri.tryParse(url)?.path ?? url;
  final segments = path
      .split('/')
      .where((segment) => segment.isNotEmpty)
      .toList();
  final raw = segments.isEmpty ? '' : segments.last;
  final sanitized = raw.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
  if (sanitized.isEmpty) {
    return 'image';
  }
  // 截断时保留结尾，避免丢掉扩展名。
  return sanitized.length <= 48
      ? sanitized
      : sanitized.substring(sanitized.length - 48);
}

String _fnv1a32(String value) {
  var hash = 0x811c9dc5;
  for (var index = 0; index < value.length; index++) {
    hash ^= value.codeUnitAt(index);
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
