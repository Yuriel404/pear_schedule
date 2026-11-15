import 'dart:io';

import 'package:path_provider/path_provider.dart';

const _allowedExtensions = {'mp4', 'mov', 'm4v', 'webm'};

Future<String?> persistBackgroundVideo(
  String sourcePath, {
  required String extension,
}) async {
  final normalizedExtension = extension.toLowerCase().replaceAll('.', '');
  if (!_allowedExtensions.contains(normalizedExtension)) return null;
  final source = File(sourcePath);
  if (!await source.exists()) return null;

  final directory = await getApplicationSupportDirectory();
  final target = File(
    '${directory.path}${Platform.pathSeparator}'
    'schedule_background_${DateTime.now().microsecondsSinceEpoch}.'
    '$normalizedExtension',
  );
  await source.copy(target.path);
  return target.path;
}

Future<bool> deleteStoredBackgroundVideo(String? path) async {
  if (path == null || path.trim().isEmpty) return false;
  try {
    final directory = await getApplicationSupportDirectory();
    final file = File(path);
    final normalizedParent = file.parent.absolute.path;
    if (normalizedParent != directory.absolute.path) return false;
    if (await file.exists()) {
      await file.delete();
      return true;
    }
  } catch (_) {
    // 文件已不存在或应用目录暂不可用，不影响设置被清除。
  }
  return false;
}

Future<bool> storedBackgroundVideoExists(String? path) async {
  if (path == null || path.trim().isEmpty) return false;
  try {
    return await File(path).exists();
  } catch (_) {
    return false;
  }
}
