import 'dart:io';

import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../app/runtime_support.dart';
import 'image_save_result.dart';

const _channel = MethodChannel('njust_schedule/image_saver');

/// 把图片保存到系统相册。
///
/// - Android：交给原生 MediaStore，API 29 及以上无需申请存储权限，
///   图片会出现在 `Pictures/梨课程` 下；
/// - 其它原生平台：写入应用文档目录，可通过 [openSavedImage] 打开。
Future<ImageSaveResult> saveImageToGallery({
  required Uint8List bytes,
  required String fileName,
  required String sourceUrl,
  String mimeType = 'image/jpeg',
}) async {
  if (Platform.isAndroid) {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'saveImageToGallery',
        {'bytes': bytes, 'fileName': fileName, 'mimeType': mimeType},
      );
      final location = raw?['location'] as String?;
      final savedName = raw?['fileName'] as String? ?? fileName;
      final inGallery = raw?['inGallery'] == true;
      if (location == null || location.isEmpty) {
        return const ImageSaveResult(message: '保存失败：系统未返回保存位置');
      }
      if (inGallery) {
        return ImageSaveResult(message: '已保存到相册：$savedName');
      }
      // 旧版本系统只能写入应用目录，此时可以给出可直接打开的路径。
      return ImageSaveResult(
        message: '已保存到应用目录（当前系统版本无法直接存入相册）',
        openPath: location,
      );
    } on PlatformException catch (error) {
      return ImageSaveResult(message: '保存失败：${error.message ?? error.code}');
    } on MissingPluginException {
      // 原生实现缺失时继续走下面的通用分支。
    }
  }

  try {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return ImageSaveResult(message: '已保存到 ${file.path}', openPath: file.path);
  } catch (error) {
    return ImageSaveResult(message: '保存失败：$error');
  }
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
