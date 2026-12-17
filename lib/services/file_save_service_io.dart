import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'file_save_result.dart';

/// 让用户选择位置并保存一份字节内容。
///
/// - Android / iOS：`file_picker` 自带系统文档保存界面，必须同时传入字节；
/// - 桌面端：选择器只返回目标路径，由这里负责写入；
/// - 用户取消时返回 [FileSaveResult.cancelled]，不触发任何分享动作。
Future<FileSaveResult> saveFileBytes(
  Uint8List bytes, {
  required String fileName,
  required String mimeType,
  String dialogTitle = '保存文件',
}) async {
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      final location = await FilePicker.platform.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        type: FileType.any,
        bytes: bytes,
      );
      if (location == null) return const FileSaveResult.cancelled();
      return FileSaveResult.saved(message: '已保存：$fileName', location: location);
    }

    final path = await FilePicker.platform.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      type: FileType.any,
    );
    if (path == null) return const FileSaveResult.cancelled();
    await File(path).writeAsBytes(bytes, flush: true);
    return FileSaveResult.saved(message: '已保存到 $path', location: path);
  } catch (error) {
    return FileSaveResult.failed(
      '保存失败：${error.toString().replaceFirst('Exception: ', '')}',
    );
  }
}
