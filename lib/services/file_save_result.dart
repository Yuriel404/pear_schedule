/// 把一份字节内容保存为用户可找到的文件。
class FileSaveResult {
  const FileSaveResult.saved({required this.message, this.location})
    : saved = true,
      cancelled = false;

  const FileSaveResult.cancelled()
    : saved = false,
      cancelled = true,
      message = '已取消保存',
      location = null;
  const FileSaveResult.failed(this.message)
    : saved = false,
      cancelled = false,
      location = null;

  /// 是否已经写出（Web 上表示下载已触发，不代表浏览器已完成写入）。
  final bool saved;

  /// 用户是否主动取消了系统的保存位置选择。
  final bool cancelled;

  /// 展示给用户的说明。
  final String message;

  /// 桌面端实际写入的路径；移动端和 Web 通常没有可展示的本地路径。
  final String? location;
}
