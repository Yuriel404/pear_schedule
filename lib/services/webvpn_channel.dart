import 'webvpn_service.dart';

/// 校内服务的网络通道。
///
/// 学校可能把部分系统限制为仅校园网可达。开启 [webvpn] 后，除统一身份认证
/// （`ids.njust.edu.cn`）以外的校内地址都会被改写成 WebVPN 包装地址，
/// 由 `webvpn.njust.edu.cn` 转发。
///
/// 统一身份认证保持直连的原因：CAS 的 `CASTGC` 落在 `ids.njust.edu.cn` 域，
/// 包装后请求发往 `webvpn.njust.edu.cn`，浏览器与 HttpClient 都不会带这张票。
/// 实测把 `CASTGC` 手工挂到网关域会被网关拒绝（直接 302 到 `/login`）。
/// 所以登录与换票留在直连侧，业务系统的 SSO 由 [casDirectUri] 逐跳中转。
enum NetworkChannel {
  direct('direct', '直连', '直接访问校内地址。校园网内使用，或学校未限制外网访问。'),
  automatic('automatic', '自动', '默认直连；直连失败时自动改经 WebVPN 重试。'),
  webvpn('webvpn', '仅 WebVPN', '所有校内地址都经 WebVPN 转发。外网访问被完全阻断时使用。');

  const NetworkChannel(this.storageValue, this.label, this.description);

  /// 存档值。改动会让旧版本读不到，**顺序与拼写不能改**。
  final String storageValue;

  final String label;

  /// 设置页里显示的一句话说明。
  final String description;

  static NetworkChannel fromStorage(String? raw) {
    for (final channel in NetworkChannel.values) {
      if (channel.storageValue == raw) return channel;
    }
    return NetworkChannel.direct;
  }
}

/// 通道判定与地址改写。
///
/// 只做纯计算，不发请求，便于单元测试。门票的建立与失效重换在
/// `NjustSession` 里做（需要网络能力）。
class WebVpnChannel {
  const WebVpnChannel._();

  static NetworkChannel _mode = NetworkChannel.direct;

  /// 自动模式下已经判定「直连不可用、需要走通道」的主机。
  ///
  /// 进程级：同一台设备在一次运行里只需为每个主机失败一次，不必每个请求都先
  /// 撞一次直连。切换模式或重新登录时清空。
  static final Set<String> _autoFallbackHosts = <String>{};

  static NetworkChannel get mode => _mode;

  /// 自动模式下是否已经发生过回退（用于诊断显示）。
  static Set<String> get autoFallbackHosts =>
      Set<String>.unmodifiable(_autoFallbackHosts);

  static void configure(NetworkChannel mode, {bool resetFallback = true}) {
    _mode = mode;
    if (resetFallback) _autoFallbackHosts.clear();
  }

  /// 该地址是否应当改写成包装地址。
  static bool shouldWrap(Uri uri) {
    if (uri.host == WebVpnService.host) return false;
    // 统一身份认证必须直连，见 [NetworkChannel] 的说明。
    if (uri.host == WebVpnService.idsHost) return false;
    if (!isSchoolHost(uri.host)) return false;
    switch (_mode) {
      case NetworkChannel.direct:
        return false;
      case NetworkChannel.webvpn:
        return true;
      case NetworkChannel.automatic:
        return _autoFallbackHosts.contains(uri.host.toLowerCase());
    }
  }

  /// 是否属于学校域名或校内地址段。
  ///
  /// 只认 `njust.edu.cn` 与其子域、`202.119.0.0/16`。仓库自己的 CDN
  /// （`course-cdn.njust.store`）不在其中，不会被误包装。
  static bool isSchoolHost(String host) {
    final normalized = host.toLowerCase();
    if (normalized == 'njust.edu.cn') return true;
    if (normalized.endsWith('.njust.edu.cn')) return true;
    return RegExp(r'^202\.119\.\d{1,3}\.\d{1,3}$').hasMatch(normalized);
  }

  /// 逻辑地址 → 实际发出去的地址。不需要包装时原样返回。
  ///
  /// 幂等：已经是网关地址的输入不会被二次包装。
  static Uri wireUri(Uri uri) {
    if (!shouldWrap(uri)) return uri;
    final converted = WebVpnService.convert(uri.toString());
    return converted == null ? uri : Uri.parse(converted);
  }

