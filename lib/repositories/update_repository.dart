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

  String _normalizeVersion(String version) {
    final trimmed = version.trim();
    if (trimmed.isEmpty) {
      return trimmed;
    }
    return trimmed.toLowerCase().startsWith('v')
        ? trimmed.substring(1)
        : trimmed;
  }

  int _compareVersions(String left, String right) {
    final leftParts = _versionParts(left);
    final rightParts = _versionParts(right);
    final maxLength = leftParts.length > rightParts.length
        ? leftParts.length
        : rightParts.length;

    for (var index = 0; index < maxLength; index++) {
      final leftValue = index < leftParts.length ? leftParts[index] : 0;
      final rightValue = index < rightParts.length ? rightParts[index] : 0;
      if (leftValue != rightValue) {
        return leftValue.compareTo(rightValue);
      }
    }
    return 0;
  }

  List<int> _versionParts(String version) {
    return _normalizeVersion(version)
        .split(RegExp(r'[^0-9]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
  }
}
