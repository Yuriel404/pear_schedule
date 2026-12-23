import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'diagnostic_sink.dart';
import 'form_encoding.dart';
import 'network_retry.dart';
import 'network_request_manager.dart';
import 'session_cookie_jar.dart';
import 'session_exception.dart';
import 'webvpn_channel.dart';
import 'webvpn_service.dart';
import 'webvpn_session.dart';

/// 跳转目标是否允许继续跟随；返回 false 时 [NjustSession.sendBytes] 抛出
/// [RedirectNotAllowedException]，不会向该地址发出请求。
typedef RedirectPolicy = bool Function(Uri target);

/// 跟随跳转时，下一跳被 [RedirectPolicy] 拒绝。
class RedirectNotAllowedException implements Exception {
  const RedirectNotAllowedException(this.from, this.target);

  final Uri from;
  final Uri target;

  @override
  String toString() => 'RedirectNotAllowedException: $from -> $target';
}

class NjustSession {
  NjustSession({HttpClient? client, DiagnosticSink? diagnostics})
    : _client = client ?? HttpClient(),
      _diagnostics = diagnostics;

  final HttpClient _client;
  final SessionCookieJar _cookies = SessionCookieJar();
  final DiagnosticSink? _diagnostics;

  /// 是否已 [close]。关闭后底层 `HttpClient` 会拒绝对话，直接发请求只会得到
  /// `StateError: Client is closed`；那是个运行时错误，上层不会把它当成
  /// 「会话失效」去静默重登，用户就会看到 `Bad state: Client is closed`。
  ///
  /// 并发场景会真的发生：一个请求判定会话失效并 close，另一个还在排队的请求
  /// 拿的是同一个实例。因此在入口把它翻译成会话失效异常。
  bool _closed = false;

  bool get isClosed => _closed;

  bool get hasActiveLogin => _cookies.hasSession;

  /// WebVPN 门票是否已建立。
  ///
  /// 只表示「本会话走通过一次换票链路」，不代表门票此刻一定有效：门票是网关
  /// 下发的会话 Cookie，服务端随时可能作废。真正失效由响应里的跳转判定
  /// （见 [_sendBytesSerial] 对 `/login` 的处理）。
  bool _webVpnTicketReady = false;

  /// [bool] 门票是否已建立。仅供诊断页显示，不要用来决定发不发请求。
  bool get webVpnTicketReady => _webVpnTicketReady;

  /// 主动建立 WebVPN 门票（只读操作：只走换票跳转链，不碰业务数据）。
  ///
  /// 通道自检需要把「换票」与「访问目标站」分成两步单独报告结果，才需要这个
  /// 显式入口；正常请求不必调用，[_sendBytesSerial] 会自己建。
  Future<void> ensureWebVpnTicket() async {
    if (await _ensureWebVpnTicket()) return;
    throw SessionExpiredException('无法建立 WebVPN 会话，请重新登录统一身份认证');
  }

  /// 换票的 in-flight 句柄，避免同一批请求各换一次票。
  Future<bool>? _webVpnTicketInFlight;

  /// 所有校内请求的统一时限：从发出到响应正文读完。
  ///
  /// `HttpClient` 默认既没有连接超时也没有整体超时，一旦「TCP 连上但不吐数据」，
  /// 请求会永远 pending（失物招领 / 师生服务平台曾出现）。串行之后这更致命：
  /// 一个挂死的请求会把整条队列堵住，后面所有请求都停住。
  ///
  /// 30 秒是「兜底」而不是「正常预算」：既有最慢的接口（课表导出、成绩查询）
  /// 通常在 2~5 秒，30 秒只会在连接真的废掉时命中，不会误杀正常请求。
  static const requestTimeout = Duration(seconds: 30);

  /// 指定地址作用域下的 Cookie 名称（不含值），用于诊断"到底哪张票没拿到"。
  List<String> cookieNamesFor(Uri uri) =>
      _cookies.forUri(uri).map((cookie) => cookie.name).toList(growable: false);

  /// 丢掉指定作用域下的 Cookie；[name] 为空时清掉该域全部。
  ///
  /// 服务端判票据失效后不会通知客户端，本地那张票（session cookie，无
  /// expires）会一直"看起来有效"。识别到被踢回登录页时必须主动丢弃，
  /// 否则下一次请求又会带着它，永远恢复不了。
  void dropCookiesFor(Uri uri, {String? name}) {
    _cookies.removeFor(uri, name: name);
    // 通道模式下目标站的 Cookie 由网关保存，本地只有门票。清掉门票，
    // 下一次通道请求会重新换票，业务系统随之重新走一遍 SSO。
    if (WebVpnChannel.mode != NetworkChannel.direct &&
        WebVpnChannel.isSchoolHost(uri.host) &&
        uri.host != WebVpnService.idsHost) {
      _resetWebVpnTicket();
    }
  }

