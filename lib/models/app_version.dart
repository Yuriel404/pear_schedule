/// 版本号比较：`>0` 表示 [left] 比 [right] 新，`0` 表示相同，`<0` 表示更旧。
///
/// 只取数字段来比，因此 `1.2.0`、`v1.2`、`1.1.6-10107` 可以放在一起比。
/// 无法解析的部分按 0 处理——版本号格式由远端决定，本应用不能假设它一定是
/// 三段式，也不该因为格式怪就抛异常。
int compareAppVersions(String left, String right) {
  final leftParts = _versionParts(left);
  final rightParts = _versionParts(right);
  final maxLength = leftParts.length > rightParts.length
      ? leftParts.length
      : rightParts.length;
  for (var index = 0; index < maxLength; index++) {
    final leftValue = index < leftParts.length ? leftParts[index] : 0;
    final rightValue = index < rightParts.length ? rightParts[index] : 0;
    if (leftValue != rightValue) return leftValue.compareTo(rightValue);
  }
  return 0;
}

/// 去掉前导 `v`，用于把版本号规范化后再比较 / 落盘。
String normalizeAppVersion(String version) {
  final trimmed = version.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed.toLowerCase().startsWith('v') ? trimmed.substring(1) : trimmed;
}

List<int> _versionParts(String version) => normalizeAppVersion(version)
    .split(RegExp(r'[^0-9]+'))
    .where((part) => part.isNotEmpty)
    .map((part) => int.tryParse(part) ?? 0)
    .toList();
