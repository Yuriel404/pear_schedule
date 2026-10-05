import 'package:flutter/foundation.dart';

import 'view_model.dart';
import '../models/update_progress.dart';
import '../repositories/update_repository.dart';
import '../services/update_progress_tracker.dart';

class AboutViewModel extends ViewModel {
  AboutViewModel(this._updates) : super([]);
  final UpdateRepository _updates;
  bool isCheckingUpdate = false;
  bool isDownloadingUpdate = false;
  String? updateMessage;

  /// 下载进度（含速度）；null 表示未开始或总量未知。
  final ValueNotifier<UpdateProgress?> downloadProgress =
      ValueNotifier<UpdateProgress?>(null);

  @override
  void dispose() {
    downloadProgress.dispose();
    super.dispose();
  }

  bool get shouldShowApkUpdate => _updates.shouldShowApkUpdate;
  Future<String> localVersion() => _updates.localVersion();
  Future<void> checkAndInstall(String localVersion) async {
    if (isCheckingUpdate || isDownloadingUpdate) return;
    isCheckingUpdate = true;
    updateMessage = null;
    notifyListeners();
    try {
      final result = await _updates.checkVersionUpdate(localVersion);
      updateMessage = result.message;
      if (result.hasUpdate && result.remoteVersion != null) {
        final preparation = await _updates.prepareUpdateDownload(
          result.remoteVersion!,
        );
        updateMessage = '${result.message}\n${preparation.message}';
        if (preparation.canDownloadAndInstall) {
          isCheckingUpdate = false;
          isDownloadingUpdate = true;
          downloadProgress.value = null;
          final tracker = UpdateProgressTracker(
            onProgress: (progress) => downloadProgress.value = progress,
          );
          notifyListeners();
          final message = await _updates.downloadAndOpenUpdateApk(
            result.remoteVersion!,
            preparation.downloadDirectoryPath!,
            downloadUrl: result.remoteDownloadUrl,
            versionCode: result.remoteVersionCode,
            expectedSha256: result.remoteSha256,
            onProgress: tracker.update,
          );
          updateMessage = '${result.message}\n$message';
        }
      }
    } catch (error) {
      updateMessage = error.toString().replaceFirst('Exception: ', '');
    } finally {
      isCheckingUpdate = false;
      isDownloadingUpdate = false;
      downloadProgress.value = null;
      notifyListeners();
    }
  }
}
