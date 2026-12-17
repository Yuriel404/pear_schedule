import 'dart:typed_data';

import 'file_save_result.dart';
import 'web_file_download.dart';

/// 在浏览器里把字节内容保存为下载文件。
///
/// 浏览器无法可靠告知下载何时完成，因此成功只表示已触发下载。
Future<FileSaveResult> saveFileBytes(
  Uint8List bytes, {
  required String fileName,
  required String mimeType,
  String dialogTitle = '保存文件',
}) async {
  final downloaded = await downloadFile(
    bytes,
    fileName: fileName,
    mimeType: mimeType,
  );
  return downloaded
      ? FileSaveResult.saved(message: '已开始下载：$fileName')
      : FileSaveResult.failed('下载失败：$fileName，请重试');
}
