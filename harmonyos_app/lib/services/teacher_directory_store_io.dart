import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'teacher_directory_store_types.dart';

/// 原生平台：名单就是一个 JSON 文件，落在应用支持目录下。
///
/// 与图片缓存同理——刻意用应用支持目录而不是临时目录，避免被系统回收后
/// 每次打开都要重新抓一遍全校教师。
const _fileName = 'teacher_directory.json';
const _directoryName = 'teacher';

/// [storage] 在该实现中不使用，仅为与 Web 实现保持相同的工厂签名。
TeacherDirectoryStore createTeacherDirectoryStore(Object storage) =>
    FileTeacherDirectoryStore();

class FileTeacherDirectoryStore extends TeacherDirectoryStore {
  FileTeacherDirectoryStore({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider ?? _defaultDirectory;

  final Future<Directory> Function() _directoryProvider;

  Directory? _cachedDirectory;

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}$_directoryName');
  }

  Future<File> _file() async {
    var directory = _cachedDirectory;
    if (directory == null) {
      directory = await _directoryProvider();
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      _cachedDirectory = directory;
    }
    return File('${directory.path}${Platform.pathSeparator}$_fileName');
  }

  @override
  Future<String?> readDocument() async {
    try {
      final file = await _file();
      if (!await file.exists()) {
        return null;
      }
      final content = await file.readAsString();
      return content.trim().isEmpty ? null : content;
    } on FileSystemException {
      // 读不到等价于没有缓存：仓库会重新拉取一次。
      return null;
    }
  }

  @override
  Future<void> writeDocument(String content) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
  }

  @override
  Future<void> clear() async {
    final file = await _file();
    if (await file.exists()) {
      await file.delete();
    }
  }
}
