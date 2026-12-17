import 'dart:io';

import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import '../app/runtime_support.dart';
import 'file_save_service_io.dart';
import 'image_save_result.dart';

const _channel = MethodChannel('njust_schedule/image_saver');

/// 把图片保存到用户能找到的位置。
///
/// - Android：优先交给原生 MediaStore，一般写入 `Pictures/梨课程` 相册；
/// - iOS：交给原生实现写入系统照片；
/// - 桌面端：打开系统保存位置选择框，默认文件名可修改，不再悄悄写入应用目录。
Future<ImageSaveResult> saveImageToGallery({
  required Uint8List bytes,
  required String fileName,
  required String sourceUrl,
  String mimeType = 'image/jpeg',
}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'saveImageToGallery',
        {'bytes': bytes, 'fileName': fileName, 'mimeType': mimeType},
      );
      final location = raw?['location'] as String?;
      final savedName = raw?['fileName'] as String? ?? fileName;
      final inGallery = raw?['inGallery'] == true;
      if (location == null || location.isEmpty) {
        return const ImageSaveResult(message: '保存失败：系统未返回保存位置', saved: false);
      }
      if (inGallery) {
        return ImageSaveResult(message: '已保存到相册：$savedName');
      }
      // 旧版本 Android 只能写入应用目录，此时可以给出可直接打开的路径。
      return ImageSaveResult(
        message: '已保存到应用目录（当前系统版本无法直接存入相册）',
        openPath: location,
      );
    } on PlatformException catch (error) {
      return ImageSaveResult(
        message: '保存失败：${error.message ?? error.code}',
        saved: false,
      );
    } on MissingPluginException {
      // 原生实现缺失时继续走下面的通用保存分支。
    }
  }

  final result = await saveFileBytes(
    bytes,
    fileName: fileName,
    mimeType: mimeType,
    dialogTitle: '保存图片',
  );
  return ImageSaveResult(
    message: result.message,
    saved: result.saved,
    openPath: result.saved ? result.location : null,
  );
}

/// 打开刚保存的图片。
Future<void> openSavedImage(ImageSaveResult result) async {
  final path = result.openPath;
  if (path == null) {
    return;
  }
  // `open_filex` 没有 Windows 实现：桌面上直接调会抛 MissingPluginException，
  // 用户在「保存成功」的提示上点一下就崩。没有可用的「打开方式」时安静返回，
  // 路径已经写在提示文案里了。
  if (!RuntimeSupport.supportsFileOpen) return;
  await OpenFilex.open(path);
}
