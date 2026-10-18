import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:njust_schedule/services/njust_session_io.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_static/shelf_static.dart';

const _proxySessionCookieName = 'njust_schedule_proxy_session';
const _idleSessionTimeout = Duration(hours: 2);
const _cleanupInterval = Duration(minutes: 10);

/// 内置代理只转发到这些学校站点。按完整来源（协议 + 主机 + 端口）精确匹配，
/// 首个地址和每一跳重定向都要校验，防止代理被借去访问本机或内网服务。
const _allowedProxyOrigins = {
  'https://bkjw.njust.edu.cn',
  'https://ids.njust.edu.cn',
  'https://ehall2.njust.edu.cn',
  'https://yjs.njust.edu.cn',
  'https://error.njust.edu.cn',
};

bool isAllowedProxyTarget(Uri uri) =>
    (uri.isScheme('https') || uri.isScheme('http')) &&
    uri.host.isNotEmpty &&
    _allowedProxyOrigins.contains(uri.origin);

const _proxyRoutes = {
  '/__proxy__/health',
  '/__proxy__/session',
  '/__proxy__/request',
};

final _proxySessions = <String, _ProxySession>{};
late final _ServerOptions _serverOptions;
const _passthroughResponseHeaders = {
  'content-type',
  'location',
  'cache-control',
};
const _forwardedUpstreamRequestHeaders = {'content-type', 'cookie'};
const _forwardedUpstreamResponseHeaders = {
  'content-type',
  'set-cookie',
  'cache-control',
};

Future<void> main(List<String> args) async {
  final options = _ServerOptions.fromArgs(args);
  _serverOptions = options;
  final webRoot = Directory(options.webRootPath);
  if (!await webRoot.exists()) {
    stderr.writeln('Web 资源目录不存在：${webRoot.path}');
    stderr.writeln('先执行：flutter build web');
    exitCode = 64;
    return;
  }

  final staticHandler = buildStaticHandler(webRoot.path);
  final cleanupTimer = Timer.periodic(
    _cleanupInterval,
    (_) => _cleanupExpiredSessions(),
  );
  final server = await HttpServer.bind(options.host, options.port);
  stdout.writeln(
    'Web server running at http://${options.host}:${options.port}',
  );
  stdout.writeln('Serving static files from ${webRoot.path}');
  stdout.writeln('Proxy endpoints: /__proxy__/session, /__proxy__/request');
  if (options.proxyServerBaseUrl == null) {
    stdout.writeln('Using built-in local proxy');
  } else {
    stdout.writeln(
      'Forwarding proxy requests to ${options.proxyServerBaseUrl}',
    );
  }

  ProcessSignal.sigint.watch().listen((_) async {
    cleanupTimer.cancel();
    for (final session in _proxySessions.values) {
      session.close();
    }
    _proxySessions.clear();
    await server.close(force: true);
    exit(0);
  });

  await for (final request in server) {
    unawaited(_handleRequest(request, staticHandler));
  }
}

Future<void> _handleRequest(HttpRequest request, Handler staticHandler) async {
  final path = request.uri.path;
  if (!_proxyRoutes.contains(path)) {
    // shelf_io 会自行写完并关闭响应，不能再走下面 finally 里的 close。
    await shelf_io.handleRequest(request, staticHandler);
    return;
  }
  try {
    switch (path) {
      case '/__proxy__/health':
        _writeJson(request.response, HttpStatus.ok, const {'ok': true});
      case '/__proxy__/session':
        await _handleProxySessionRequest(request);
      case '/__proxy__/request':
        await _handleProxyRequest(request);
    }
  } catch (error, stackTrace) {
    stderr.writeln('Request handling failed: $error');
    stderr.writeln(stackTrace);
    _writeJson(request.response, HttpStatus.internalServerError, {
      'error': '代理服务内部错误',
    });
  } finally {
    await request.response.close();
  }
}

