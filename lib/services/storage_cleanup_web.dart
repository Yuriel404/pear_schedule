import 'app_update_service.dart';
import 'diagnostic_log.dart';
import 'preferences_service.dart';
import 'storage_cleanup_types.dart';

/// 教务数据缓存对应的存档键：与原生端同一份清单。
const storageCleanupRemoteDataKeys = <String>[
  'online_courses',
  'semester_name',
  'semester_names',
  'student_name',
  'score_entries',
  'cet_score_entry',
  'exam_entries',
];

/// Web 端的存储清理。
///
/// 浏览器没有可写的文件系统：图片缓存由浏览器按响应头管理、安装包与临时
/// 目录都不存在，这三项只展示为"无法在此清理"，真正能清的是诊断日志
/// （localStorage 分段）与教务数据缓存。
StorageCleanupService createStorageCleanupService({
  required PreferencesService preferences,
  required DiagnosticLog diagnostics,
  required AppUpdateService updates,
  required Future<void> Function() clearRemoteDataCache,
  Object? tempDirectoryProvider,
}) =>
    _WebStorageCleanupService(
      preferences: preferences,
      diagnostics: diagnostics,
      clearRemoteDataCache: clearRemoteDataCache,
    );

class _WebStorageCleanupService extends StorageCleanupService {
  _WebStorageCleanupService({
    required PreferencesService preferences,
    required DiagnosticLog diagnostics,
    required Future<void> Function() clearRemoteDataCache,
  }) : _preferences = preferences,
       _diagnostics = diagnostics,
       _clearRemoteDataCache = clearRemoteDataCache;

  final PreferencesService _preferences;
  final DiagnosticLog _diagnostics;
  final Future<void> Function() _clearRemoteDataCache;

  @override
  Future<List<StorageCleanupItem>> scan() async {
    final logInfo = await _diagnostics.storageInfo();
    return [
      const StorageCleanupItem(
        target: StorageCleanupTarget.imageCache,
        title: '图片缓存',
        description: 'Web 端由浏览器管理，无法在这里清理',
        bytes: 0,
        clearable: false,
      ),
      StorageCleanupItem(
        target: StorageCleanupTarget.diagnosticLogs,
        title: '诊断日志',
        description: '排障用的操作与网络记录（默认关闭）',
        bytes: logInfo.bytes,
        note: '只影响排障记录，不影响应用功能',
      ),
      const StorageCleanupItem(
        target: StorageCleanupTarget.downloadedUpdates,
        title: '已下载的安装包',
        description: 'Web 端不下载安装包',
        bytes: 0,
        clearable: false,
      ),
      StorageCleanupItem(
        target: StorageCleanupTarget.remoteDataCache,
        title: '课表与成绩缓存',
        description: '从教务同步来的课表、学期、成绩与考试',
        bytes: await _remoteDataBytes(),
        note: '清除后需要重新同步；不会动自定义课程与备注',
      ),
      const StorageCleanupItem(
        target: StorageCleanupTarget.tempFiles,
        title: '临时文件',
        description: 'Web 端不产生可清理的临时文件',
        bytes: 0,
        clearable: false,
      ),
    ];
  }

  @override
  Future<int> clear(Set<StorageCleanupTarget> targets) async {
    var freed = 0;
    for (final target in targets) {
      switch (target) {
        case StorageCleanupTarget.diagnosticLogs:
          freed += (await _diagnostics.storageInfo()).bytes;
          await _diagnostics.clear();
        case StorageCleanupTarget.remoteDataCache:
          freed += await _remoteDataBytes();
          await _clearRemoteDataCache();
        // Web 端没有文件系统，这三项不存在可清理内容。
        case StorageCleanupTarget.imageCache:
        case StorageCleanupTarget.downloadedUpdates:
        case StorageCleanupTarget.tempFiles:
          break;
      }
    }
    return freed;
  }

  Future<int> _remoteDataBytes() async {
    final prefs = await _preferences.open();
    var total = 0;
    for (final key in storageCleanupRemoteDataKeys) {
      final value = prefs.getString(key);
      if (value == null) continue;
      total += value.length;
    }
    return total;
  }
}
