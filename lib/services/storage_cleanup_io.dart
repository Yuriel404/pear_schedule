import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'app_update_service.dart';
import 'cached_image_store.dart';
import 'diagnostic_log.dart';
import 'preferences_service.dart';
import 'storage_cleanup_types.dart';

/// 教务数据缓存对应的存档键：清掉之后都能重新同步回来。
const storageCleanupRemoteDataKeys = <String>[
  'online_courses',
  'semester_name',
  'semester_names',
  'student_name',
  'score_entries',
  'cet_score_entry',
  'exam_entries',
];

/// 原生平台（Android / iOS / 桌面）的存储清理。
StorageCleanupService createStorageCleanupService({
  required PreferencesService preferences,
  required DiagnosticLog diagnostics,
  required AppUpdateService updates,
  required Future<void> Function() clearRemoteDataCache,
  List<StorageCleanupExtraItem> extraItems = const [],
  Future<Directory> Function()? tempDirectoryProvider,
}) =>
    _IoStorageCleanupService(
      preferences: preferences,
      diagnostics: diagnostics,
      updates: updates,
      clearRemoteDataCache: clearRemoteDataCache,
      extraItems: extraItems,
      tempDirectoryProvider: tempDirectoryProvider ?? getTemporaryDirectory,
    );

class _IoStorageCleanupService extends StorageCleanupService {
  _IoStorageCleanupService({
    required PreferencesService preferences,
    required DiagnosticLog diagnostics,
    required AppUpdateService updates,
    required Future<void> Function() clearRemoteDataCache,
    required List<StorageCleanupExtraItem> extraItems,
    required Future<Directory> Function() tempDirectoryProvider,
  }) : _preferences = preferences,
       _diagnostics = diagnostics,
       _updates = updates,
       _clearRemoteDataCache = clearRemoteDataCache,
       _extraItems = extraItems,
       _tempDirectoryProvider = tempDirectoryProvider;

  final PreferencesService _preferences;
  final DiagnosticLog _diagnostics;
  final AppUpdateService _updates;
  final Future<void> Function() _clearRemoteDataCache;
  final List<StorageCleanupExtraItem> _extraItems;
  final Future<Directory> Function() _tempDirectoryProvider;

  @override
  Future<List<StorageCleanupItem>> scan() async {
    final logInfo = await _diagnostics.storageInfo();
    return [
      StorageCleanupItem(
        target: StorageCleanupTarget.imageCache,
        title: '图片缓存',
        description: '校历与校园地图图片的本地缓存',
        bytes: await _measure(cachedImagesBytes),
        note: '清除后下次查看会重新下载',
      ),
      StorageCleanupItem(
        target: StorageCleanupTarget.diagnosticLogs,
        title: '诊断日志',
        description: '排障用的操作与网络记录（默认关闭）',
        bytes: logInfo.bytes,
        note: '只影响排障记录，不影响应用功能',
      ),
      StorageCleanupItem(
        target: StorageCleanupTarget.downloadedUpdates,
        title: '已下载的安装包',
        description: '更新时下载到设备上的 APK',
        bytes: await _measure(_updates.downloadedUpdatesBytes),
        note: '删除已下载但尚未安装（或装完残留）的安装包',
      ),
      StorageCleanupItem(
        target: StorageCleanupTarget.remoteDataCache,
        title: '课表与成绩缓存',
        description: '从教务同步来的课表、学期、成绩与考试',
        bytes: await _remoteDataBytes(),
        note: '清除后需要重新同步；不会动自定义课程与备注',
      ),
      StorageCleanupItem(
        target: StorageCleanupTarget.tempFiles,
        title: '临时文件',
        description: '应用运行过程中产生的临时文件',
        bytes: await _tempBytes(),
      ),
      // 各仓库自己登记的缓存项（教师名单、课程教师对照…）。
      for (final extra in _extraItems)
        StorageCleanupItem(
          target: extra.target,
          title: extra.title,
          description: extra.description,
          bytes: await _measure(extra.measure),
          note: extra.note,
        ),
    ];
  }

  @override
  Future<int> clear(Set<StorageCleanupTarget> targets) async {
    var freed = 0;
    for (final target in targets) {
      switch (target) {
        case StorageCleanupTarget.imageCache:
          freed += await _measure(clearCachedImages);
        case StorageCleanupTarget.diagnosticLogs:
          freed += (await _diagnostics.storageInfo()).bytes;
          await _diagnostics.clear();
        case StorageCleanupTarget.downloadedUpdates:
          freed += await _updates.clearDownloadedUpdates();
        case StorageCleanupTarget.remoteDataCache:
          freed += await _remoteDataBytes();
          await _clearRemoteDataCache();
        case StorageCleanupTarget.tempFiles:
          freed += await _clearTempFiles();
        // 各仓库自己登记的缓存项：先量再清，量出来的就是这次释放的。
        default:
          for (final extra in _extraItems) {
            if (extra.target != target) continue;
            freed += await _measure(extra.measure);
            await extra.clear();
          }
      }
    }
    return freed;
  }

  /// 统计失败（目录不可访问、插件缺实现）时按 0 处理：清理页只是辅助功能，
  /// 某一项量不出来不该让整页不可用。
  Future<int> _measure(Future<int> Function() probe) async {
    try {
      return await probe();
    } catch (_) {
      return 0;
    }
  }

  /// 教务缓存的占用：按存档字符串的字符数估算（UTF-8 下中文会略大于此值）。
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

  Future<int> _tempBytes() async {
    final directory = await _tempDirectoryProvider();
    return _sumFiles(directory, delete: false);
  }

  Future<int> _clearTempFiles() async {
    final directory = await _tempDirectoryProvider();
    return _sumFiles(directory, delete: true);
  }

  /// 统计（并可一并删除）目录下的全部文件；目录本身保留。
  ///
  /// 只读不到就跳过：临时目录里可能有别的文件在用，删不掉不影响其余条目。
  Future<int> _sumFiles(Directory directory, {required bool delete}) async {
    if (!await directory.exists()) return 0;
    var total = 0;
    try {
      final entities = await directory.list(recursive: true).toList();
      for (final entity in entities) {
        if (entity is! File) continue;
        try {
          total += await entity.length();
          if (delete) await entity.delete();
        } on FileSystemException {
          // 单个文件读不到 / 删不掉就跳过。
        }
      }
    } on FileSystemException {
      return total;
    }
    return total;
  }
}
