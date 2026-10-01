class UpdateDownloadPreparation {
  const UpdateDownloadPreparation({
    required this.canDownloadAndInstall,
    required this.message,
    this.downloadDirectoryPath,
  });

  final bool canDownloadAndInstall;
  final String message;
  final String? downloadDirectoryPath;
}

class VersionCheckResult {
  const VersionCheckResult({
    required this.message,
    required this.hasUpdate,
    this.remoteVersion,
    this.remoteSha256,
  });

  final String message;
  final bool hasUpdate;
  final String? remoteVersion;

  /// 远端提供的安装包 SHA-256（小写十六进制）；没有则为 null。
  final String? remoteSha256;
}
