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