Future<void> _handleProxySessionRequest(HttpRequest request) async {
  if (_serverOptions.proxyServerBaseUrl != null) {
    stdout.writeln(
      '[proxy][session][upstream] ${request.method} ${request.uri.path}',
    );
    await _forwardToUpstreamProxy(request, path: '/__proxy__/session');
    return;
  }

  var reset = false;
  if (request.method == 'POST') {
    final body = await utf8.decoder.bind(request).join();
    if (body.trim().isNotEmpty) {
      final data = jsonDecode(body) as Map<String, dynamic>;
      reset = data['reset'] == true;
    }
  }

  final session = _ensureProxySession(request, reset: reset);
  stdout.writeln(
    '[proxy][session][local] reset=$reset hasActiveLogin=${session.hasActiveLogin}',
  );
  _writeJson(request.response, HttpStatus.ok, {
    'ok': true,
    'hasActiveLogin': session.hasActiveLogin,
  });
}

Future<void> _handleProxyRequest(HttpRequest request) async {
  if (_serverOptions.proxyServerBaseUrl != null) {
    stdout.writeln(
      '[proxy][request][upstream] ${request.method} ${request.uri.path}',
    );
    await _forwardToUpstreamProxy(request, path: '/__proxy__/request');
    return;
  }

  if (request.method != 'POST') {
    _writeJson(request.response, HttpStatus.methodNotAllowed, {
      'error': '仅支持 POST 代理请求',
    });
    return;
  }

  final rawBody = await utf8.decoder.bind(request).join();
  if (rawBody.trim().isEmpty) {
    _writeJson(request.response, HttpStatus.badRequest, {'error': '代理请求体不能为空'});
    return;
  }

  late final Map<String, dynamic> data;
  try {
    data = Map<String, dynamic>.from(jsonDecode(rawBody) as Map);
  } catch (error) {
    stderr.writeln('Invalid proxy request payload: $error');
    _writeJson(request.response, HttpStatus.badRequest, {'error': '代理请求格式无效'});
    return;
  }
  final method = data['method']?.toString().trim().toUpperCase() ?? '';
  final url = data['url']?.toString().trim() ?? '';
  final headers = <String, String>{
    for (final entry
        in (data['headers'] as Map<String, dynamic>? ?? const {}).entries)
      entry.key: entry.value.toString(),
  };
  final bodyBase64 = data['bodyBase64']?.toString();
  final followRedirects = data['followRedirects'] != false;

  if (method.isEmpty || url.isEmpty) {
    _writeJson(request.response, HttpStatus.badRequest, {
      'error': '代理请求缺少 method 或 url',
    });
    return;
  }

  late final Uri uri;
  try {
    uri = Uri.parse(url);
  } catch (error) {
    stderr.writeln('Invalid proxy target URL: $error');
    _writeJson(request.response, HttpStatus.badRequest, {'error': '代理目标地址无效'});
    return;
  }
  if (!isAllowedProxyTarget(uri)) {
    _writeJson(request.response, HttpStatus.forbidden, {
      'error': '当前代理不允许访问目标地址：${_describeOrigin(uri)}',
    });
    return;
  }

  final session = _ensureProxySession(request);
  stdout.writeln(
    '[proxy][request][local] method=$method url=$url followRedirects=$followRedirects',
  );
  final _ProxyResponse response;
  try {
    response = await session.send(
      method,
      uri,
      headers: headers,
      bodyBytes: bodyBase64 == null || bodyBase64.isEmpty
          ? null
          : base64Decode(bodyBase64),
      followRedirects: followRedirects,
    );
  } on RedirectNotAllowedException catch (error) {
    stdout.writeln('[proxy][redirect-rejected][local] $error');
    _writeJson(request.response, HttpStatus.forbidden, {
      'error': '当前代理不允许跳转到目标地址：${_describeOrigin(error.target)}',
    });
    return;
  }
  stdout.writeln(
    '[proxy][response][local] method=$method url=$url status=${response.statusCode} hasActiveLogin=${session.hasActiveLogin}',
  );

  _writeJson(request.response, HttpStatus.ok, {
    'statusCode': response.statusCode,
    'reasonPhrase': response.reasonPhrase,
    'headers': _sanitizeResponseHeaders(response.headers),
    'bodyBase64': response.bodyBytes.isEmpty
        ? ''
        : base64Encode(response.bodyBytes),
    'hasActiveLogin': session.hasActiveLogin,
  });
}