  /// 指定地址作用域下是否已有某个 Cookie。
  ///
  /// 用于判断 ehall 的 CAS 会话（MOD_AUTH_CAS）是否已经建立，避免每次请求
  /// 都多走一次统一身份认证跳转。
  bool hasCookieFor(Uri uri, String name) =>
      _cookies.forUri(uri).any((c) => c.name == name && c.value.isNotEmpty);

  /// 探测「本地 CookieJar 是否已有登录态」。
  ///
  /// io 端的会话只能来自 [importSessionCookies]（落盘文件），而新建的实例默认是
  /// 空的，因此这里必然是 false——保留同名方法只为让两端（条件导入）对上层
  /// 暴露同一套接口，[NjustJwcService] 无需区分平台。
  Future<bool> probeExistingLogin() async => hasActiveLogin;

  /// 导出当前会话 Cookie，供下次启动免重复登录（见 [NjustJwcService]）。
  List<Map<String, dynamic>> exportSessionCookies() => _cookies.toJson();

  /// 恢复会话 Cookie；返回是否恢复了可用登录态。
  bool importSessionCookies(List<Map<String, dynamic>> cookies) =>
      cookies.isEmpty ? false : _cookies.loadFrom(cookies);

  Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
    String label = '',
    bool redactResponse = false,
    Duration? timeout,
    bool bypassChannel = false,
  }) {
    return sendBytes(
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
    final requestHeaders = <String, String>{
      ...headers,
      HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
    };

    return sendBytes(
      'POST',
      uri,
      headers: requestHeaders,
      bodyBytes: utf8.encode(encodeFormEntries(fields)),
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: timeout,
    );
  }

  Future<http.Response> sendBytes(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    int redirectCount = 0,
    required bool followRedirects,
    String label = '',
    // 为 null 时不限制跳转目标（原生 App）；Web 服务器内置代理用它限定学校域名。
    RedirectPolicy? redirectPolicy,
    // 响应正文含他人联系方式时不落盘（见诊断日志 addHttp 的 responseNote）。
    bool redactResponse = false,
    // 登录密码等敏感字段不写入诊断日志。
    bool redactRequestBody = false,
    // 非空时覆盖 [requestTimeout]，只给单个调用用；正常路径不传。
    Duration? timeout,
    // 本次请求忽略「网络通道」设置，一律直连。
    //
    // 唯一用途是通道自检：要如实报告「直连到底通不通」，就不能让请求被通道
    // 悄悄接管。业务代码不要传。
    bool bypassChannel = false,
  }) {
    // CASTGC 之前属于登录 / 换票阶段，必须全局串行；拿到 CASTGC 之后，
    // 各业务系统换 ST、拉业务页彼此独立，可以并发（CookieJar 的读写都在
    // 单 isolate 内同步完成，按域/路径分开存放）。
    final lane = _cookies.hasCastgc ? 'schoolBusiness' : 'schoolAuth';
    final limit = timeout ?? requestTimeout;
    // 超时由 _sendBytesSerial 内部按次上限统一处理并在失败时写诊断记录；
    // 外层再套一层 .timeout 会在同一时刻抢先生效，导致诊断里缺少超时记录。
    Future<http.Response> attempt() => _sendBytesSerial(
      method,
      uri,
      headers: headers,
      bodyBytes: bodyBytes,
      redirectCount: redirectCount,
      followRedirects: followRedirects,
      label: label,
      redirectPolicy: redirectPolicy,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: limit,
      bypassChannel: bypassChannel,
    );

    return RequestManager.instance.run<http.Response>(
      lane: lane,
      label: '$method ${uri.host}',
      task: () async {
        try {
          return await attempt();
        } catch (error) {
          if (!_shouldFallbackToChannel(error, method, uri, bypassChannel)) {
            rethrow;
          }
          // 自动模式：直连不通才切通道，并且只在这个进程里记住一次，
          // 后续同主机的请求直接走通道，不必每个请求都先失败一次。
          WebVpnChannel.markAutoFallback(uri);
          _diagnostics?.add(
            step: '自动切换 WebVPN',
            detail: '$method ${uri.toString()}：直连失败（$error），改走 WebVPN 重试',
            isError: true,
          );
          return attempt();
        }
      },
    );
  }

  /// 自动模式是否值得改用通道重试。
  ///
  /// 只对幂等的 GET 生效：POST 可能已经被服务端处理过，重放有副作用。
  /// 只认连接类失败，业务错误（4xx/5xx）不切换，避免把「参数错了」当成
  /// 「网络不通」。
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
    return error is SocketException ||
        error is TimeoutException ||
        error is HttpException ||
        error is HandshakeException ||
        error is http.ClientException;
  }

  Future<http.Response> _sendBytesSerial(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    int redirectCount = 0,
    required bool followRedirects,
    String label = '',
    RedirectPolicy? redirectPolicy,
    bool redactResponse = false,
    bool redactRequestBody = false,
    Duration? timeout,
    // 门票失效后重新换票只重放一次，避免网关持续要求登录时无限循环。
    bool webVpnTicketRetried = false,
    // CAS 中转只做一次；再做一次说明业务系统仍不认票据，交给上层判定失效。
    bool webVpnCasRelayed = false,
    // 本次请求（含它引发的每一跳）都不走通道，见 [sendBytes] 的同名参数。
    bool bypassChannel = false,
  }) async {
    if (_closed) {
      throw SessionExpiredException('会话已失效，请重新登录');
    }
    final effectiveTimeout = timeout ?? requestTimeout;
    final stopwatch = Stopwatch()..start();

    // 通道：把逻辑地址换成网关地址。ids 与网关自身不包装。
    //
    // 门票必须在发请求前就绪。换不出来说明本地 `CASTGC` 也没有，属于会话失效，
    // 交给上层的静默重登处理，不要在这里退回账号密码登录。
    //
    // [bypassChannel] 连地址改写一起关掉：只跳过换票、照旧包装，请求仍然会打到
    // 网关上，测不出「直连通不通」。
    final useChannel = !bypassChannel && WebVpnChannel.shouldWrap(uri);
    if (useChannel) {
      final ready = await _ensureWebVpnTicket();
      if (!ready) {
        throw SessionExpiredException('无法建立 WebVPN 会话，请重新登录统一身份认证');
      }
    }
    final wireUri = WebVpnChannel.wireUriFor(uri, bypass: bypassChannel);
    final onChannel = wireUri.host == WebVpnService.host;
    final wireHeaders = WebVpnChannel.channelHeaders(headers, wireUri);
    final wireLabel = wireUri == uri
        ? label
        : (label.isEmpty ? 'WebVPN' : '$label/WebVPN');

    // 诊断日志记录真正发出的请求头：调用方 headers 之外，还有 CookieJar 自动
    // 附带的 Cookie 与 WebVPN 通道头。以前只记了调用方传进来的 headers，
    // “哪张票没带上 / 网关头是什么”在日志里完全看不到。
    final sentCookies = _cookies.forUri(wireUri);
    final loggedRequestHeaders = <String, String>{
      ...wireHeaders,
      if (sentCookies.isNotEmpty)
        'cookie': [
          if ((wireHeaders['cookie'] ?? wireHeaders['Cookie'] ?? '').isNotEmpty)
            wireHeaders['cookie'] ?? wireHeaders['Cookie']!,
          ...sentCookies.map((cookie) => '${cookie.name}=${cookie.value}'),
        ].join('; '),
    };
    if (wireUri != uri) {
      _diagnostics?.add(
        step: '请求地址改写',
        detail: '$method $uri → $wireUri（$wireLabel）',
      );
    }

    // 请求体先转成日志文本：失败时也要能把这次请求写进诊断记录。
    final requestBodyLog = redactRequestBody
        ? '（请求体已脱敏：不记录账号密码表单）'
        : bodyBytes == null
        ? ''
        : utf8.decode(bodyBytes, allowMalformed: true);

    // 只有"响应头都还没拿到"的失败才重试：这种时候服务端多半还没处理这次请求，
    // 重放不会有副作用。响应体读了一半才断的情况不重试——请求已经被处理过了。
    //
    // 全程静默：重试不产生任何用户可见反馈；重试耗尽后原样抛出原始异常，
    // 由上层按既有方式处理。
    var attempts = 1;
    int? connectMs;
    int? ttfbMs;
    final HttpClientResponse response;
    try {
      response =
          await runWithNetworkRetry(
            () async {
              // 分阶段计时都按"本次尝试"算：重试过的话，累计耗时里含退避等待，
              // 拿它当连接耗时会误判成"网很慢"，实际是上一次尝试已经失败了。
              final attemptWatch = Stopwatch()..start();
              final pending = _openResponse(
                method,
                wireUri,
                headers: wireHeaders,
                bodyBytes: bodyBytes,
                onConnected: (elapsed) => connectMs = elapsed,
              );
              final result = await pending.timeout(
                effectiveTimeout,
                onTimeout: () => throw TimeoutException(
                  '等待响应超时：${wireUri.host}',
                  effectiveTimeout,
                ),
              );
              ttfbMs = attemptWatch.elapsedMilliseconds;
              return result;
            },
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
            onTimeout: () => throw TimeoutException(
              '等待响应超时：${wireUri.host}',
              effectiveTimeout,
            ),
          );
    } catch (error) {
      // 失败也要留一条完整记录：哪一步断的、花了多久、试了几次。
      // 之前这里直接冒泡，导致"页面一直转圈"在日志里查无此事。
      _diagnostics?.addHttp(
        method: method,
        url: uri.toString(),
        requestHeaders: loggedRequestHeaders,
        requestBody: requestBodyLog,
        label: wireLabel,
        durationMs: stopwatch.elapsedMilliseconds,
        connectMs: connectMs,
        ttfbMs: ttfbMs,
        redirectCount: redirectCount,
        error: await _describeFailure(
          error,
          attempts: attempts,
          timeout: effectiveTimeout,
          uri: wireUri,
        ),
      );
      // 请求途中被 close（并发换会话 / 退出登录）时，底层会给一个中断类异常。
      // 对上层而言这与「会话失效」是同一件事，必须交给静默重登处理，
      // 不能把底层的技术错误直接抛到界面上。
      if (_closed) throw SessionExpiredException('会话已失效，请重新登录');
      rethrow;
    }
    if (attempts > 1) {
      _diagnostics?.add(
        step: '网络请求重试后成功',
        detail: '$method ${uri.toString()}  第 $attempts 次尝试',
      );
    }
    _cookies.store(wireUri, response.cookies);

    final downloadWatch = Stopwatch()..start();
    final bytes = await _readAllBytes(response);
    final downloadMs = downloadWatch.elapsedMilliseconds;
    final responseHeaders = <String, String>{};
    response.headers.forEach((name, values) {
      responseHeaders[name] = values.join(',');
    });

    // 逐跳记录，跳转的 Location 与状态码都会留在日志里。
    _diagnostics?.addHttp(
      method: method,
      url: uri.toString(),
      requestHeaders: loggedRequestHeaders,
      requestBody: requestBodyLog,
      responseHeaders: responseHeaders,
      responseBytes: bytes,
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
      durationMs: stopwatch.elapsedMilliseconds,
      connectMs: connectMs,
      ttfbMs: ttfbMs,
      downloadMs: downloadMs,
      redirectCount: redirectCount,
      label: wireLabel,
      responseNote: redactResponse ? '（响应正文已脱敏：该接口响应可能包含他人联系方式，不记录原文）' : null,
    );

    final location = response.headers.value(HttpHeaders.locationHeader);
    final isRedirect = [301, 302, 303, 307, 308].contains(response.statusCode);
    if (!followRedirects || location == null || !isRedirect) {
      return http.Response.bytes(
        bytes,
        response.statusCode,
        headers: responseHeaders,
        reasonPhrase: response.reasonPhrase,
      );
    }
    if (redirectCount >= 15) throw HttpException('重定向次数过多', uri: uri);

    var nextWire = wireUri.resolve(location);
    // 网关偶尔把业务系统的相对路径原样透传，没有补 `/https/<hex>` 前缀。
    // 这种地址无法直接请求，改以目标逻辑地址为基准重新解析后再包装。
    if (nextWire.host == WebVpnService.host &&
        !WebVpnChannel.isWrapped(nextWire) &&
        !WebVpnChannel.isTicketLoginLocation(nextWire)) {
      final logicalBase = WebVpnService.unwrap(wireUri) ?? uri;
      nextWire = WebVpnChannel.wireUri(logicalBase.resolve(location));
    }

    // 情况一：门票失效。网关不返回包装地址，而是把请求送到自己的登录路径。
    if (onChannel &&
        !webVpnTicketRetried &&
        WebVpnChannel.isTicketLoginLocation(nextWire)) {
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
      return _sendBytesSerial(
        method,
        uri,
        headers: headers,
        bodyBytes: bodyBytes,
        redirectCount: redirectCount,
        followRedirects: followRedirects,
        label: label,
        redirectPolicy: redirectPolicy,
        redactResponse: redactResponse,
        redactRequestBody: redactRequestBody,
        timeout: effectiveTimeout,
        webVpnTicketRetried: true,
        webVpnCasRelayed: webVpnCasRelayed,
        bypassChannel: bypassChannel,
      );
    }

    // 情况二：业务系统未登录，被踢到统一身份认证。
    //
    // `CASTGC` 只在直连域，包装地址请求带不过去。这一跳改回直连 CAS，
    // 由 CAS 签发票据后再包装回网关，业务系统据此建立自己的会话。
    final casUri = WebVpnChannel.casDirectUri(nextWire);
    if (casUri != null && !webVpnCasRelayed) {
      final casResponse = await _sendBytesSerial(
        'GET',
        casUri,
        headers: _casDirectHeaders(headers),
        followRedirects: false,
        redirectCount: redirectCount + 1,
        label: label,
        redactResponse: redactResponse,
        timeout: effectiveTimeout,
        webVpnTicketRetried: webVpnTicketRetried,
        webVpnCasRelayed: true,
        bypassChannel: bypassChannel,
      );
      final casLocation = casResponse.headers[HttpHeaders.locationHeader];
      final casIsRedirect = [
        301,
        302,
        303,
        307,
        308,
      ].contains(casResponse.statusCode);
      if (!casIsRedirect || casLocation == null || casLocation.isEmpty) {
        // 停在 CAS 登录页：本地 CASTGC 已失效，交给上层判定并触发静默重登。
        return casResponse;
      }
      final target = casUri.resolve(casLocation);
      if (!WebVpnChannel.isSchoolHost(target.host)) {
        throw RedirectNotAllowedException(casUri, target);
      }
      _diagnostics?.add(
        step: 'WebVPN 中转 CAS',
        detail: '${casUri.host} → ${target.host}（票据已签发）',
      );
      return _sendBytesSerial(
        'GET',
        target,
        headers: headers,
        redirectCount: redirectCount + 1,
        followRedirects: true,
        label: label,
        redirectPolicy: redirectPolicy,
        redactResponse: redactResponse,
        timeout: effectiveTimeout,
        webVpnTicketRetried: webVpnTicketRetried,
        webVpnCasRelayed: true,
        bypassChannel: bypassChannel,
      );
    }

    // 情况三：普通跳转。
    final logicalNext = WebVpnService.unwrap(nextWire) ?? nextWire;
    if (redirectPolicy != null && !redirectPolicy(logicalNext)) {
      throw RedirectNotAllowedException(uri, logicalNext);
    }
    final nextHeaders = Map<String, String>.from(headers);
    if (nextWire.origin != wireUri.origin) {
      nextHeaders.removeWhere(
        (key, _) =>
            ['authorization', 'cookie', 'host'].contains(key.toLowerCase()),
      );
    }
    final toGet =
        response.statusCode == 303 ||
        (method == 'POST' && [301, 302].contains(response.statusCode));
    return _sendBytesSerial(
      toGet ? 'GET' : method,
      nextWire,
      headers: nextHeaders,
      bodyBytes: toGet ? null : bodyBytes,
      followRedirects: true,
      redirectCount: redirectCount + 1,
      label: label,
      redirectPolicy: redirectPolicy,
      redactResponse: redactResponse,
      redactRequestBody: redactRequestBody,
      timeout: effectiveTimeout,
      webVpnTicketRetried: webVpnTicketRetried,
      webVpnCasRelayed: webVpnCasRelayed,
      bypassChannel: bypassChannel,
    );
  }

  /// 直连 CAS 时去掉业务请求带来的站点相关头。
  ///
  /// `Cookie` 由 CookieJar 按域自动补，不需要（也不应该）手工传。
  Map<String, String> _casDirectHeaders(Map<String, String> headers) =>
      WebVpnChannel.casHeaders(headers);

  /// 确保 WebVPN 门票可用；并发请求共用同一次换票。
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

  void _resetWebVpnTicket() {
    _webVpnTicketReady = false;
    _cookies.removeFor(Uri.parse(WebVpnService.homeOrigin));
  }

  /// 目标站的 Cookie 是否由上游保存（WebVPN 网关或 Web 端代理服务）。
  ///
  /// 通道模式下业务系统下发的会话 Cookie 由网关持有，本地只有网关门票，
  /// 因此 `hasCookieFor` 恒为 false。调用方判断「换票有没有成功」时要跳过
  /// 本地 Cookie 这一条，改为只看响应。
  bool cookiesManagedFor(Uri uri) =>
      WebVpnChannel.shouldWrap(uri) ||
      WebVpnChannel.isWrapped(uri) ||
      (WebVpnChannel.mode != NetworkChannel.direct &&
          WebVpnChannel.isSchoolHost(uri.host));

  /// 建连接 → 发请求体 → 等响应头。这一段的失败才允许重来。
  ///
  /// [onConnected] 在连接可用（DNS / TCP / TLS 都过了）时回调一次，参数是这
  /// 一段花的毫秒数；建连本身就失败时也会回调一次——那一秒数就是"卡到放弃"
  /// 的耗时，正好能区分 DNS 解析失败与服务器不接客。
  Future<HttpClientResponse> _openResponse(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    List<int>? bodyBytes,
    void Function(int elapsedMs)? onConnected,
  }) async {
    final connectWatch = Stopwatch()..start();
    final HttpClientRequest request;
    try {
      request = await _client.openUrl(method, uri);
      onConnected?.call(connectWatch.elapsedMilliseconds);
    } catch (_) {
      onConnected?.call(connectWatch.elapsedMilliseconds);
      rethrow;
    }
    request.followRedirects = false;
    request.maxRedirects = 5;
    request.persistentConnection = true;

    for (final header in headers.entries) {
      request.headers.set(header.key, header.value);
    }
    request.cookies.addAll(_cookies.forUri(uri));

    // 显式给 Content-Length：不设的话 Dart 会改用 chunked。WebVPN 网关
    // （nginx/wengine）对分块表单体（尤其带大段 __VIEWSTATE 的 POST）处理不稳，
    // 有把 POST 当空表单转发的风险——研讨室登录页这时只会回一句
    // 「请输入用户名！」，排查难度极高（该提示与"账号不存在""密码错误"完全一样）。
    // 注：2026-11-19 用 requests 复测分块传输是成功的，所以这更像防御性写法，
    // 而不是每次必现的故障点。
    if (bodyBytes != null) {
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);
    }

    return request.close();
  }

  Future<List<int>> _readAllBytes(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// 把网络失败整理成一句能直接贴进诊断报告的话。
  ///
  /// 保留异常原文：`SocketException` 自带 `OS Error` 与 `errno`，
  /// `HandshakeException` 自带证书链结论，改写反而会丢掉判断依据。
  ///
  /// 另外附上这次解析到的地址：同一域名在两台设备上可能一台拿到 IPv4、
  /// 一台优先拿到 IPv6，而 IPv6 不通时的表现就是"连不上/一直等"——
  /// 不记这一行，两台设备的差异只能靠猜。
  Future<String> _describeFailure(
    Object error, {
    required int attempts,
    Duration? timeout,
    Uri? uri,
  }) async {
    final buffer = StringBuffer();
    if (error is TimeoutException && timeout != null) {
      buffer.write('请求超时（单次上限 ${timeout.inMilliseconds}ms）：$error');
    } else {
      buffer.write(error.toString());
    }
    if (attempts > 1) {
      buffer.write('  共尝试 $attempts 次');
    }
    if (uri != null) {
      buffer.write('  解析地址：${await _describeResolvedAddresses(uri.host)}');
    }
    return buffer.toString();
  }

  /// 「域名 → 地址」的快照，最多等 5 秒；解析本身失败也照样记录原因。
  Future<String> _describeResolvedAddresses(String host) async {
    try {
      final addresses = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 5));
      if (addresses.isEmpty) return '$host 解析结果为空';
      final items = addresses
          .map((address) => '${address.type.name}:${address.address}')
          .join(', ');
      return '$host → $items';
    } catch (error) {
      return '$host 解析失败：$error';
    }
  }

  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    _webVpnTicketReady = false;
    _webVpnTicketInFlight = null;
    _cookies.clear();
    // 默认优雅关闭：旧会话被替换时，另一个仍在读取响应正文的请求可以自然
    // 结束，不再因 close(force: true) 被强断成 HttpConnection closed while receiving data。
    _client.close(force: force);
  }

  /// Web 端专用：那边的登录态保存在代理服务端，换号时需要显式复位。
  ///
  /// io 端的 CookieJar 就在本地，[close] 已经把它清空了，无需额外动作；这里保留
  /// 同名空实现，是为了让两端（条件导入）对上层暴露同一套接口。
  static void requestProxySessionReset() {}
}
