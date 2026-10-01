import 'package:flutter/foundation.dart';

import 'view_model.dart';
import '../repositories/update_repository.dart';

class AboutViewModel extends ViewModel {
  AboutViewModel(this._updates) : super([]);
  final UpdateRepository _updates;
  bool isCheckingUpdate = false;
  bool isDownloadingUpdate = false;
  String? updateMessage;

  /// 下载进度（0..1）；null 表示未下载或总量未知。
  final ValueNotifier<double?> downloadProgress = ValueNotifier<double?>(null);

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
          notifyListeners();
          final message = await _updates.downloadAndOpenUpdateApk(
            result.remoteVersion!,
            preparation.downloadDirectoryPath!,
            downloadUrl: result.remoteDownloadUrl,
            versionCode: result.remoteVersionCode,
            expectedSha256: result.remoteSha256,
            onProgress: (received, total) {
              downloadProgress.value = (total != null && total > 0)
                  ? received / total
                  : null;
            },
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
