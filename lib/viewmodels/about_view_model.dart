import 'view_model.dart';
import '../models/remote_notice.dart';
import '../repositories/notice_repository.dart';
import '../repositories/update_repository.dart';

/// 「关于」页里的更新检查：只回答"远端是什么版本、本机要不要更新"。
///
/// 刻意**不做下载**：下载与安装统一由更新弹窗承担（见
/// `NoticeViewModel.installPendingUpdate`）。关于页不自己维护一套进度与安装文案，
/// 那会和更新弹窗分叉；这里检查到有更新就把它交回调用方，由调用方拉起
/// [showAppUpdatePrompt] 那一个统一的更新弹窗（直接叠在关于页上，不必退出本页）。
class AboutViewModel extends ViewModel {
  AboutViewModel(this._updates, this._notices) : super([]);
  final UpdateRepository _updates;
  final NoticeRepository _notices;

  bool isCheckingUpdate = false;
  String? updateMessage;

  /// 最近一次检查拿到的远端版本号（形如 `v1.1.9-10112`）。
  ///
  /// 写法与本机那行（`v1.1.8-10111`）一致：版本名与构建号之间都用 `-`，
  /// 两行并排时分隔符与位数对齐，谁高谁低一眼可辨。
  ///
  /// null 表示还没检查过、或这次没取到远端——界面据此显示 / 隐藏「远端版本」
  /// 这一项。与本机版本并列展示，是为了能一眼看出"远端指针到底是多少"，
  /// 排查「为什么没提示更新」时不必再去抓包或改 hosts 试。
  String? remoteVersionLabel;

  bool get shouldShowApkUpdate => _updates.shouldShowApkUpdate;
  Future<String> localVersion() => _updates.localVersion();

  /// 检查远端版本：有比本机新的版本就返回它（含更新说明），否则返回 null。
  ///
  /// 无论有没有更新，检查到的远端版本都会写进 [remoteVersionLabel]、结论写进
  /// [updateMessage]——取不到远端时两者都清空，不沿用上一次的结果，免得界面上
  /// 显示一个并不是这次拿到的版本号。
  Future<RemoteUpdate?> checkForUpdate() async {
    if (isCheckingUpdate) return null;
    isCheckingUpdate = true;
    updateMessage = null;
    remoteVersionLabel = null;
    notifyListeners();
    try {
      // 用户主动点的「检查更新」：绕过仓储层的短期去重，要现在这一刻的结果。
      final remote = await _notices.remoteUpdate(force: true);
      remoteVersionLabel = _formatRemoteVersion(
        remote?.version,
        remote?.versionCode,
      );
      if (remote == null) {
        updateMessage = '未能获取远端版本信息，请检查网络后重试。';
        return null;
      }
      if (!await _notices.hasNewerVersion(remote)) {
        updateMessage = '当前已是最新版本：${await localVersion()}';
        return null;
      }
      updateMessage = '检测到新版本：${remote.version}';
      return remote;
    } catch (error) {
      updateMessage = error.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      isCheckingUpdate = false;
      notifyListeners();
    }
  }

  /// 把远端版本名与构建号拼成一行；拿不到版本名就返回 null。
  static String? _formatRemoteVersion(String? version, int? code) {
    if (version == null || version.isEmpty) return null;
    if (code == null) return version;
    // 远端版本名里已经带了这个构建号（例如 `v1.1.9-10112`）就不重复追加。
    if (version.contains('$code')) return version;
    return '$version-$code';
  }
}
