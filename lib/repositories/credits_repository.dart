import '../models/app_credits.dart';
import '../services/remote_content_service.dart';

/// 感谢名单的读取与进程内缓存。
///
/// 与 [RemoteContentService] 的分工同常用链接表：那里只管「远端有什么」，
/// 这里管「多久读一次、拿不到怎么办」。拉取失败一律由远端层回落到
/// [AppCreditsCatalog.builtIn]，这里不会往上抛异常，也不产生任何用户可见的
/// 错误——「关于」弹窗照常打开，名单照常完整。
class CreditsRepository {
  CreditsRepository(this._remote);

  final RemoteContentService _remote;

  /// 名单以天为单位才会变，10 分钟足够；用户改完云端 JSON 后重新打开「关于」
  /// （缓存过期后）就能看到新名单，不必等重装。
  static const _cacheTtl = Duration(minutes: 10);

  AppCreditsCatalog? _cached;
  DateTime? _cachedAt;
  Future<AppCreditsCatalog>? _inFlight;

  /// 上一次拿到的名单；没拉过（或还在拉第一次）时为 null。
  ///
  /// 界面启动时先用它同步渲染，避免「先显示内置名单、再跳成云端名单」的闪烁。
  AppCreditsCatalog? get cached => _cached;

  /// 读取名单。拉取 / 解析失败一律返回内置名单。
  ///
  /// [force] 供主动刷新使用：忽略缓存重新拉取（并发请求仍共享同一发）。
  Future<AppCreditsCatalog> load({bool force = false}) async {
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

    final request = _remote.fetchCredits();
    _inFlight = request;
    try {
      final catalog = await request;
      _cached = catalog;
      _cachedAt = DateTime.now();
      return catalog;
    } finally {
      _inFlight = null;
    }
  }
}
