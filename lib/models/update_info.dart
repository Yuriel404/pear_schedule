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
  });

  final String message;
  final bool hasUpdate;
  final String? remoteVersion;
}
