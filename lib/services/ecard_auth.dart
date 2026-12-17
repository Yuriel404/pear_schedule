import 'diagnostic_sink.dart';
import 'njust_session.dart';
import 'session_persistence.dart';

/// 一卡通业务异常。`message` 直接给用户看。
///
/// 名称沿用宿舍电费功能，电费与校园卡余额都通过它对外报错。
class DormEnergyException implements Exception {
  const DormEnergyException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一卡通（ecard）静默换票：复用统一身份认证会话里的 `CASTGC`
/// 换出 `synjones-auth`，供电费查询与校园卡余额等一卡通业务共用。
///
/// 链路与踩坑见 `docs/一卡通电费查询设计.md`。
class EcardAuthSession {
  EcardAuthSession({
    required SessionPersistence sessionPersistence,
    NjustSession? session,
    DiagnosticSink? diagnostics,
  }) : _persistence = sessionPersistence,
       _session = session ?? NjustSession(diagnostics: diagnostics),
       _diagnostics = diagnostics;

  static const String ecardHost = 'ecard.njust.edu.cn';
  static const String ecardOrigin = 'http://ecard.njust.edu.cn';

  /// 换 ecard 票据专用 service。协议必须是 http，`targetUrl` 指向 plat-pc。
  static const String _berserkerService =
      '$ecardOrigin/berserker-auth/cas/login/wisedu'
      '?targetUrl=$ecardOrigin/plat-pc?name=loginTransit';

  final SessionPersistence _persistence;
  final NjustSession _session;
  final DiagnosticSink? _diagnostics;

  String? _token;

  /// 已换出的 `synjones-auth`。只在实例内复用：服务端同一账号只保留一个
  /// 活跃会话，落盘复用会让用户浏览器里的会话被反复顶掉。
  bool get hasToken => _token != null;

  /// 丢弃本实例的票据，下次调用重新换。
  void resetToken() => _token = null;

  Uri _casEntry() => Uri.https('ids.njust.edu.cn', '/authserver', {
    'service': _berserkerService,
  });

  /// 用会话里的 `CASTGC` 换出 `synjones-auth`。
  ///
  /// 两个必须处理的细节：
  /// 1. CAS 回跳的 Location 写的是 https，但 ecard 的 443 从校外不可达，
  ///    必须手动改写回 http，否则整条链断在最后一步。
  /// 2. 最终票据在落地地址的查询串里，不在响应头或 Cookie 里。
  Future<String> ensureToken() async {
    final cached = _token;
    if (cached != null && cached.isNotEmpty) return cached;

    final saved = await _persistence.read();
    if (saved != null) {
      _session.importSessionCookies(saved.cookies);
    }

    var uri = _casEntry();
    String? token;
    for (var hop = 0; hop < 8; hop += 1) {
      final response = await _session.get(
        uri,
        followRedirects: false,
        label: '一卡通换票',
      );
      final location = response.headers['location'];
      final isRedirect =
          response.statusCode >= 300 && response.statusCode < 400;
      if (!isRedirect || location == null || location.isEmpty) {
        token = uri.queryParameters['synjones-auth'];
        break;
      }
      var next = uri.resolve(location);
      if (next.host == ecardHost && next.scheme == 'https') {
        next = next.replace(scheme: 'http');
      }
      uri = next;
    }

    if (token == null || token.isEmpty) {
      _diagnostics?.add(
        step: '一卡通换票',
        detail: '没有拿到 synjones-auth',
        isError: true,
      );
      throw const DormEnergyException('无法连接一卡通，请先登录统一身份认证后重试');
    }
    _token = token;
    _diagnostics?.add(step: '一卡通换票', detail: '成功');
    return token;
  }
}
