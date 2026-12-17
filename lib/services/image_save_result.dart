/// 图片保存结果的平台无关部分。
class ImageSaveResult {
  const ImageSaveResult({
    required this.message,
    this.openPath,
    this.openUrl,
    this.saved = true,
  });

  /// 展示给用户的说明。
  final String message;

  /// 是否已经写入相册、所选位置，或 Web 上已触发下载。
  final bool saved;

  /// 可直接交给系统应用打开的文件路径。保存到相册时通常没有该值，
  /// 因为相册条目是 content:// 形式，无法用文件路径打开。
  final String? openPath;

  /// 需要在浏览器中打开的地址（Web 端为图片链接）。
  final String? openUrl;

  bool get canOpen => openPath != null || openUrl != null;
}

/// 生成保存用的文件名，例如 `梨课程_校历_20260922_120501.jpg`。
///
/// 带时间戳是为了避免多次保存同一张图片时在相册里堆积重名条目。
String buildImageSaveFileName({
  required String title,
  required DateTime timestamp,
  String extension = 'jpg',
}) {
  String pad(int value) => value.toString().padLeft(2, '0');
  final stamp =
      '${timestamp.year}${pad(timestamp.month)}${pad(timestamp.day)}'
      '_${pad(timestamp.hour)}${pad(timestamp.minute)}${pad(timestamp.second)}';
  final safeTitle = title.replaceAll(RegExp(r'[\\/:*?"<>|\s]'), '_');
  return '梨课程_${safeTitle}_$stamp.$extension';
}
