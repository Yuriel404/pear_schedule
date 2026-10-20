import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'diagnostic_store_types.dart';
import 'preferences_service.dart';

/// 桌面/移动端：每个日志段就是一个真实文件，放在应用私有目录下。
///
/// 目录不可见也不需要存储权限，导出通过系统分享完成。
/// [preferences] 在该实现中不使用，仅为与 Web 实现保持相同的工厂签名。
DiagnosticStore createDiagnosticStore(PreferencesService preferences) =>
    FileDiagnosticStore();

class FileDiagnosticStore extends DiagnosticStore {
  FileDiagnosticStore({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider ?? _defaultDirectory;

  static const _fileNamePattern = r'^log_\d+\.txt$';

  final Future<Directory> Function() _directoryProvider;
  Directory? _cachedDirectory;

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}diagnostics');
  }

  Future<Directory> _directory() async {
    final cached = _cachedDirectory;
    if (cached != null) return cached;
    final directory = await _directoryProvider();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    _cachedDirectory = directory;
    return directory;
  }

  Future<File> _file(String id) async {
    final directory = await _directory();
    return File('${directory.path}${Platform.pathSeparator}$id');
  }

  bool _isSegmentName(String name) =>
      RegExp(_fileNamePattern).hasMatch(name);

  @override
  Future<List<DiagnosticSegment>> listSegments() async {
    final directory = await _directory();
    final segments = <DiagnosticSegment>[];
    await for (final entity in directory.list()) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      if (!_isSegmentName(name)) continue;
      segments.add(DiagnosticSegment.fromId(name, await entity.length()));
    }
    segments.sort((left, right) => left.createdAt.compareTo(right.createdAt));
    return segments;
  }

  @override
  Future<String> readSegment(String id) async {
    final file = await _file(id);
    if (!await file.exists()) return '';
    return file.readAsString();
  }

  @override
  Future<void> appendSegment(String id, String chunk) async {
    final file = await _file(id);
    await file.writeAsString(chunk, mode: FileMode.append, flush: true);
  }

  @override
  Future<void> deleteSegment(String id) async {
    final file = await _file(id);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
