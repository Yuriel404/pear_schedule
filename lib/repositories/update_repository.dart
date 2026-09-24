import '../models/app_version.dart';
import '../models/update_info.dart';
import '../services/app_update_service.dart';
import '../services/app_metadata_service.dart';

class UpdateRepository {
  UpdateRepository(this._metadata, this._installer);
  final AppMetadataService _metadata;
  final AppUpdateService _installer;
  static const _apkDownloadUrlTemplate =
      'https://course-cdn.njust.store/NJUSTSchedule/releases/download/{new_version}/app-release.apk';
  bool get shouldShowApkUpdate => _installer.shouldShowApkUpdate;
  Future<String> localVersion() async {
    try {
      final version = (await _metadata.localVersion()).trim();
      if (version.isNotEmpty) return 'v$version';
    } catch (_) {
      /* Package metadata is unavailable in some test/platform hosts. */
    }
    return 'v1.1.5-10105';
  }

  Future<VersionCheckResult> checkVersionUpdate(String localVersion) async {
    final remoteVersion = await _metadata.remoteVersion();
    final normalizedLocal = _normalizeVersion(localVersion);
    final normalizedRemote = _normalizeVersion(remoteVersion);
    final compareResult = _compareVersions(normalizedRemote, normalizedLocal);
    if (compareResult <= 0) {
      return VersionCheckResult(
        message: '当前已是最新版本：$localVersion',
        hasUpdate: false,
      );
    }
    return VersionCheckResult(
      message: '检测到新版本：$remoteVersion',
      hasUpdate: true,
      remoteVersion: remoteVersion,
    );
  }

  Future<UpdateDownloadPreparation> prepareUpdateDownload(
    String remoteVersion,
  ) {
    return _installer.prepareUpdateDownload(remoteVersion);
  }

  Future<String> downloadAndOpenUpdateApk(
    String remoteVersion,
    String downloadDirectoryPath,
  ) {
    return _installer.downloadAndOpenUpdateApk(
      remoteVersion,
      downloadUrlTemplate: _apkDownloadUrlTemplate,
      downloadDirectoryPath: downloadDirectoryPath,
      normalizeVersion: _normalizeVersion,
    );
  }

  String _normalizeVersion(String version) => normalizeAppVersion(version);

  int _compareVersions(String left, String right) =>
      compareAppVersions(left, right);
}
