import 'package:flutter/foundation.dart';

import '../models/remote_notice.dart';
import '../models/update_progress.dart';
import '../repositories/notice_repository.dart';
import '../repositories/update_repository.dart';
import '../services/update_progress_tracker.dart';
import 'view_model.dart';

/// 更新提示与公告的编排：什么时候去拉、要不要展示、展示过之后记什么。
///
/// 一条明确的边界：**自动检查全程静默**——拉不到、解析不出、没有新内容，都只是
/// "没有内容"，不抛异常、不产生任何用户可见的反馈。只有用户主动点「立即更新」
/// 时失败原因才会回显，因为那是一次用户明确发起的操作。
class NoticeViewModel extends ViewModel {
  NoticeViewModel(this._notices, this._updates) : super([]);

  /// 回到前台时，距上次检查超过这个时长才重新检查。
  static const resumeTtl = Duration(minutes: 30);

  /// 只校验"还有没有可用更新"的最小间隔：避免频繁切换页面时反复请求。
  static const availableCheckInterval = Duration(seconds: 5);

  final NoticeRepository _notices;
  final UpdateRepository _updates;

  /// 待展示的更新；null 表示没有。
  RemoteUpdate? pendingUpdate;

  /// 更新弹窗是否正在展示。
  ///
  /// 「启动 / 状态变化自动提示」（root_page）与「发现新版本」胶囊（login_page）是
  /// **两个独立的入口**：各自判断"该不该弹"就够了，但缺一把共同的锁时两者会各弹
  /// 一次、叠成两层同名弹窗。这里提供两处共用的展示权：抢占失败就直接跳过。
  bool updatePromptShowing = false;

  /// 尝试抢占更新弹窗的展示权；返回 false 表示已经有一个在展示，调用方应跳过。
  bool beginUpdatePrompt() {
    if (updatePromptShowing) return false;
    updatePromptShowing = true;
    return true;
  }

  /// 弹窗关闭后释放展示权。
  void endUpdatePrompt() {
    updatePromptShowing = false;
  }

  /// 当前可用的更新（不看「是否已提示过」），供「有新版本」胶囊入口使用。
  RemoteUpdate? _availableUpdate;

  /// 是否存在比本机新的远端版本；用户装上新版本后（下次检查）自然消失。
  RemoteUpdate? get availableUpdate => _availableUpdate;

  /// 待展示的公告；空列表表示没有。
  List<RemoteNotice> pendingNotices = const [];

  /// 是否正在下载 / 准备安装。
  bool isInstalling = false;

  /// 下载进度（含速度）；null 表示未开始或总量未知（界面回退到不确定进度）。
  final ValueNotifier<UpdateProgress?> downloadProgress =
      ValueNotifier<UpdateProgress?>(null);

  /// 安装过程的提示文案；只在用户主动更新后产生。
  String? installMessage;

  @override
  void dispose() {
    downloadProgress.dispose();
    super.dispose();
  }

  /// 是否有需要展示的内容。
  bool get hasPending => pendingUpdate != null || pendingNotices.isNotEmpty;

  /// 当前平台是否支持下载安装 APK。
  bool get canInstall => _updates.shouldShowApkUpdate;

  /// 是否检查并提示「应用有新版本」。
  ///
  /// Web 端没有"安装新版本"这回事——刷新页面就是最新的。若照样去比对版本号，
  /// 就会弹出一个「立即更新」点了也装不了的更新弹窗（以及右上角胶囊），
  /// 因此 Web 端既不检查也不提示；公告与 Android 端行为不受影响。
  bool get checksForUpdates => _updates.shouldShowApkUpdate;

  DateTime? _lastCheckedAt;
  DateTime? _lastAvailableCheckAt;

  /// 自动检查更新与公告；**永不抛异常**。
  ///
  /// [ttl] 是两次检查之间的最小间隔，默认 [resumeTtl]（回到前台时用）；
  /// 启动时传 [Duration.zero] 强制检查一次。
  Future<void> refreshIfStale({Duration ttl = resumeTtl}) async {
    final now = DateTime.now();
    final last = _lastCheckedAt;
    if (ttl > Duration.zero && last != null && now.difference(last) < ttl) {
      return;
    }
    _lastCheckedAt = now;

    RemoteUpdate? update;
    RemoteUpdate? available;
    List<RemoteNotice> notices = const [];
    try {
      // 两个接口彼此独立、也各自独立失败：更新拿不到不影响公告，反之亦然。
      // 不支持安装新版本的平台（Web）连请求都不发：省一次网络，也不会有
      // "有更新但装不了"的提示。
      if (checksForUpdates) {
        // 「要不要弹更新」与「要不要亮胶囊」读的是同一份 package_info.json：
        // 仓储层对这份数据做了 30 秒的进程内去重（并发调用也会合并），
        // 所以下面两行合计只会真正发一次请求。
        available = await _notices.availableUpdate();
        update = await _notices.pendingUpdate();
      }
      notices = await _notices.pendingNotices();
    } catch (_) {
      // 兜底：连仓储都出错时保持"无内容"。
      update = null;
      available = null;
      notices = const [];
    }
    if (isDisposed) return;
    pendingUpdate = update;
    _availableUpdate = available;
    pendingNotices = notices;
    notifyListeners();
  }

