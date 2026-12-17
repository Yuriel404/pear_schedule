import 'dart:typed_data';

import 'package:url_launcher/url_launcher.dart';

import 'image_save_result.dart';
import 'web_file_download.dart';

/// Web 端无法写入相册。
///
/// 浏览器的沙箱不允许网页直接写系统相册，这里改为返回图片地址，由界面提供
/// 「打开」入口，在标签页里由用户自行长按或右键保存。
Future<ImageSaveResult> saveImageToGallery({
  required Uint8List bytes,
  required String fileName,
  required String sourceUrl,
  String mimeType = 'image/jpeg',
}) async {
  final downloaded = await downloadFile(
    bytes,
    fileName: fileName,
    mimeType: mimeType,
  );
  if (downloaded) {
    return ImageSaveResult(message: '已开始下载：$fileName');
  }
  return ImageSaveResult(
    message: '浏览器未能下载，请在「打开」后用长按或右键保存图片',
    saved: false,
    openUrl: sourceUrl.isEmpty ? null : sourceUrl,
  );
}

/// 在新标签页打开图片。
Future<void> openSavedImage(ImageSaveResult result) async {
  final url = result.openUrl;
  if (url == null) {
    return;
  }
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}
