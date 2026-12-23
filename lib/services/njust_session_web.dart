import 'dart:async';
import 'dart:convert';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

import 'diagnostic_sink.dart';
import 'form_encoding.dart';
import 'network_request_manager.dart';
import 'network_retry.dart';
import 'session_exception.dart';
import 'web_proxy_config.dart';
import 'web_network_options.dart';
import 'webvpn_channel.dart';
import 'webvpn_service.dart';
import 'webvpn_session.dart';

class NjustSession {
  NjustSession({BrowserClient? client, DiagnosticSink? diagnostics})
    : _client = client ?? BrowserClient(),
      _diagnostics = diagnostics {
    _client.withCredentials = true;
  }

  final BrowserClient _client;
  final DiagnosticSink? _diagnostics;
  bool _hasActiveLogin = false;
  bool _didInitializeProxySession = false;

  /// 是否已 [close]。关闭后 `BrowserClient` 会拒绝对话，再发请求只会得到
  /// `StateError: Client is closed`；上层不会把它当成「会话失效」去静默重登，
  /// 用户就会看到 `Bad state: Client is closed`（并发换会话时会真的发生）。
  bool _closed = false;

  bool get isClosed => _closed;

  /// 代理会话初始化的 in-flight 句柄（并发去重）。
  ///
  /// 冷启动会并发发出多个业务请求（考试 / 成绩 / 四六级），它们会同时走到
  /// [_ensureProxySession]；没有这个句柄就会连发多次 `POST /session` —— 每次
  /// reset 都会清空 Worker 侧的上游 CookieJar，重复发会放大登录态丢失。
  Future<void>? _proxySessionInit;

  /// 下一次建立代理会话时是否先清空上游登录态（`reset: true`）。
  ///
  /// **进程级（static）而不是实例级**：换号 / 退出登录后 `NjustJwcService` 会把
  /// 整个 `NjustSession` 换掉（旧的 close、新的接管），实例上的标记传不过去，
  /// 而这个语义本来就是「一次性指令」。
  ///
  /// 默认 false。浏览器刷新页面时，Worker 侧的上游登录态（JSESSIONID）往往还是
  /// 好的；无条件 reset 会把它清掉，表现为「每次刷新都要重新登录」。只有明确
  /// 换号 / 主动重登时才置 true（见 [requestProxySessionReset]）。
  static bool _resetOnNextInit = false;

  /// 请求在下一次初始化代理会话时先 `reset: true`，丢掉上一个账号的上游登录态。
  ///
  /// 调用点：退出登录、会话彻底失效（`NjustJwcService.clearSession`）。
  /// **不要**在「登录流程内部替换会话」时调用 —— 那时刚建立的上游登录态还要用。
  static void requestProxySessionReset() {
    _resetOnNextInit = true;
  }

  bool get hasActiveLogin => _hasActiveLogin;

  /// WebVPN 门票是否已经建立。门票本身保存在代理服务端，本地只能记「本次运行
  /// 走通过一次换票链路」，是否仍有效由响应里的跳转判定。
  bool _webVpnTicketReady = false;

  Future<bool>? _webVpnTicketInFlight;

  /// 门票是否已建立。仅供诊断页显示，不要用来决定发不发请求。
  bool get webVpnTicketReady => _webVpnTicketReady;

  /// 主动建立 WebVPN 门票（只读操作：只走换票跳转链，不碰业务数据）。
  ///
  /// 通道自检需要把「换票」与「访问目标站」分成两步单独报告结果，才需要这个
  /// 显式入口；正常请求不必调用，[_sendFollowing] 会自己建。
  Future<void> ensureWebVpnTicket() async {
    if (await _ensureWebVpnTicket()) return;
    throw SessionExpiredException('无法建立 WebVPN 会话，请重新登录统一身份认证');
  }

