import '../models/update_info.dart';

class AppUpdateService {
  bool get shouldShowApkUpdate => false;

  Future<UpdateDownloadPreparation> prepareUpdateDownload(
    String remoteVersion,
  ) async {
    return const UpdateDownloadPreparation(
      canDownloadAndInstall: false,
      message: '网页端不显示 APK 更新。',
    );
  }

  Future<String> downloadAndOpenUpdateApk(
    String remoteVersion, {
    required String downloadUrlTemplate,
    required String downloadDirectoryPath,
    required String Function(String version) normalizeVersion,
    int? versionCode,
    String? expectedSha256,
    void Function(int received, int? total)? onProgress,
  }) async {
    throw Exception('网页端不支持下载安装 APK。');
  }

  /// Web 端不下载安装包：占用恒为 0。
  Future<int> downloadedUpdatesBytes() async => 0;

  /// Web 端没有安装包可清理：空操作。
  Future<int> clearDownloadedUpdates() async => 0;
}
