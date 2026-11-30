import 'dart:async';
import 'dart:convert';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

import 'diagnostic_sink.dart';
import 'form_encoding.dart';
import 'network_retry.dart';
import 'request_serial_queue.dart';
import 'session_exception.dart';
import 'web_proxy_config.dart';
import 'web_network_options.dart';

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
  }) {
    return _send(
      'GET',
      uri,
      headers: headers,
      followRedirects: followRedirects,
      label: label,
      redactResponse: redactResponse,
      timeout: timeout,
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
    return _send(
      'POST',
      uri,
      headers: {
        ...headers,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      bodyBytes: utf8.encode(encodeFormFields(fields)),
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
  }) {
    final limit = timeout ?? requestTimeout;
    return RequestSerialQueue.instance.run(
      () => _sendQueued(
        method,
        uri,
        headers: headers,
        bodyBytes: bodyBytes,
        followRedirects: followRedirects,
        label: label,
        redactResponse: redactResponse,
        redactRequestBody: redactRequestBody,
        timeout: limit,
      ).timeout(
        limit,
        onTimeout: () => throw TimeoutException('等待响应超时：${uri.host}', limit),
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
      result = await runWithNetworkRetry(
        () => _sendOnce(
          method,
          uri,
          headers: headers,
          bodyBytes: bodyBytes,
          followRedirects: followRedirects,
          label: label,
          redactResponse: redactResponse,
          redactRequestBody: redactRequestBody,
          timeout: effectiveTimeout,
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
  }) async {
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
        uri: uri,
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
      onTimeout: () => throw TimeoutException(
        '等待响应超时：${uri.host}',
        effectiveTimeout,
      ),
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
      uri: uri,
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
      final response = await _client.post(
        proxyConfig.sessionUri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'reset': reset}),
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

  void close() {
    if (_closed) return;
    _closed = true;
    _hasActiveLogin = false;
    _didInitializeProxySession = false;
    _proxySessionInit = null;
    _client.close();
  }
}