  /// 目标站的 Cookie 全部保存在代理服务端，本地看不到，判断「换票是否成功」
  /// 只能看响应本身。
  bool cookiesManagedFor(Uri uri) => true;

  /// Web 端的上游 Cookie 保存在代理服务端，本地不可见；这里恒为 false，
  /// 调用方会因此多走一次 CAS 跳转，但不会误判「已有会话」。
  bool hasCookieFor(Uri uri, String name) => false;

  /// Web 端拿不到上游 Cookie 名称（都在代理服务端），恒为空。
  List<String> cookieNamesFor(Uri uri) => const [];

  /// Web 端的 Cookie 在代理服务端，本地没有可丢弃的东西。
  ///
  /// 需要让上游复位时走 [requestProxySessionReset]（下一次建代理会话带上
  /// `reset: true`），不在这一层处理。
  void dropCookiesFor(Uri uri, {String? name}) {}

  /// 与原生端同一个时限：从发出到响应正文读完。
  ///
  /// 串行之后，一个挂死的请求会把整条队列堵住，必须有兜底。30 秒只会在连接
  /// 真的废掉时命中，正常接口（最慢的课表导出、成绩查询在 2~5 秒）不会误杀。
  static const requestTimeout = Duration(seconds: 30);

  /// 探测「代理服务端是否已保持登录态」。
  ///
  /// Web 端的上游登录态保存在代理服务端（Worker 的 CookieJar 里），本地既不落盘
  /// 会话、也无从判断，只能主动问一次代理。这一步会触发
  /// `POST /__proxy__/session`（`reset: false`，仅创建 / 续期），**有网络副作用**，
  /// 因此只在需要决定「要不要走完整登录」时调用。
  ///
  /// 失败（代理不可达等）返回 false 而不是抛异常：调用方据此降级为正常登录流程，
  /// 不该把「探测失败」变成用户可见的错误。
  Future<bool> probeExistingLogin() async {
    try {
      await _ensureProxySession();
      return _hasActiveLogin;
    } catch (error) {
      _diagnostics?.add(step: '探测代理登录态失败', detail: '$error', isError: true);
      return false;
    }
  }

  /// Web 端 Cookie 由浏览器维护，应用侧无法导出，冷启动复用不适用。
  List<Map<String, dynamic>> exportSessionCookies() => const [];

