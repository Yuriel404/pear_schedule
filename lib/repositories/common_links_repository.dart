import '../models/common_links.dart';
import '../services/remote_content_service.dart';
import 'remote_content_cache.dart';

/// 常用链接表的读取与进程内缓存。
///
/// 与 [RemoteContentService] 的分工：那里只管「远端有什么」，这里管「多久读一次、
/// 拿不到怎么办」。与其他远端内容一样静默失败——拉不到就用 [CommonLinksCatalog.builtIn]，
/// 页面照常可用，不产生任何用户可见的错误。
class CommonLinksRepository {
  CommonLinksRepository(this._remote);

  final RemoteContentService _remote;

  /// 一次冷启动里这个页面可能被反复打开，10 分钟内复用同一份结果；
  /// 用户改完云端 JSON 重新进入页面就能拿到新表（缓存过期后），不必等到重装。
  static const _cacheTtl = Duration(minutes: 10);

  /// 缓存窗口与「进行中请求合并」的实现见 [RemoteContentCache]。
  late final _cache = RemoteContentCache<CommonLinksCatalog>(
    ttl: _cacheTtl,
    fetch: _remote.fetchCommonLinks,
  );

  /// 读取链接表。拉取 / 解析失败一律返回内置表。
  ///
  /// [force] 供主动刷新使用：忽略缓存重新拉取（并发请求仍共享同一发）。
  Future<CommonLinksCatalog> load({bool force = false}) =>
      _cache.load(force: force);
}
