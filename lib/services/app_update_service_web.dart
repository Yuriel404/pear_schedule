import '../models/update_info.dart';
import 'diagnostic_log.dart';

class AppUpdateService {
  /// Web 端没有 APK 下载流程，诊断日志不参与记录；参数与原生端保持一致，
  /// 这样两端共享的装配代码写法相同。
  const AppUpdateService({DiagnosticLog? diagnostics});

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
