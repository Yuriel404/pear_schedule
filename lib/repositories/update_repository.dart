import '../models/app_version.dart';
import '../models/update_info.dart';
import '../services/app_metadata_service.dart';
import '../services/app_update_service.dart';
import '../services/remote_endpoints.dart';

class UpdateRepository {
  UpdateRepository(this._metadata, this._installer);
  final AppMetadataService _metadata;
  final AppUpdateService _installer;
  static const _apkDownloadUrlTemplate = RemoteEndpoints.apkUrlTemplate;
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

  Future<UpdateDownloadPreparation> prepareUpdateDownload(
    String remoteVersion,
  ) {
    return _installer.prepareUpdateDownload(remoteVersion);
  }

  Future<String> downloadAndOpenUpdateApk(
    String remoteVersion,
    String downloadDirectoryPath, {
    String? downloadUrl,
    int? versionCode,
    String? expectedSha256,
    void Function(int received, int? total)? onProgress,
  }) {
    return _installer.downloadAndOpenUpdateApk(
      remoteVersion,
      // 远端指定了下载地址就直接用它（仍支持其中的 {new_version}/{versionCode}
      // 占位符）；否则回退到按版本名拼接的内置地址模板。
      downloadUrlTemplate: downloadUrl ?? _apkDownloadUrlTemplate,
      downloadDirectoryPath: downloadDirectoryPath,
      normalizeVersion: _normalizeVersion,
      versionCode: versionCode,
      expectedSha256: expectedSha256,
      onProgress: onProgress,
    );
  }

  String _normalizeVersion(String version) => normalizeAppVersion(version);
}
