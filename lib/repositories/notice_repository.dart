import 'dart:convert';

import '../models/app_version.dart';
import '../models/remote_notice.dart';
import '../services/app_metadata_service.dart';
import '../services/preferences_service.dart';
import '../services/remote_content_service.dart';
import '../services/server_clock.dart';

/// 决定「这次到底要不要给用户看东西」。
///
/// 服务层只负责"远端有什么"，这里负责"该不该展示"：把远端内容与本机状态
/// （当前版本、已经提示过的版本、已经读过的公告）对一遍，只挑出真正需要展示的。
///
/// 与 [RemoteContentService] 一样，**任何一步取不到数据都视为「没有内容」**，
/// 返回空结果而不是报错——调用方拿不到东西就什么都不做。
class NoticeRepository {
  NoticeRepository(
    this._remote,
    this._metadata,
    this._storage, {
    ServerClock? clock,
  }) : _clock = clock;

  /// 已经提示过的版本号（已规范化，不含前导 `v`）。
  static const _promptedVersionKey = 'prompted_update_version';

  /// 已经展示过的公告 id。
  static const _seenNoticeIdsKey = 'seen_notice_ids';

  /// 「接收测试版」开关的存储键；与 [SettingsRepository] 保持一致。
  static const _receiveBetaUpdatesKey = 'receive_beta_updates';

  /// 记住的已读公告上限。
  ///
  /// 一条 id 约 25–30 字节（形如 `2026-09-29-v1.1.7`），500 条的 JSON 约 15 KB：
  /// 相对「历史公告的 id 被挤出记录后又弹一次」的困扰，这点空间不值得省。
  /// 保留上限只是为了异常数据（例如远端被塞进上万条公告）不至于把存储撑大。
  static const _seenNoticeLimit = 500;

  final RemoteContentService _remote;
  final AppMetadataService _metadata;
  final PreferencesService _storage;

  /// 服务器时间校准；为空时按设备时间判断（与加入校准前行为一致）。
  final ServerClock? _clock;

  /// 更新信息的**进程内去重窗口**。
  ///
  /// 见 [remoteUpdate]：一次冷启动里同一份 `package_info.json` 会被问三遍
  /// （弹窗判断、胶囊判断、进「个人」页再核对一次），30 秒足够把它们并成一次，
  /// 又短到不影响"用户装完新版本回来时胶囊该消失"。
  static const _updateCacheTtl = Duration(seconds: 30);

  /// 上一次读取的结果；`null` 也可能是"有效答案"（拉取失败），所以另存时间戳。
  RemoteUpdate? _cachedUpdate;
  DateTime? _cachedUpdateAt;

  /// 正在路上的那次请求：并发调用共享它，避免同时打两发。
  Future<RemoteUpdate?>? _updateInFlight;

  /// 远端当前的更新信息（**不比较本机版本**，也不看是否已提示过）。
  ///
  /// 供「关于 → 检查更新」这种"只想知道远端是多少"的入口使用：无论远端比本机
  /// 新不新都返回它，拉取 / 解析失败才返回 null。
  ///
  /// [_updateCacheTtl] 内只真正拉一次：弹窗判断（[pendingUpdate]）与胶囊判断
  /// （[availableUpdate]）读的是**同一份 JSON**，过去各自发一次、还彼此串行，
  /// 白白多两个往返。这里只抹平"同一屏 / 相邻操作"里的重复，不是业务缓存——
  /// 用户装完新版本回来时早已超出这个窗口，判断结果依旧按真实数据来。
  ///
  /// [force] 供「关于 → 检查更新」这种**用户主动发起**的入口使用：它要的是
  /// "现在远端到底是什么"，不能拿刚缓存过的结果糊弄；此时若已有请求在路上，
  /// 仍然复用它（没必要并发打两发）。
  Future<RemoteUpdate?> remoteUpdate({bool force = false}) async {
    final cachedAt = _cachedUpdateAt;
    if (!force &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _updateCacheTtl) {
      return _cachedUpdate;
    }
    final inFlight = _updateInFlight;
    if (inFlight != null) return inFlight;

    // fetchUpdate 内部把异常都吃掉了，这里不必再包一层 try/catch；
    // 失败同样算这一小段时间的"答案"，避免抖动时被反复重试。
    final request = _remote.fetchUpdate();
    _updateInFlight = request;
    try {
      final update = await request;
      _cachedUpdate = update;
      _cachedUpdateAt = DateTime.now();
      return update;
    } finally {
      _updateInFlight = null;
    }
  }

  /// 当前是否存在比本机新的远端版本（**不看**「是否已提示过」）。
  ///
  /// 供「有新版本」胶囊入口使用：用户关掉更新弹窗、点了「以后再说」都不影响
  /// 胶囊显示——它要等到用户真正装上新版本（下次启动时本机版本 ≥ 远端）
  /// 才会消失。返回 null 的情形与 [pendingUpdate] 相同（拉取失败、无新版本等）。
  Future<RemoteUpdate?> availableUpdate() async {
    final update = await remoteUpdate();
    if (update == null) return null;

    // 先判断本机是否确实落后于远端（优先 versionCode，回退版本名）。
    if (!await hasNewerVersion(update)) return null;

    // 测试版（灰度）更新只推给开启了「接收测试版」的客户端：其余客户端当作
    // 没有更新，直到远端撤下测试标记。
    if (update.test && !_receiveBetaUpdates()) return null;
    return update;
  }

