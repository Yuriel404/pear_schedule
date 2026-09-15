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
  }) async {
    throw Exception('网页端不支持下载安装 APK。');
  }
}
