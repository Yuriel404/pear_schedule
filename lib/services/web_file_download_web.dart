import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

/// 在浏览器里把字节流保存为文件。
///
/// 为什么不用 share_plus：桌面 Chrome / Edge 的 `navigator.canShare(files)`
/// 为 true，share_plus 会直接弹 Web Share 面板；`downloadFallbackEnabled`
/// 只在不能分享或分享失败时才生效。诊断日志、导出文件在电脑上更应该
/// 「另存为」，所以这里用 Blob + `<a download>` 主动触发下载。
Future<bool> downloadFile(
  List<int> bytes, {
  required String fileName,
  String mimeType = 'application/octet-stream',
}) async {
  try {
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final blob = Blob([data.toJS].toJS, BlobPropertyBag(type: mimeType));
    final url = URL.createObjectURL(blob);
    final anchor = HTMLAnchorElement()
      ..href = url
      ..download = fileName
      ..style.display = 'none';
    document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    URL.revokeObjectURL(url);
    return true;
  } catch (_) {
    return false;
  }
}