  /// 更新弹窗展示完毕：清空待展示状态，并记下"这一版已提示过"。
  Future<void> markUpdateShown() async {
    final update = pendingUpdate;
    pendingUpdate = null;
    notifyListeners();
    if (update != null) await _notices.markUpdatePrompted(update);
  }

  /// 公告弹窗展示完毕：清空，并记下这些公告已读。
  Future<void> markNoticesShown() async {
    final notices = pendingNotices;
    pendingNotices = const [];
    notifyListeners();
    await _notices.markNoticesSeen(notices);
  }

  /// 只校验"还有没有可用更新"，不动公告、也不改 [pendingUpdate] 的展示逻辑。
  ///
  /// 「有新版本」胶囊的原则是：**只要它可能出现在用户眼前，这次显示就必须
  /// 校验它是否仍然成立**。用户装完新版本回到应用时，[refreshIfStale] 会被
  /// [resumeTtl] 直接跳过，胶囊就会一直挂着；这里单独走一次轻量校验，让它在
  /// 版本追上远端的那一刻立刻消失。
  ///
  /// 拉取失败时**保持原值**：网络问题不构成"已经更新"，不能据此隐藏胶囊。
  /// [force] 用于页面刚进入时（跳过节流，真实反映当前状态）。
  Future<void> refreshAvailableUpdate({bool force = false}) async {
    if (isDisposed) return;
    // Web 端不参与更新提示：保持"没有可用更新"，也不需要为此发请求。
    if (!checksForUpdates) {
      _availableUpdate = null;
      pendingUpdate = null;
      return;
    }
    final now = DateTime.now();
    final last = _lastAvailableCheckAt;
    if (!force &&
        last != null &&
        now.difference(last) < availableCheckInterval) {
      return;
    }
    _lastAvailableCheckAt = now;

    RemoteUpdate? available;
    try {
      available = await _notices.availableUpdate();
    } catch (_) {
      return;
    }
    if (isDisposed) return;
    _availableUpdate = available;
    if (available == null) {
      // 远端已经不比本机新（用户装上了新版本、或远端撤回了这一版）：
      // 待提示状态一并作废，免得之后又弹一个"已经装好的版本"的更新弹窗。
      pendingUpdate = null;
    }
    notifyListeners();
  }

  /// 用户主动点「立即更新」：这一步的失败**会**回显。
  ///
  /// 更新弹窗展示过之后 [pendingUpdate] 已被清空，此时从「有新版本」胶囊
  /// 再次打开弹窗仍要能安装，因此回退到 [availableUpdate]。
  Future<String> installPendingUpdate() async {
    final update = pendingUpdate ?? _availableUpdate;
    if (update == null || isInstalling) return '';
    isInstalling = true;
    installMessage = null;
    downloadProgress.value = null;
    // 统一用 tracker 把裸字节回调转成带速度的进度快照（更新弹窗 / 胶囊共用）。
    final tracker = UpdateProgressTracker(
      onProgress: (progress) => downloadProgress.value = progress,
    );
    notifyListeners();
    try {
      final preparation = await _updates.prepareUpdateDownload(update.version);
      final message = preparation.canDownloadAndInstall
          ? await _updates.downloadAndOpenUpdateApk(
              update.version,
              preparation.downloadDirectoryPath!,
              downloadUrl: update.downloadUrl,
              versionCode: update.versionCode,
              expectedSha256: update.sha256,
              onProgress: tracker.update,
            )
          : preparation.message;
      installMessage = message;
      return message;
    } catch (error) {
      final message = error.toString().replaceFirst('Exception: ', '');
      installMessage = message;
      return message;
    } finally {
      isInstalling = false;
      downloadProgress.value = null;
      notifyListeners();
    }
  }
}