  /// 请求实际要发到哪个地址。
  ///
  /// [bypass] 为真时连地址改写一起跳过。**两个会话类都必须走这里**：只跳过换票、
  /// 照旧包装的话，请求仍然会打到网关上，自检就测不出「直连通不通」。
  static Uri wireUriFor(Uri uri, {bool bypass = false}) =>
      bypass ? uri : wireUri(uri);

  /// 包装地址是否指向统一身份认证的 CAS 入口。
  ///
  /// 业务系统未登录时会把请求 302 到 CAS。网关把这个 Location 改写成包装地址，
  /// 而客户端手里只有直连域的 `CASTGC`，所以这一跳必须换回直连再走。
  static Uri? casDirectUri(Uri wrapped) {
    if (wrapped.host != WebVpnService.host) return null;
    final target = WebVpnService.unwrap(wrapped);
    if (target == null) return null;
    if (target.host != WebVpnService.idsHost) return null;
    return Uri(
      scheme: 'https',
      host: WebVpnService.idsHost,
      path: target.path.isEmpty ? '/' : target.path,
      query: target.hasQuery ? target.query : null,
    );
  }

  /// 手动跟随跳转时，把 Location 还原成逻辑地址。
  ///
  /// 会话层自己跟随跳转时，门票失效与 CAS 中转都在 `_sendBytesSerial` 里处理；
  /// 业务代码用 `followRedirects: false` 自己循环跟随，拿到的 Location 已经是
  /// 网关改写过的包装地址，直接请求会打到网关的 CAS 登录页（网关侧没有 CAS
  /// 会话），表现为“业务系统又要求登录一次统一身份认证”。
  ///
  /// 所以每一跳都要先还原：指向统一身份认证的换回直连，其余包装地址还原成
  /// 逻辑地址，交给会话层重新包装。
  static Uri followUri(Uri next) {
    final direct = casDirectUri(next);
    if (direct != null) return direct;
    return WebVpnService.unwrap(next) ?? next;
  }

  /// 是否已经是网关的包装地址。
  static bool isWrapped(Uri uri) {
    if (uri.host != WebVpnService.host) return false;
    return RegExp(r'^/https?(?:-\d+)?/[0-9a-fA-F]+').hasMatch(uri.path);
  }

  /// 把请求头里的 `Referer` 换成包装地址。
  ///
  /// 网关与部分业务系统会校验 Referer 是否属于同一站点。只改请求地址、不改
  /// Referer 时，表现为「页面能开，但表单提交被拒」。ids 的地址不包装，保持原样。
  static Map<String, String> channelHeaders(
    Map<String, String> headers,
    Uri wire,
  ) {
    if (!isWrapped(wire)) return headers;
    final result = Map<String, String>.from(headers);
    for (final entry in result.entries.toList()) {
      if (entry.key.toLowerCase() != 'referer') continue;
      final referer = Uri.tryParse(entry.value);
      if (referer == null) continue;
      result[entry.key] = wireUri(referer).toString();
    }
    return result;
  }

  /// 直连 CAS 时去掉业务请求带来的站点相关头。
  ///
  /// `Cookie` 由 Cookie 容器按域自动补，不需要、也不应该手工传。
  static Map<String, String> casHeaders(Map<String, String> headers) {
    const drop = {
      'referer',
      'origin',
      'cookie',
      'content-type',
      'content-length',
    };
    return {
      for (final entry in headers.entries)
        if (!drop.contains(entry.key.toLowerCase())) entry.key: entry.value,
    };
  }

  /// 这个 Location 是否表示「WebVPN 门票失效」。
  ///
  /// 门票失效时网关不会返回包装地址，而是把请求送到自己的门户登录路径
  /// （实测是 `https://webvpn.njust.edu.cn/login`）。资源地址一律以
  /// `/http` 开头，据此区分。
  static bool isTicketLoginLocation(Uri location) {
    if (location.host != WebVpnService.host) return false;
    final path = location.path;
    return path != '/http' &&
        !path.startsWith('/http/') &&
        !path.startsWith('/https/') &&
        !path.startsWith('/http-') &&
        !path.startsWith('/https-');
  }

  /// 自动模式下记录「这台主机直连不可用」。
  static void markAutoFallback(Uri uri) {
    if (_mode != NetworkChannel.automatic) return;
    _autoFallbackHosts.add(uri.host.toLowerCase());
  }

  /// 该地址在自动模式下是否已经回退到通道。
  static bool hasAutoFallback(Uri uri) =>
      _autoFallbackHosts.contains(uri.host.toLowerCase());
}
