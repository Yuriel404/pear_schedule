import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/app_update_service.dart';
import 'package:njust_schedule/services/diagnostic_log.dart';
import 'package:njust_schedule/services/diagnostic_store.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/storage_cleanup.dart';

class _FakeStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

/// 只验证与文件系统无关的教务缓存统计口径，以及字节格式化。
void main() {
  group('教务数据缓存', () {
    test('按存档字符串长度估算占用', () async {
      final storage = _FakeStorage()
        ..values['online_courses'] = '[${'x' * 200}]'
        ..values['score_entries'] = 'y' * 50;
      final service = createStorageCleanupService(
        preferences: storage,
        diagnostics: DiagnosticLog(storage, _EmptyStore()),
        updates: _NoUpdates(),
        clearRemoteDataCache: () async {},
        tempDirectoryProvider: () async => Directory.systemTemp.createTemp(
          'cleanup_test',
        ),
      );
      final items = await service.scan();
      final remote = items.firstWhere(
        (item) => item.target == StorageCleanupTarget.remoteDataCache,
      );
      expect(remote.bytes, 202 + 50);
    });

    test('清理教务缓存会调用注入的清空回调', () async {
      var cleared = 0;
      final storage = _FakeStorage()..values['online_courses'] = 'z' * 10;
      final service = createStorageCleanupService(
        preferences: storage,
        diagnostics: DiagnosticLog(storage, _EmptyStore()),
        updates: _NoUpdates(),
        clearRemoteDataCache: () async => cleared++,
        tempDirectoryProvider: () async => Directory.systemTemp.createTemp(
          'cleanup_test',
        ),
      );
      final freed = await service.clear({StorageCleanupTarget.remoteDataCache});
      expect(cleared, 1);
      expect(freed, 10);
    });
  });

  group('临时文件', () {
    test('统计并删除临时目录下的文件', () async {
      final directory = await Directory.systemTemp.createTemp('cleanup_files');
      final file = File('${directory.path}${Platform.pathSeparator}a.bin');
      await file.writeAsBytes(List<int>.filled(128, 1));

      final storage = _FakeStorage();
      final service = createStorageCleanupService(
        preferences: storage,
        diagnostics: DiagnosticLog(storage, _EmptyStore()),
        updates: _NoUpdates(),
        clearRemoteDataCache: () async {},
        tempDirectoryProvider: () async => directory,
      );

      final items = await service.scan();
      final temp = items.firstWhere(
        (item) => item.target == StorageCleanupTarget.tempFiles,
      );
      expect(temp.bytes, 128);

      final freed = await service.clear({StorageCleanupTarget.tempFiles});
      expect(freed, 128);
      expect(await file.exists(), isFalse);
      await directory.delete(recursive: true);
    });
  });

  test('字节格式化', () {
    expect(formatStorageBytes(0), '0 B');
    expect(formatStorageBytes(512), '512 B');
    expect(formatStorageBytes(2048), '2.0 KB');
    expect(formatStorageBytes(2 * 1024 * 1024), '2.0 MB');
  });
}

/// 诊断日志的空实现：测试不关心日志内容。
class _EmptyStore extends DiagnosticStore {
  @override
  Future<void> appendSegment(String id, String chunk) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<void> deleteSegment(String id) async {}

  @override
  Future<List<DiagnosticSegment>> listSegments() async => const [];

  @override
  Future<String> readSegment(String id) async => '';
}

/// 安装包清理的空实现：测试环境不访问真实的下载目录。
class _NoUpdates extends AppUpdateService {
  @override
  Future<int> downloadedUpdatesBytes() async => 0;

  @override
  Future<int> clearDownloadedUpdates() async => 0;
}