  /// 本机版本是否落后于 [update]：优先 versionCode，其次版本名。
  ///
  /// 对外开放：「关于 → 检查更新」拿到远端信息后用**同一套口径**判断要不要提示，
  /// 避免"胶囊说有更新、关于说已是最新"这种两处结论打架。
  Future<bool> hasNewerVersion(RemoteUpdate update) async {
    final remoteCode = update.versionCode;
    if (remoteCode != null) {
      final localCode = await _localBuildNumber();
      if (localCode != null) return remoteCode > localCode;
    }
    // 拿不到本机版本就不提示：宁可漏报，也不要拿一个猜出来的版本去比。
    final localVersion = await _localVersion();
    if (localVersion == null) return false;
    return compareAppVersions(update.version, localVersion) > 0;
  }

  /// 是否已开启「接收测试版」。直接读底层偏好键，键名与 [SettingsRepository] 一致。
  bool _receiveBetaUpdates() {
    try {
      return _storage.getBool(_receiveBetaUpdatesKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 待提示的更新。
  ///
  /// 返回 null 的所有情形（都走"无操作"）：拉取失败、解析失败、远端不比本机新、
  /// 这一版已经提示过、或本机版本号拿不到。
  Future<RemoteUpdate?> pendingUpdate() async {
    final update = await availableUpdate();
    if (update == null) return null;

    final prompted = _readPromptedVersion();
    return prompted == normalizeAppVersion(update.version) ? null : update;
  }

  /// 还没给用户看过、且此刻适用于本机版本与投放时间窗的公告；
  /// 拉取失败或没有新公告时返回空列表。
  Future<List<RemoteNotice>> pendingNotices() async {
    final notices = await _remote.fetchNotices();
    if (notices.isEmpty) return const [];
    final seen = _readSeenNoticeIds();
    // 分版本投放与定时投放都只能由客户端判断：远端是同一个静态 JSON，
    // 既不区分请求方版本，也不会到点自己改内容。
    // 注意被版本或时间挡掉的公告不会进入 [markNoticesSeen]：用户升级到适用
    // 版本、或等到生效时刻后再检查时，仍然能看到。
    final localVersion = await _localVersion();
    // 用校准后的"现在"判断时间窗：这次请求本身刚把 CDN 的 `Date` 交给我们，所以
    // 同一次启动的首轮判断就已经是校准过的（拿不到 `Date` 时退化为设备时间）。
    final now = _clock?.now() ?? DateTime.now();
    return [
      for (final notice in notices)
        if (!seen.contains(notice.id) &&
            notice.appliesToVersion(localVersion) &&
            notice.isActiveAt(now))
          notice,
    ];
  }

  /// 记下"这一版已经提示过"，下次不再重复打扰。
  Future<void> markUpdatePrompted(RemoteUpdate update) async {
    try {
      final prefs = await _storage.open();
      await prefs.setString(
        _promptedVersionKey,
        normalizeAppVersion(update.version),
      );
    } catch (_) {
      // 记不上就算了：下次最多再提示一遍，不影响功能。
    }
  }

  /// 记下"这些公告已经看过"。
  Future<void> markNoticesSeen(List<RemoteNotice> notices) async {
    if (notices.isEmpty) return;
    try {
      final prefs = await _storage.open();
      final merged = <String>{
        ..._readSeenNoticeIds(),
        for (final notice in notices) notice.id,
      }.toList();
      // 只保留最近的一批，防止这个键随版本迭代无限膨胀。
      final kept = merged.length > _seenNoticeLimit
          ? merged.sublist(merged.length - _seenNoticeLimit)
          : merged;
      await prefs.setString(_seenNoticeIdsKey, jsonEncode(kept));
    } catch (_) {
      // 同上：记不上不影响本次展示。
    }
  }

  Future<String?> _localVersion() async {
    try {
      final version = (await _metadata.localVersion()).trim();
      return version.isEmpty ? null : version;
    } catch (_) {
      // 某些平台/测试宿主拿不到 PackageInfo，这时按"不提示"处理。
      return null;
    }
  }

  /// 本机构建号；拿不到时返回 null（调用方回退版本名比较）。
  Future<int?> _localBuildNumber() async {
    try {
      return await _metadata.localBuildNumber();
    } catch (_) {
      return null;
    }
  }

  String? _readPromptedVersion() {
    try {
      final raw = _storage.getString(_promptedVersionKey);
      return raw == null || raw.isEmpty ? null : raw;
    } catch (_) {
      return null;
    }
  }

  Set<String> _readSeenNoticeIds() {
    try {
      final raw = _storage.getString(_seenNoticeIdsKey);
      if (raw == null || raw.isEmpty) return <String>{};
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>{};
      return {for (final item in decoded) item.toString()};
    } catch (_) {
      // 存储内容损坏时当作"没看过"处理：最多多展示一次，不会崩。
      return <String>{};
    }
  }
}
