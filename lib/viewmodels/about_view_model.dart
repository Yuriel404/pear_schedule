import 'view_model.dart';
import '../repositories/update_repository.dart';

class AboutViewModel extends ViewModel {
  AboutViewModel(this._updates) : super([]);
  final UpdateRepository _updates;
  bool isCheckingUpdate = false;
  bool isDownloadingUpdate = false;
  String? updateMessage;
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
          notifyListeners();
          final message = await _updates.downloadAndOpenUpdateApk(
            result.remoteVersion!,
            preparation.downloadDirectoryPath!,
          );
          updateMessage = '${result.message}\n$message';
        }
      }
    } catch (error) {
      updateMessage = error.toString().replaceFirst('Exception: ', '');
    } finally {
      isCheckingUpdate = false;
      isDownloadingUpdate = false;
      notifyListeners();
    }
  }
}