Future<void> _forwardToUpstreamProxy(
  HttpRequest request, {
  required String path,
}) async {
  final baseUrl = _serverOptions.proxyServerBaseUrl;
  if (baseUrl == null) {
    _writeJson(request.response, HttpStatus.internalServerError, {
      'error': '代理服务内部错误',
    });
    return;
  }

  final client = HttpClient();
  final upstreamUri = baseUrl.resolve(path);
  final bodyBytes = await _readRequestBodyBytes(request);
  stdout.writeln(
    '[proxy][forward] ${request.method} ${request.uri.path} -> $upstreamUri',
  );

  try {
    final upstreamRequest = await client.openUrl(request.method, upstreamUri);
    upstreamRequest.followRedirects = false;
    upstreamRequest.maxRedirects = 0;
    upstreamRequest.persistentConnection = true;

    request.headers.forEach((name, values) {
      final normalizedName = name.trim().toLowerCase();
      if (!_forwardedUpstreamRequestHeaders.contains(normalizedName)) {
        return;
      }
      for (final value in values) {
        upstreamRequest.headers.add(name, value);
      }
    });

    if (bodyBytes.isNotEmpty) {
      upstreamRequest.add(bodyBytes);
    }

    final upstreamResponse = await upstreamRequest.close();
    stdout.writeln(
      '[proxy][forward-response] ${request.method} ${request.uri.path} <- status=${upstreamResponse.statusCode}',
    );
    request.response.statusCode = upstreamResponse.statusCode;
    final reasonPhrase = upstreamResponse.reasonPhrase;

    request.response.reasonPhrase = reasonPhrase;

    upstreamResponse.headers.forEach((name, values) {
      final normalizedName = name.trim().toLowerCase();
      if (!_forwardedUpstreamResponseHeaders.contains(normalizedName)) {
        return;
      }
      for (final value in values) {
        request.response.headers.add(name, value);
      }
    });

    await request.response.addStream(upstreamResponse);
  } catch (error, stackTrace) {
    stderr.writeln('Upstream proxy forwarding failed: $error');
    stderr.writeln(stackTrace);
    request.response.headers.clear();
    _writeJson(request.response, HttpStatus.badGateway, {'error': '上游代理请求失败'});
  } finally {
    client.close(force: true);
  }
}

/// 静态资源交给 shelf_static：它会把路径解析到真实文件（含符号链接）后
/// 确认仍在 Web 根目录内，`/..%2f` 之类的编码穿越和指向根目录外的链接都返回 404。
Handler buildStaticHandler(String webRootPath) {
  final files = createStaticHandler(webRootPath, defaultDocument: 'index.html');
  final handler = Cascade().add(files).add((request) {
    // Flutter Web 的前端路由（如 /schedule）没有对应文件，回落到 index.html；
    // 带扩展名的资源缺失仍返回 404，避免把 HTML 当成 JS 或图片返回。
    final segments = request.url.pathSegments;
    if (segments.isNotEmpty && segments.last.contains('.')) {
      return Response.notFound('Not Found');
    }
    return files(
      Request(
        request.method,
        request.requestedUri.resolve('/index.html'),
        headers: request.headers,
      ),
    );
  }).handler;

  return (request) async {
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(HttpStatus.methodNotAllowed);
    }
    final response = await handler(request);
    return response.change(
      headers: {HttpHeaders.cacheControlHeader: 'no-cache'},
    );
  };
}

_ProxySession _ensureProxySession(HttpRequest request, {bool reset = false}) {
  Cookie? cookie;
  for (final item in request.cookies) {
    if (item.name == _proxySessionCookieName) {
      cookie = item;
      break;
    }
  }
  var sessionId = cookie?.value;
  var session = sessionId == null ? null : _proxySessions[sessionId];

  if (session == null) {
    sessionId = _createSessionId();
    session = _ProxySession();
    _proxySessions[sessionId] = session;
  } else if (reset) {
    session.reset();
  }

  session.touch();
  request.response.cookies.add(
    Cookie(_proxySessionCookieName, sessionId!)
      ..httpOnly = true
      ..path = '/',
  );
  return session;
}

