/// 更新安装包下载的进度快照：已下载字节、总字节（未知为 null）与瞬时速度。
///
/// 下载进度过去只是一个 0..1 的比例（`ValueNotifier<double?>`）：既拿不到
/// 已下载 / 总字节，也没法显示速度，而且「更新弹窗」与「关于」页两处各写一份、
/// 展示还不一致。这里把它收敛成一个结构化快照，供两处的进度视图共用——同一份
/// 数据、同一个组件，不会再出现"一个显示百分比、一个只有进度条"的差别。
class UpdateProgress {
  const UpdateProgress({
    required this.received,
    this.total,
    this.bytesPerSecond,
  });

  /// 已下载字节数。
  final int received;

  /// 总字节数；服务端未给 Content-Length 时为 null。
  final int? total;

  /// 估算的瞬时下载速度（字节 / 秒）；样本不足时为 null。
  final double? bytesPerSecond;

  /// 0..1 的完成比例；总量未知时为 null（界面回退到不确定进度条）。
  double? get fraction {
    final t = total;
    if (t == null || t <= 0) return null;
    return (received / t).clamp(0.0, 1.0);
  }

  /// 预计剩余时间；速度或总量未知时为 null。
  Duration? get remaining {
    final t = total;
    final speed = bytesPerSecond;
    if (t == null || speed == null || speed <= 0) return null;
    final remainingBytes = t - received;
    if (remainingBytes <= 0) return Duration.zero;
    return Duration(milliseconds: (remainingBytes / speed * 1000).round());
  }

  /// 「已下载 XX%」；总量未知时为 null。
  String? get percentLabel {
    final value = fraction;
    return value == null ? null : '已下载 ${(value * 100).toStringAsFixed(0)}%';
  }

  /// 「12.3 MB/s」；速度未知时为 null。
  String? get speedLabel {
    final speed = bytesPerSecond;
    if (speed == null || speed <= 0) return null;
    return '${formatBytes(speed)}/s';
  }

  /// 「3.4 MB / 38.0 MB」；总量未知时退化为「已下载 3.4 MB」。
  String get sizeLabel {
    final t = total;
    if (t == null || t <= 0) return '已下载 ${formatBytes(received.toDouble())}';
    return '${formatBytes(received.toDouble())} / ${formatBytes(t.toDouble())}';
  }
}

/// 字节数的可读写法（B / KB / MB / GB / TB），保留 1 位小数。
String formatBytes(double bytes) {
  if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}
