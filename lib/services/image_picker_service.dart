import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';

import 'background_video_store.dart';

class ImagePickerService {
  ImagePickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;
  Future<Uint8List?> pickBackground() async {
    // 直接读取相册原文件，不做有损压缩或尺寸缩放。
    final file = await _picker.pickImage(source: ImageSource.gallery);
    return file?.readAsBytes();
  }

  Future<String?> pickBackgroundVideo() async {
    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null) return null;
    final name = file.name;
    final extension = name.contains('.') ? name.split('.').last : '';
    return persistBackgroundVideo(file.path, extension: extension);
  }
}