String _createSessionId() {
  final random = Random.secure();
  final bytes = Uint8List.fromList(
    List<int>.generate(24, (_) => random.nextInt(256)),
  );
  return base64UrlEncode(bytes).replaceAll('=', '');
}

void _cleanupExpiredSessions() {
  final now = DateTime.now();
  final expiredKeys = <String>[];
  for (final entry in _proxySessions.entries) {
    if (now.difference(entry.value.lastAccessAt) > _idleSessionTimeout) {
      entry.value.close();
      expiredKeys.add(entry.key);
    }
  }
  for (final key in expiredKeys) {
    _proxySessions.remove(key);
  }
}

String _describeOrigin(Uri uri) =>
    '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';

void _writeJson(HttpResponse response, int statusCode, Object data) {
  response.statusCode = statusCode;
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(data));
}

Map<String, String> _sanitizeResponseHeaders(Map<String, String> headers) {
  final sanitized = <String, String>{};
  for (final entry in headers.entries) {
    final normalizedName = entry.key.trim().toLowerCase();
    if (_passthroughResponseHeaders.contains(normalizedName)) {
      sanitized[normalizedName] = entry.value;
    }
  }
  return sanitized;
}

Future<List<int>> _readRequestBodyBytes(HttpRequest request) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in request) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

class _ServerOptions {
  const _ServerOptions({
    required this.host,
    required this.port,
    required this.webRootPath,
    required this.proxyServerBaseUrl,
  });

  final String host;
  final int port;
  final String webRootPath;
  final Uri? proxyServerBaseUrl;

  factory _ServerOptions.fromArgs(List<String> args) {
    String readValue(String name, String fallback) {
      for (final arg in args) {
        final prefix = '--$name=';
        if (arg.startsWith(prefix)) {
          return arg.substring(prefix.length);
        }
      }
      return fallback;
    }

    final defaultWebRoot =
        '${Directory.current.path}${Platform.pathSeparator}build${Platform.pathSeparator}web';
    final proxyServerBaseUrl = _parseOptionalAbsoluteUri(
      readValue('proxy-server-base-url', '').trim(),
    );
    return _ServerOptions(
      host: readValue('host', '0.0.0.0'),
      port: int.tryParse(readValue('port', '8080')) ?? 8080,
      webRootPath: readValue('web-root', defaultWebRoot),
      proxyServerBaseUrl: proxyServerBaseUrl,
    );
  }

  static Uri? _parseOptionalAbsoluteUri(String rawValue) {
    if (rawValue.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(rawValue);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw ArgumentError.value(
        rawValue,
        'proxy-server-base-url',
        '必须是完整的绝对地址，例如 http://127.0.0.1:8081',
      );
    }
    return uri;
  }
}

class _ProxySession {
  NjustSession _session = NjustSession();
  DateTime lastAccessAt = DateTime.now();
  bool get hasActiveLogin => _session.hasActiveLogin;
  void touch() => lastAccessAt = DateTime.now();
  void reset() {
    _session.close();
    _session = NjustSession();
    touch();
  }

  Future<_ProxyResponse> send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    required List<int>? bodyBytes,
    required bool followRedirects,
  }) async {
    touch();
    final response = await _session.sendBytes(
      method,
      uri,
      headers: headers,
      bodyBytes: bodyBytes,
      followRedirects: followRedirects,
      redirectPolicy: isAllowedProxyTarget,
    );
    return _ProxyResponse(
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
      headers: response.headers,
      bodyBytes: response.bodyBytes,
    );
  }

  void close() => _session.close();
}

class _ProxyResponse {
  const _ProxyResponse({
    required this.statusCode,
    required this.reasonPhrase,
    required this.headers,
    required this.bodyBytes,
  });

  final int statusCode;
  final String? reasonPhrase;
  final Map<String, String> headers;
  final List<int> bodyBytes;
}
