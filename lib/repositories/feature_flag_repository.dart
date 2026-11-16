import '../models/remote_feature_flags.dart';
import '../services/dev_mode_service.dart';
import '../services/remote_content_service.dart';

/// 云端功能开关的读取与进程内缓存。
///
/// 与 [RemoteContentService] 的分工：那里只管「远端有什么」，这里管「多久读一次」。
/// 开关决定的是审核中功能是否可见，默认全关（fail-closed），拉取失败也维持关闭。
class FeatureFlagRepository {
  FeatureFlagRepository(this._remote, {DevModeService? devMode})
    : _devMode = devMode;

  final RemoteContentService _remote;

  /// 开发模式：按功能覆盖云端开关（见 [DevModeService]）。
  final DevModeService? _devMode;

  /// 缓存窗口：一次冷启动里备份页可能被反复打开，10 分钟内复用同一份结果；
  /// 审核通过后用户重新打开页面就能拿到新开关，不必等到重装。
  static const _cacheTtl = Duration(minutes: 10);

  RemoteFeatureFlags? _cached;
  DateTime? _cachedAt;
  Future<RemoteFeatureFlags>? _inFlight;

  /// 云端原值，不含开发模式覆盖。
  ///
  /// 开发模式面板要展示「云端：开启 / 关闭」，必须拿到这一份，
  /// 否则覆盖后的值会被当成云端配置，越看越糊涂。
  Future<RemoteFeatureFlags> loadCloud({bool force = false}) async {
    final cached = _cached;
    final cachedAt = _cachedAt;
    if (!force &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheTtl) {
      return cached;
    }
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final request = _remote.fetchFeatureFlags();
    _inFlight = request;
    try {
      final flags = await request;
      _cached = flags;
      _cachedAt = DateTime.now();
      return flags;
    } finally {
      _inFlight = null;
    }
  }

  /// 实际生效的开关：云端原值叠加开发模式覆盖。
  ///
  /// 拉取 / 解析失败按 [RemoteFeatureFlags.disabled] 处理。
  /// [force] 供主动刷新使用：忽略缓存重新拉取（并发请求仍共享同一发）。
  Future<RemoteFeatureFlags> load({bool force = false}) async {
    final cloud = await loadCloud(force: force);
    final devMode = _devMode;
    if (devMode == null || !devMode.hasOverrides) return cloud;
    return cloud.withOverrides(devMode.overrides);
  }
}