  /// 同上：Web 端不支持导入会话。
  bool importSessionCookies(List<Map<String, dynamic>> cookies) => false;

  Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    Duration? timeout,
    bool bypassChannel = false,
  }) {
    return _send(
      'GET',
      uri,
      headers: headers,
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
      timeout: timeout,
      bypassChannel: bypassChannel,
    );
  }

  Future<http.Response> postForm(
    Uri uri, {
    Map<String, String> headers = const {},
    Map<String, String> fields = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
  }) {
    return postFormEntries(
      uri,
      headers: headers,
      fields: fields.entries,
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: timeout,
    );
  }

  /// 与 [postForm] 相同，但允许同名键重复出现（评教表单的每题 `pj06xh`）。
  Future<http.Response> postFormEntries(
    Uri uri, {
    Map<String, String> headers = const {},
    required Iterable<MapEntry<String, String>> fields,
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
  }) {
    return _send(
      'POST',
      uri,
      headers: {
        ...headers,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      bodyBytes: utf8.encode(encodeFormEntries(fields)),
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: timeout,
    );
  }

  /// 与原生会话同名，供 multipart 图片上传等二进制请求使用。
  Future<http.Response> sendBytes(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    required bool followRedirects,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
    bool bypassChannel = false,
  }) {
    return _send(
      method,
      uri,
      headers: headers,
      bodyBytes: bodyBytes,
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: timeout,
      bypassChannel: bypassChannel,
    );
  }

  /// 唯一网络出口：校内请求在这里统一排队，并给整体时限。
  ///
  /// 队列必须放在这一层而不是 [sendBytes]：`get` / `postForm` 直接走这里，
  /// 只包 [sendBytes] 会漏掉绝大多数请求。
  Future<http.Response> _send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    required bool followRedirects,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
    bool bypassChannel = false,
  }) async {
    final limit = timeout ?? requestTimeout;
    // 先建立 / 续期代理会话：/session 的响应会带回 hasActiveLogin。把它放在
    // 选车道之前，刷新页面后已有登录态的第一批业务请求也能直接并发。
    await _ensureProxySession();
    // Web 端代理服务端持有 CASTGC；`hasActiveLogin` 由 /session 或上一次
    // 响应带回。登录 / 换票阶段串行，登录后业务信封可并发。
    final lane = _hasActiveLogin ? 'webBusiness' : 'webAuth';
    return RequestManager.instance.run<http.Response>(
      lane: lane,
      label: '$method ${uri.host}',
      // 超时由 _sendQueued 内部按次上限统一处理并在失败时写诊断记录；
      // 外层再套一层 .timeout 会在同一时刻抢先生效，导致诊断里缺少超时记录。
      task: () => _sendQueued(
        method,
        uri,
        headers: headers,
        bodyBytes: bodyBytes,
        followRedirects: followRedirects,
        label: label,
        redactResponse: redactResponse,
        redactRequestBody: redactRequestBody,
        timeout: limit,
        bypassChannel: bypassChannel,
      ),
    );
  }

  /// 浏览器抛出的是 `NetworkError` / `XMLHttpRequest` 这类前端错误，无法判断
  /// 请求到底有没有被服务端处理过，因此**只有幂等的 GET 会自动重放**，
  /// POST（登录提交）宁可让学生再点一次，也不冒险重复提交。
  ///
  /// 全程静默：重试不打扰用户；重试耗尽后原样抛出原始异常。
  Future<http.Response> _sendQueued(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    required bool followRedirects,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
    bool bypassChannel = false,
  }) async {
    if (_closed) {
      throw SessionExpiredException('会话已失效，请重新登录');
    }
    final canAutoRetry = method.toUpperCase() == 'GET';
    final effectiveTimeout = timeout ?? requestTimeout;
    var attempts = 1;
    final stopwatch = Stopwatch()..start();
    final http.Response result;
    try {
      result =
          await runWithNetworkRetry(
            () => _sendFollowing(
              method,
              uri,
              headers: headers,
              bodyBytes: bodyBytes,
              followRedirects: followRedirects,
              label: label,
              redactResponse: redactResponse,
              redactRequestBody: redactRequestBody,
              timeout: effectiveTimeout,
              bypassChannel: bypassChannel,
            ),
            attempts: canAutoRetry ? defaultNetworkAttempts : 1,
            shouldRetry: isTransientNetworkError,
            onRetry: (error, attempt, delay) {
              attempts = attempt + 1;
              _diagnostics?.add(
                step: '网络请求重试',
                detail:
                    '$method ${uri.toString()}  第 ${attempt + 1} 次尝试'
                    '（${delay.inMilliseconds}ms 后）：$error',
              );
            },
          ).timeout(
            effectiveTimeout,
            onTimeout: () =>
                throw TimeoutException('等待响应超时：${uri.host}', effectiveTimeout),
          );
    } catch (error) {
      // 与原生端一致：失败也留一条记录，否则"页面一直转圈"在日志里查无此事。
      _diagnostics?.addHttp(
        method: method,
        url: uri.toString(),
        requestHeaders: headers,
        requestBody: redactRequestBody
            ? '（请求体已脱敏：不记录账号密码表单）'
            : bodyBytes == null
            ? ''
            : utf8.decode(bodyBytes, allowMalformed: true),
        label: label,
        durationMs: stopwatch.elapsedMilliseconds,
        error: attempts > 1 ? '$error  共尝试 $attempts 次' : '$error',
      );
      // 与原生端一致：请求途中被 close（并发换会话 / 退出登录）时，把底层技术
      // 错误翻译成会话失效，交给静默重登处理。
      if (_closed) throw SessionExpiredException('会话已失效，请重新登录');
      if (_shouldFallbackToChannel(error, method, uri, bypassChannel)) {
        WebVpnChannel.markAutoFallback(uri);
        _diagnostics?.add(
          step: '自动切换 WebVPN',
          detail: '$method ${uri.toString()}：直连失败（$error），改走 WebVPN 重试',
          isError: true,
        );
        return _sendFollowing(
          method,
          uri,
          headers: headers,
          bodyBytes: bodyBytes,
          followRedirects: followRedirects,
          label: label,
          redactResponse: redactResponse,
          redactRequestBody: redactRequestBody,
          timeout: effectiveTimeout,
        );
      }
      rethrow;
    }
    if (attempts > 1) {
      _diagnostics?.add(
        step: '网络请求重试后成功',
        detail: '$method ${uri.toString()}  第 $attempts 次尝试',
      );
    }
    return result;
  }

  /// 一次逻辑请求（可能包含多跳）。
  ///
  /// 非通道模式下行为与以前完全一致：把 `followRedirects` 原样交给代理服务端。
  /// 通道模式必须由客户端逐跳处理，因为 CAS 那一跳要换回直连地址、票据回跳
  /// 要重新包装，代理看不见这些语义。
  Future<http.Response> _sendFollowing(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    required bool followRedirects,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
    int redirectCount = 0,
    bool webVpnTicketRetried = false,
    bool webVpnCasRelayed = false,
    bool bypassChannel = false,
  }) async {
    final useChannel = !bypassChannel && WebVpnChannel.shouldWrap(uri);
    if (useChannel) {
      final ready = await _ensureWebVpnTicket();
      if (!ready) {
        throw SessionExpiredException('无法建立 WebVPN 会话，请重新登录统一身份认证');
      }
    }
    // [bypassChannel] 连地址改写一起关掉，否则请求仍会打到网关上。
    final wireUri = WebVpnChannel.wireUriFor(uri, bypass: bypassChannel);
    final onChannel = useChannel || WebVpnChannel.isWrapped(wireUri);
    final wireHeaders = WebVpnChannel.channelHeaders(headers, wireUri);
    if (wireUri != uri) {
      _diagnostics?.add(
        step: '请求地址改写',
        detail: '$method $uri → $wireUri（$label）',
      );
    }
    final response = await _sendOnce(
      method,
      wireUri,
      logicalUri: uri,
      headers: wireHeaders,
      bodyBytes: bodyBytes,
      followRedirects: onChannel ? false : followRedirects,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: timeout,
    );
    final location = response.headers['location'];
    final isRedirect = [301, 302, 303, 307, 308].contains(response.statusCode);
    if (!onChannel || !followRedirects || !isRedirect) return response;
    if (location == null || location.isEmpty) return response;
    if (redirectCount >= 15) throw Exception('重定向次数过多');

    var nextWire = wireUri.resolve(location);
    if (nextWire.host == WebVpnService.host &&
        !WebVpnChannel.isWrapped(nextWire) &&
        !WebVpnChannel.isTicketLoginLocation(nextWire)) {
      final logicalBase = WebVpnService.unwrap(wireUri) ?? uri;
      nextWire = WebVpnChannel.wireUri(logicalBase.resolve(location));
    }

    // 门票失效：网关把请求送到自己的登录路径。
    if (!webVpnTicketRetried && WebVpnChannel.isTicketLoginLocation(nextWire)) {
      _diagnostics?.add(
        step: 'WebVPN 门票失效',
        detail: '网关要求重新登录，换票后重放 $method ${uri.toString()}',
        isError: true,
      );
      _resetWebVpnTicket();
      final ready = await _ensureWebVpnTicket();
      if (!ready) {
        throw SessionExpiredException('WebVPN 会话已失效，请重新登录统一身份认证');
      }
      return _sendFollowing(
        method,
        uri,
        headers: headers,
        bodyBytes: bodyBytes,
        followRedirects: followRedirects,
        label: label,
        redactResponse: redactResponse,
        redactRequestBody: redactRequestBody,
        timeout: timeout,
        redirectCount: redirectCount,
        webVpnTicketRetried: true,
        webVpnCasRelayed: webVpnCasRelayed,
        bypassChannel: bypassChannel,
      );
    }

    // 业务系统未登录，被踢到统一身份认证：换回直连 CAS 换票。
    final casUri = WebVpnChannel.casDirectUri(nextWire);
    if (casUri != null && !webVpnCasRelayed) {
      final casResponse = await _sendFollowing(
        'GET',
        casUri,
        headers: WebVpnChannel.casHeaders(headers),
        followRedirects: false,
        label: label,
        redactResponse: redactResponse,
        timeout: timeout,
        redirectCount: redirectCount + 1,
        webVpnTicketRetried: webVpnTicketRetried,
        webVpnCasRelayed: true,
        bypassChannel: bypassChannel,
      );
      final casLocation = casResponse.headers['location'] ?? '';
      final casIsRedirect = [
        301,
        302,
        303,
        307,
        308,
      ].contains(casResponse.statusCode);
      if (!casIsRedirect || casLocation.isEmpty) return casResponse;
      final target = casUri.resolve(casLocation);
      if (!WebVpnChannel.isSchoolHost(target.host)) {
        throw Exception('WebVPN 跳转到了未知地址：${target.host}');
      }
      return _sendFollowing(
        'GET',
        target,
        headers: headers,
        redirectCount: redirectCount + 1,
        followRedirects: true,
        label: label,
        redactResponse: redactResponse,
        timeout: timeout,
        webVpnTicketRetried: webVpnTicketRetried,
        webVpnCasRelayed: true,
        bypassChannel: bypassChannel,
      );
    }

    final toGet =
        response.statusCode == 303 ||
        (method == 'POST' && [301, 302].contains(response.statusCode));
    return _sendFollowing(
      toGet ? 'GET' : method,
      nextWire,
      headers: headers,
      bodyBytes: toGet ? null : bodyBytes,
      redirectCount: redirectCount + 1,
      followRedirects: true,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: timeout,
      webVpnTicketRetried: webVpnTicketRetried,
      webVpnCasRelayed: webVpnCasRelayed,
      bypassChannel: bypassChannel,
    );
  }

  Future<bool> _ensureWebVpnTicket() {
    if (_webVpnTicketReady) return Future<bool>.value(true);
    final existing = _webVpnTicketInFlight;
    if (existing != null) return existing;
    final future = _establishWebVpnTicket();
    _webVpnTicketInFlight = future;
    return future;
  }

  Future<bool> _establishWebVpnTicket() async {
    try {
      final ok = await WebVpnSession.ensureTicket(
        (uri) => get(uri, followRedirects: false, label: 'WebVPN 换票'),
      );
      _webVpnTicketReady = ok;
      _diagnostics?.add(
        step: 'WebVPN 门票',
        detail: ok ? '已建立' : '本地没有可用的统一身份认证凭据',
        isError: !ok,
      );
      return ok;
    } catch (error) {
      _diagnostics?.add(
        step: 'WebVPN 门票',
        detail: '换票失败：$error',
        isError: true,
      );
      return false;
    } finally {
      _webVpnTicketInFlight = null;
    }
  }

  /// 门票与上游 Cookie 都在代理服务端，本地无法逐条清理，只能重置标记，
  /// 下一次通道请求会重新走一遍换票链路。
  void _resetWebVpnTicket() {
    _webVpnTicketReady = false;
  }

  Future<http.Response> _sendOnce(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    required bool followRedirects,
    String label = '',
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
    // 逻辑地址（未包装）。诊断与超时提示都用它，避免日志里全是 hex。
    Uri? logicalUri,
  }) async {
    final logUri = logicalUri ?? uri;
    final stopwatch = Stopwatch()..start();
    final effectiveTimeout = timeout ?? requestTimeout;
    // 诊断时可通过 --dart-define=WEB_USE_PROXY=false 临时直连；
    // 默认仍经代理转发，以绕过学校接口的浏览器跨域限制。
    if (!useWebProxy) {
      final response = await _sendDirect(
        method,
        uri,
        headers: headers,
        bodyBytes: bodyBytes,
        timeout: effectiveTimeout,
      );
      _record(
        method: method,
        uri: logUri,
        headers: headers,
        bodyBytes: bodyBytes,
        response: response,
        stopwatch: stopwatch,
        label: label,
        redactResponse: redactResponse,
        redactRequestBody: redactRequestBody,
      );
      return response;
    }
    await _ensureProxySession();
    final proxyConfig = await getWebProxyConfig();

    final pending = _client.post(
      proxyConfig.requestUri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'method': method,
        'url': uri.toString(),
        'headers': headers,
        'bodyBase64': bodyBytes == null ? null : base64Encode(bodyBytes),
        'followRedirects': followRedirects,
      }),
    );
    final response = await pending.timeout(
      effectiveTimeout,
      onTimeout: () =>
          throw TimeoutException('等待响应超时：${logUri.host}', effectiveTimeout),
    );

    if (response.statusCode != 200) {
      final message = _extractProxyErrorMessage(response.body);
      throw Exception(message);
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final statusCode = (data['statusCode'] as num?)?.toInt() ?? 500;
    final reasonPhrase = data['reasonPhrase']?.toString();
    final responseHeaders = <String, String>{
      for (final entry
          in (data['headers'] as Map<String, dynamic>? ?? const {}).entries)
        entry.key: entry.value.toString(),
    };
    final bodyBase64 = data['bodyBase64']?.toString() ?? '';
    _hasActiveLogin = data['hasActiveLogin'] == true;

    final targetResponse = http.Response.bytes(
      bodyBase64.isEmpty ? const [] : base64Decode(bodyBase64),
      statusCode,
      headers: responseHeaders,
      reasonPhrase: reasonPhrase,
    );
    _record(
      method: method,
      uri: logUri,
      headers: headers,
      bodyBytes: bodyBytes,
      response: targetResponse,
      stopwatch: stopwatch,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
    );
    return targetResponse;
  }

  /// 自动模式是否值得改用通道重试。
  ///
  /// Web 端所有请求都经代理发出，能看到的失败只有「代理自身连不上上游」。
  /// 这里只认这类失败与网络类异常，GET 才重试。
  bool _shouldFallbackToChannel(
    Object error,
    String method,
    Uri uri,
    bool bypassChannel,
  ) {
    if (bypassChannel) return false;
    if (WebVpnChannel.mode != NetworkChannel.automatic) return false;
    if (method.toUpperCase() != 'GET') return false;
    if (WebVpnChannel.hasAutoFallback(uri)) return false;
    if (!WebVpnChannel.isSchoolHost(uri.host)) return false;
    if (uri.host == WebVpnService.idsHost) return false;
    final message = error.toString();
    return message.contains('代理请求失败') ||
        message.contains('上游代理请求失败') ||
        message.contains('网络') ||
        message.contains('TimeoutException') ||
        message.contains('ClientException');
  }

  void _record({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    required List<int>? bodyBytes,
    required http.Response response,
    required Stopwatch stopwatch,
    required String label,
    bool redactResponse = false,
    bool redactRequestBody = false,
  }) {
    _diagnostics?.addHttp(
      method: method,
      url: uri.toString(),
      requestHeaders: headers,
      requestBody: redactRequestBody
          ? '（请求体已脱敏：不记录账号密码表单）'
          : bodyBytes == null
          ? ''
          : utf8.decode(bodyBytes, allowMalformed: true),
      responseHeaders: response.headers,
      responseBytes: response.bodyBytes,
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
      durationMs: stopwatch.elapsedMilliseconds,
      label: label,
      responseNote: redactResponse ? '（响应正文已脱敏：该接口响应可能包含他人联系方式，不记录原文）' : null,
    );
  }

  Future<http.Response> _sendDirect(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    Duration? timeout,
  }) async {
    // Cookie、Origin、Referer 等交给浏览器；避免手动设置受限请求头。
    const browserManagedHeaders = {
      'host',
      'connection',
      'cookie',
      'origin',
      'referer',
      'user-agent',
      'content-length',
      'accept-encoding',
    };
    final request = http.Request(method, uri)
      ..headers.addEntries(
        headers.entries.where(
          (entry) => !browserManagedHeaders.contains(entry.key.toLowerCase()),
        ),
      )
      // BrowserClient 无法手动读取跨域 302；让浏览器完成跳转。
      ..followRedirects = true;
    if (bodyBytes != null) request.bodyBytes = bodyBytes;
    // 这里的 timeout 已由调用方统一成 [requestTimeout]，直接用。
    final pending = _client.send(request);
    final streamed = timeout == null
        ? await pending
        : await pending.timeout(
            timeout,
            onTimeout: () =>
                throw TimeoutException('等待响应超时：${uri.host}', timeout),
          );
    return http.Response.fromStream(streamed);
  }

  /// 建立 / 复用代理侧会话：**幂等 + 并发去重 + 默认不复位**。
  Future<void> _ensureProxySession() {
    if (_didInitializeProxySession) return Future<void>.value();
    return _proxySessionInit ??= _initializeProxySession();
  }

  Future<void> _initializeProxySession() async {
    try {
      final proxyConfig = await getWebProxyConfig();
      // 默认只创建 / 续期会话（reset: false）：浏览器刷新后 Worker 侧的上游
      // 登录态往往仍然有效，复位会让用户被迫重新登录。只有明确换号 / 主动重登
      // （[requestProxySessionReset]）才复位。
      final reset = _resetOnNextInit;
      // 代理会话初始化不经过业务队列（它本身就是队列的前置条件），必须单独
      // 限时：否则一次挂死的 /session 会让所有请求永远等在这个 future 上。
      final response = await RequestManager.instance.run(
        lane: 'webControl',
        label: 'Web 代理会话初始化',
        task: () => _client
            .post(
              proxyConfig.sessionUri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'reset': reset}),
            )
            .timeout(requestTimeout),
      );
      if (response.statusCode != 200) {
        final message = _extractProxyErrorMessage(response.body);
        throw Exception(message);
      }
      // 成功之后才清标记：失败时保留它，下一次重试仍会复位（重复复位无害）。
      _resetOnNextInit = false;
      _didInitializeProxySession = true;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      _hasActiveLogin = data['hasActiveLogin'] == true;
    } catch (error) {
      // 不保留失败的 in-flight 结果，否则后续请求会一直复用同一个错误。
      _proxySessionInit = null;
      _diagnostics?.add(step: '代理会话初始化失败', detail: '$error', isError: true);
      rethrow;
    }
  }

  String _extractProxyErrorMessage(String rawBody) {
    try {
      final data = jsonDecode(rawBody) as Map<String, dynamic>;
      final error = data['error']?.toString().trim() ?? '';
      if (error.isNotEmpty) {
        return error;
      }
    } catch (_) {}
    return '网页代理请求失败';
  }

  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    _hasActiveLogin = false;
    _webVpnTicketReady = false;
    _webVpnTicketInFlight = null;
    _didInitializeProxySession = false;
    _proxySessionInit = null;
    _client.close();
  }
}
