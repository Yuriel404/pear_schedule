@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/web_server.dart' show isAllowedProxyTarget;

/// 按 README 的命令真实执行 `dart run tool/web_server.dart`（纯 Dart，没有 dart:ui），
/// 再对临时 Web 根目录做越界、符号链接、SPA 回落和代理目标白名单检查。
/// 所有请求都只发往本机，不会访问学校站点。
const _indexMarker = 'PEAR_INDEX_PAGE';
const _sentinel = 'SENTINEL_OUTSIDE_WEB_ROOT';

void main() {
  late Directory tempDir;
  late Process server;
  late int port;
  final log = StringBuffer();

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('pear-web-server-');
    final root = await Directory('${tempDir.path}/public').create();
    await File('${root.path}/index.html').writeAsString(
      '<html><body>$_indexMarker</body></html>',
    );
    await File('${root.path}/main.dart.js').writeAsString('// js');
    await File('${tempDir.path}/outside.txt').writeAsString(_sentinel);
    await Link('${root.path}/leak.txt').create('${tempDir.path}/outside.txt');

    port = await _freePort();
    server = await Process.start(_dartExecutable(), [
      'run',
      'tool/web_server.dart',
      '--host=127.0.0.1',
      '--port=$port',
      '--web-root=${root.path}',
    ]);
    final ready = Completer<void>();
    void collect(Stream<List<int>> stream) {
      stream.transform(utf8.decoder).transform(const LineSplitter()).listen((
        line,
      ) {
        log.writeln(line);
        if (line.startsWith('Web server running') && !ready.isCompleted) {
          ready.complete();
        }
      });
    }

    collect(server.stdout);
    collect(server.stderr);
    unawaited(
      server.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(StateError('web_server exited with $code\n$log'));
        }
      }),
    );
    await ready.future.timeout(
      const Duration(minutes: 3),
      onTimeout: () => throw TimeoutException('web_server did not start\n$log'),
    );
  });

  tearDownAll(() async {
    server.kill();
    await server.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        server.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    await tempDir.delete(recursive: true);
  });

  Future<_RawResponse> rawRequest(String method, String target, [String? body]) async {
    // 用原始套接字发送，保证 `..%2f` 这类路径原样到达服务器，不被客户端规范化。
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    final bytes = body == null ? const <int>[] : utf8.encode(body);
    socket.write(
      '$method $target HTTP/1.1\r\n'
      'Host: 127.0.0.1:$port\r\n'
      'Connection: close\r\n'
      '${body == null ? '' : 'Content-Type: application/json\r\nContent-Length: ${bytes.length}\r\n'}'
      '\r\n',
    );
    socket.add(bytes);
    await socket.flush();
    final text = await utf8.decoder.bind(socket).join();
    socket.destroy();
    final status = int.parse(text.split(' ')[1]);
    return _RawResponse(status, text);
  }

  test('dart run tool/web_server.dart starts and serves /', () async {
    final response = await rawRequest('GET', '/');
    expect(response.status, HttpStatus.ok);
    expect(response.text.toLowerCase(), contains('content-type: text/html'));
    expect(response.text, contains(_indexMarker));
  });

  test('/index.html is served', () async {
    final response = await rawRequest('GET', '/index.html');
    expect(response.status, HttpStatus.ok);
    expect(response.text, contains(_indexMarker));
  });

  test('SPA route without extension falls back to index.html', () async {
    final response = await rawRequest('GET', '/schedule/week');
    expect(response.status, HttpStatus.ok);
    expect(response.text, contains(_indexMarker));
  });

  test('missing asset with extension stays 404', () async {
    final response = await rawRequest('GET', '/missing.js');
    expect(response.status, HttpStatus.notFound);
    expect(response.text, isNot(contains(_indexMarker)));
  });

  test('existing asset is served with a JS content type', () async {
    final response = await rawRequest('GET', '/main.dart.js');
    expect(response.status, HttpStatus.ok);
    expect(response.text.toLowerCase(), contains('content-type: text/javascript'));
  });

  for (final target in [
    '/..%2foutside.txt',
    '/..%2Foutside.txt',
    '/%2e%2e/outside.txt',
    '/../outside.txt',
  ]) {
    test('path traversal $target cannot read outside the web root', () async {
      final response = await rawRequest('GET', target);
      expect(response.text, isNot(contains(_sentinel)));
      expect(response.status, isNot(HttpStatus.ok));
    });
  }

  test('symlink pointing outside the web root is not served', () async {
    final response = await rawRequest('GET', '/leak.txt');
    expect(response.text, isNot(contains(_sentinel)));
    expect(response.status, HttpStatus.notFound);
  });

  test('health route is still served by the proxy handler', () async {
    final response = await rawRequest('GET', '/__proxy__/health');
    expect(response.status, HttpStatus.ok);
    expect(response.text, contains('"ok":true'));
  });

  for (final url in [
    'http://127.0.0.1:PORT/',
    'http://bkjw.njust.edu.cn/',
    'https://bkjw.njust.edu.cn:8443/',
    'https://bkjw.njust.edu.cn.evil.test/',
    'file:///etc/passwd',
  ]) {
    test('proxy rejects non-allowlisted target $url with 403', () async {
      final target = url.replaceFirst('PORT', '$port');
      final response = await rawRequest(
        'POST',
        '/__proxy__/request',
        jsonEncode({'method': 'GET', 'url': target}),
      );
      expect(response.status, HttpStatus.forbidden);
    });
  }

  test('allowlist matches exact school origins only', () {
    for (final ok in [
      'https://bkjw.njust.edu.cn/njlgdx/framework/main.jsp',
      'https://ids.njust.edu.cn:443/authserver/login',
      'https://ehall2.njust.edu.cn/',
      'https://yjs.njust.edu.cn/x',
      'https://error.njust.edu.cn/',
    ]) {
      expect(isAllowedProxyTarget(Uri.parse(ok)), isTrue, reason: ok);
    }
    for (final bad in [
      'http://ids.njust.edu.cn/',
      'https://ids.njust.edu.cn:8443/',
      'https://evil.njust.edu.cn/',
      'https://ids.njust.edu.cn.evil.test/',
      'https://127.0.0.1/',
      'ftp://ids.njust.edu.cn/',
      'ids.njust.edu.cn/authserver',
    ]) {
      expect(isAllowedProxyTarget(Uri.parse(bad)), isFalse, reason: bad);
    }
  });
}

class _RawResponse {
  const _RawResponse(this.status, this.text);
  final int status;
  final String text;
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

/// `flutter test` 里的 [Platform.resolvedExecutable] 是 flutter_tester，
/// 这里优先用同一份 Flutter SDK 自带的 dart。
///
/// Windows 上 `$FLUTTER_ROOT/bin/dart` 是给 shell 用的脚本，直接交给
/// [Process.start] 会报「不是有效的 Win32 应用程序」，所以先取 SDK 里的
/// `dart.exe`。
String _dartExecutable() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null && flutterRoot.isNotEmpty) {
    final candidates = <String>[
      if (Platform.isWindows) '$flutterRoot/bin/cache/dart-sdk/bin/dart.exe',
      '$flutterRoot/bin/dart',
    ];
    for (final path in candidates) {
      final file = File(path);
      if (file.existsSync()) return file.path;
    }
  }
  return 'dart';
}
