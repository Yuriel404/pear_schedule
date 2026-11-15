import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 系统交给梨课程的 `.likecheng` 备份文件。
class OpenedBackupFile {
  const OpenedBackupFile({required this.bytes, required this.name});

  final Uint8List bytes;
  final String name;
}

/// 接收 Android / iOS 原生层转交的备份文件。
class OpenedBackupService {
  OpenedBackupService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('njust_schedule/opened_backup');

  final MethodChannel _channel;
  final StreamController<OpenedBackupFile> _files =
      StreamController<OpenedBackupFile>.broadcast();
  bool _started = false;

  Stream<OpenedBackupFile> get files => _files.stream;

  Future<void> start() async {
    if (_started || kIsWeb) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') {
        await consumeInitial();
      }
    });
  }

  /// 原生层只通知“有文件可用”，这里再主动取一次并消费，避免把文件数据
  /// 同时塞进事件参数与待取队列造成重复打开。
  Future<OpenedBackupFile?> consumeInitial() async {
    if (kIsWeb) return null;
    try {
      final raw = await _channel.invokeMethod<Object?>('takeInitial');
      final file = _decode(raw);
      if (file != null) _files.add(file);
      return file;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('[opened-backup] ${error.code}: ${error.message}');
      return null;
    }
  }

  OpenedBackupFile? _decode(Object? raw) {
    if (raw is! Map) return null;
    final rawBytes = raw['bytes'];
    final Uint8List bytes;
    if (rawBytes is Uint8List) {
      bytes = rawBytes;
    } else if (rawBytes is List) {
      bytes = Uint8List.fromList(rawBytes.whereType<int>().toList());
    } else {
      return null;
    }
    if (bytes.isEmpty) return null;
    final rawName = raw['name']?.toString().trim() ?? '';
    return OpenedBackupFile(
      bytes: bytes,
      name: rawName.isEmpty ? 'LiKeCheng-backup.likecheng' : rawName,
    );
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_files.close());
  }
}
