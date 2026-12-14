import 'dart:io';

/// 每个 HTTP 会话独立保存 Cookie，按域名、路径、HTTPS 和有效期发送。
class SessionCookieJar {
  final Map<String, _ScopedCookie> _cookies = {};

  void store(Uri origin, Iterable<Cookie> cookies) {
    for (final cookie in cookies) {
      final hostOnly = cookie.domain == null || cookie.domain!.isEmpty;
      final domain = hostOnly
          ? origin.host.toLowerCase()
          : cookie.domain!.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
      if (origin.host != domain && !origin.host.endsWith('.$domain')) continue;
      final lastSlash = origin.path.lastIndexOf('/');
      final defaultPath = lastSlash <= 0
          ? '/'
          : origin.path.substring(0, lastSlash);
      final path = cookie.path?.startsWith('/') == true
          ? cookie.path!
          : defaultPath;
      final expires = cookie.maxAge == null
          ? cookie.expires
          : DateTime.now().add(Duration(seconds: cookie.maxAge!));
      _cookies['$domain|$path|${cookie.name}'] = _ScopedCookie(
        cookie,
        domain,
        path,
        hostOnly,
        expires,
      );
    }
  }

  List<Cookie> forUri(Uri uri) {
    final now = DateTime.now();
    _cookies.removeWhere(
      (_, c) => c.expires != null && !c.expires!.isAfter(now),
    );
    final path = uri.path.isEmpty ? '/' : uri.path;
    final matching =
        _cookies.values
            .where(
              (c) =>
                  (uri.host == c.domain ||
                      (!c.hostOnly && uri.host.endsWith('.${c.domain}'))) &&
                  (path == c.path ||
                      (path.startsWith(c.path) &&
                          (c.path.endsWith('/') ||
                              path
                                  .substring(c.path.length)
                                  .startsWith('/')))) &&
                  (!c.cookie.secure || uri.scheme == 'https'),
            )
            .toList()
          ..sort((a, b) => b.path.length.compareTo(a.path.length));
    return matching.map((c) => c.cookie).toList();
  }

  bool get hasSession => hasCookie('JSESSIONID');

  /// 是否已有 CASTGC（统一身份认证票据）。
  ///
  /// 有了它以后，各业务系统换 ST、访问业务页可以并发；没有它时所有请求都
  /// 属于登录 / 换票阶段，必须串行。
  bool get hasCastgc => hasCookie('CASTGC');

  /// 指定名称的未过期 Cookie 是否存在且非空。
  bool hasCookie(String name) => _cookies.values.any(
    (c) =>
        c.cookie.name == name &&
        c.cookie.value.isNotEmpty &&
        (c.expires == null || c.expires!.isAfter(DateTime.now())),
  );

  void clear() => _cookies.clear();

  /// 丢掉指定作用域下的 Cookie；[name] 为空时清掉该域全部。
  ///
  /// 用于「服务端已经判这张票失效」的场景：服务端失效不会通知客户端，
  /// 不主动清掉的话，下一轮又会被当成有效会话，永远换不回来。
  void removeFor(Uri uri, {String? name}) {
    final host = uri.host.toLowerCase();
    _cookies.removeWhere((_, scoped) {
      final domainMatch =
          host == scoped.domain ||
          (!scoped.hostOnly && host.endsWith('.${scoped.domain}'));
      if (!domainMatch) return false;
      return name == null || scoped.cookie.name == name;
    });
  }

  /// 导出 Cookie（含作用域信息），用于跨启动复用会话。
  List<Map<String, dynamic>> toJson() => [
    for (final scoped in _cookies.values)
      {
        'name': scoped.cookie.name,
        'value': scoped.cookie.value,
        'domain': scoped.domain,
        'path': scoped.path,
        'hostOnly': scoped.hostOnly,
        'secure': scoped.cookie.secure,
        'httpOnly': scoped.cookie.httpOnly,
        'expires': scoped.expires?.millisecondsSinceEpoch,
      },
  ];

  /// 从 [toJson] 的结果恢复，返回是否恢复了可用的登录会话。
  bool loadFrom(List<Map<String, dynamic>> raw) {
    _cookies.clear();
    for (final item in raw) {
      final name = item['name']?.toString() ?? '';
      final value = item['value']?.toString() ?? '';
      final domain =
          item['domain']
              ?.toString()
              .replaceFirst(RegExp(r'^\.'), '')
              .toLowerCase() ??
          '';
      if (name.isEmpty || domain.isEmpty) continue;
      final path = item['path']?.toString() ?? '/';
      final cookie = Cookie(name, value)
        ..domain = domain
        ..path = path
        ..secure = item['secure'] == true
        ..httpOnly = item['httpOnly'] == true;
      final expiresMillis = (item['expires'] as num?)?.toInt();
      if (expiresMillis != null) {
        cookie.expires = DateTime.fromMillisecondsSinceEpoch(expiresMillis);
      }
      _cookies['$domain|$path|$name'] = _ScopedCookie(
        cookie,
        domain,
        path,
        item['hostOnly'] == true,
        cookie.expires,
      );
    }
    return hasSession;
  }
}

class _ScopedCookie {
  _ScopedCookie(
    this.cookie,
    this.domain,
    this.path,
    this.hostOnly,
    this.expires,
  );
  final Cookie cookie;
  final String domain;
  final String path;
  final bool hostOnly;
  final DateTime? expires;
}
