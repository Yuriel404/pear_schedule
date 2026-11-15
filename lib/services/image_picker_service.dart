import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';

class ImagePickerService {
  ImagePickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;
  Future<Uint8List?> pickBackground() async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      // 课表背景会铺满高分辨率屏幕；1280/70 在 2K 屏上会明显发糊。
      imageQuality: 92,
      maxWidth: 2560,
      maxHeight: 2560,
    );
    return file?.readAsBytes();
  }
}
