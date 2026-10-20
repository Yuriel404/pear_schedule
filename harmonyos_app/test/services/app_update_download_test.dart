import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/app_update_service.dart';
import 'package:njust_schedule/services/diagnostic/alert_center.dart';
import 'package:njust_schedule/services/diagnostic/diagnostic_level.dart';
import 'package:njust_schedule/services/diagnostic_log.dart';
import 'package:njust_schedule/services/diagnostic_store_types.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/update_apk_file.dart';

const _version = '1.1.8';
const _code = 10110;

/// 分段下载的门槛是 2MB/段（最少 2 段），所以这个长度刚好触发"分 2 段"。
const _multipartBytes = 4 * 1024 * 1024 + 123;

List<int> _payload(int size) =>
    List<int>.generate(size, (index) => (index * 31 + 7) % 251);

String _digestOf(List<int> bytes) => sha256.convert(bytes).toString();

String _pathIn(Directory directory, String name) =>
    '${directory.path}${Platform.pathSeparator}$name';

/// 回环地址上的假安装包服务端：可控是否支持 Range、是否提前断开。
class _FakeApkServer {
  _FakeApkServer(
    this.bytes, {
    this.supportsRange = true,
    this.truncate = false,
    this.truncateSegments = false,
  });

  final List<int> bytes;

  /// 支持 Range 时按 `bytes=start-end` 返回 206；不支持则一律 200 整包。
  final bool supportsRange;

  /// 声明完整长度却只发一半就断开，模拟中间层"干净地提前结束"。
  final bool truncate;

  /// Range 分段响应只发一半：分段校验必然失败，从而走"回退单连接"。
  final bool truncateSegments;

  late final HttpServer _server;
  int requestCount = 0;
  final List<String> requestedPaths = [];

  int get port => _server.port;

  Uri get uri => Uri.parse('http://127.0.0.1:$port/app.apk');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      requestCount++;
      requestedPaths.add(request.uri.path);
      try {
        await _respond(request);
      } catch (_) {
        // 故意断连时服务端自己也可能报错，测试只关心客户端看到什么。
      }
    });
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _respond(HttpRequest request) async {
    final response = request.response;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final match = range == null
        ? null
        : RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range);
    if (supportsRange && match != null) {
      final start = int.parse(match.group(1)!);
      final rawEnd = match.group(2)!;
      final end = rawEnd.isEmpty ? bytes.length - 1 : int.parse(rawEnd);
      final body = bytes.sublist(start, end + 1);
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/${bytes.length}',
      );
      response.contentLength = body.length;
      // 探测请求只要 1 字节（bytes=0-0）：必须正常返回，否则连"服务端支持 Range"
      // 都探测不出来，就不是在测回退了。
      if (truncateSegments && body.length > 1) {
        final socket = await response.detachSocket();
        socket.add(body.sublist(0, body.length ~/ 2));
        await socket.flush();
        await socket.close();
        return;
      }
      response.add(body);
    } else {
      response.statusCode = HttpStatus.ok;
      response.contentLength = bytes.length;
      if (truncate) {
        // 声明完整长度、只发一半就掐断连接：模拟中间层"干净地提前结束"。
        // 用 detachSocket 而不是 close()，免得 Dart 自己因为"没发够"而报错，
        // 那样就不是在测客户端，而是在测服务端了。
        final socket = await response.detachSocket();
        socket.add(bytes.sublist(0, bytes.length ~/ 2));
        await socket.flush();
        await socket.close();
        return;
      }
      response.add(bytes);
    }
    await response.close();
  }
}

/// 测试替身：拦下"打开安装包"（否则 `flutter test` 会真的去拉起系统安装器），
/// 并把清理调用记账，用于验证"命中缓存时不会再清目录、也不会再请求网络"。
class _TestUpdateService extends AppUpdateService {
  _TestUpdateService({super.diagnostics});

  final List<String> openedPaths = [];
  final List<bool> reusedFlags = [];
  int clearCalls = 0;

  @override
  Future<int> clearDownloadedUpdates() async {
    clearCalls++;
    return 0;
  }

  @override
  Future<String> openDownloadedApk(File file, {required bool reused}) async {
    openedPaths.add(file.path);
    reusedFlags.add(reused);
    return reused ? '直接安装' : '已下载';
  }
}

/// 诊断日志的假依赖：内存里的偏好设置与日志段。
class _FakeStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _MemoryStore extends DiagnosticStore {
  final Map<String, String> segments = {};

  @override
  Future<List<DiagnosticSegment>> listSegments() async => const [];

  @override
  Future<String> readSegment(String id) async => segments[id] ?? '';

  @override
  Future<void> appendSegment(String id, String chunk) async {
    segments[id] = (segments[id] ?? '') + chunk;
  }

  @override
  Future<void> deleteSegment(String id) async {
    segments.remove(id);
  }
}

List<String> _events(DiagnosticLog log) =>
    log.entries.map((entry) => entry.eventType).toList();

DiagnosticEntry _lastEvent(DiagnosticLog log, String eventType) =>
    log.entries.lastWhere((entry) => entry.eventType == eventType);

Future<List<File>> _filesIn(Directory directory, bool Function(String) match) async {
  final result = <File>[];
  await for (final entity in directory.list()) {
    if (entity is! File) continue;
    final name = entity.path.split(Platform.pathSeparator).last;
    if (match(name)) result.add(entity);
  }
  return result;
}

void main() {
  late Directory directory;
  late DiagnosticLog log;
  late _TestUpdateService service;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('apk_download');
    // 必须显式给告警中心：不给的话 WARN / ERROR 只进日志、不进告警流，
    // 那就测不出"这类事件会提醒用户"。
    log = DiagnosticLog(
      _FakeStorage(),
      _MemoryStore(),
      alerts: DiagnosticAlertCenter(),
    );
    await log.setEnabled(true);
    service = _TestUpdateService(diagnostics: log);
  });

  tearDown(() async {
    if (directory.existsSync()) await directory.delete(recursive: true);
  });

  Future<String> download({
    required Uri url,
    int? versionCode = _code,
    String? expectedSha256,
    void Function(int received, int? total)? onProgress,
  }) => service.downloadAndOpenUpdateApk(
    _version,
    downloadUrlTemplate: url.toString(),
    downloadDirectoryPath: directory.path,
    normalizeVersion: (version) => version,
    versionCode: versionCode,
    expectedSha256: expectedSha256,
    onProgress: onProgress,
  );

  String finalName(String digest, {int? versionCode = _code}) =>
      updateApkFinalName(_version, versionCode: versionCode, sha256Hex: digest);

  group('安装包下载', () {
    test('服务端支持 Range 时分段下载并拼接出完整包，分片清理干净', () async {
      final bytes = _payload(_multipartBytes);
      final digest = _digestOf(bytes);
      final server = _FakeApkServer(bytes);
      await server.start();
      addTearDown(server.stop);

      final totals = <int?>[];
      await download(
        url: server.uri,
        expectedSha256: digest,
        onProgress: (received, total) => totals.add(total),
      );

      final expectedPath = _pathIn(directory, finalName(digest));
      expect(service.openedPaths, [expectedPath]);
      expect(service.reusedFlags, [false]);
      expect(service.clearCalls, 1);
      // 内容与远端公布的一致，说明分段区间没重叠也没缺漏。
      expect(await sha256OfFile(File(expectedPath)), digest);
      // 进度最后要落在"全部收完"上。
      expect(totals.last, bytes.length);
      // 探测 1 次 + 两段各 1 次：证明真的走了分段，而不是悄悄回退到单连接。
      expect(server.requestCount, 3);
      // 临时包与分片都不该留下。
      expect(await _filesIn(directory, isUpdateApkPartFileName), isEmpty);
      expect(
        await File(
          _pathIn(
            directory,
            updateApkWorkingName(_version, versionCode: _code),
          ),
        ).exists(),
        isFalse,
      );
    });

    test('服务端不支持 Range 时回退单连接整包下载', () async {
      final bytes = _payload(_multipartBytes);
      final digest = _digestOf(bytes);
      final server = _FakeApkServer(bytes, supportsRange: false);
      await server.start();
      addTearDown(server.stop);

      await download(url: server.uri, expectedSha256: digest);

      final expectedPath = _pathIn(directory, finalName(digest));
      expect(service.openedPaths, [expectedPath]);
      expect(await sha256OfFile(File(expectedPath)), digest);
      expect(await _filesIn(directory, isUpdateApkPartFileName), isEmpty);
      // 探测 1 次 + 整包 1 次：确实没分段。
      expect(server.requestCount, 2);
    });

    test('远端没给 sha256 时仍按本地摘要命名，名字里带版本与构建号', () async {
      final bytes = _payload(32 * 1024);
      final digest = _digestOf(bytes);
      final server = _FakeApkServer(bytes);
      await server.start();
      addTearDown(server.stop);

      await download(url: server.uri);

      expect(service.openedPaths, [
        _pathIn(directory, finalName(digest)),
      ]);
    });

    test('远端 sha256 不符时删掉文件并报错，不会交给安装器', () async {
      final server = _FakeApkServer(_payload(64 * 1024));
      await server.start();
      addTearDown(server.stop);

      await expectLater(
        download(url: server.uri, expectedSha256: _digestOf([1, 2, 3])),
        throwsA(isA<Exception>()),
      );

      expect(service.openedPaths, isEmpty);
      expect(await _filesIn(directory, isUpdateApkFileName), isEmpty);
    });

    test('已下载且摘要一致的包直接复用，不再请求网络也不清目录', () async {
      final bytes = _payload(64 * 1024);
      final digest = _digestOf(bytes);
      final cached = File(_pathIn(directory, finalName(digest)));
      await cached.writeAsBytes(bytes);
      final server = _FakeApkServer(bytes);
      await server.start();
      addTearDown(server.stop);

      await download(url: server.uri, expectedSha256: digest);

      expect(server.requestCount, 0);
      expect(service.clearCalls, 0);
      expect(service.reusedFlags, [true]);
      expect(service.openedPaths, [cached.path]);
    });

    test('同名文件内容被换过时不复用，重新下载并覆盖回去', () async {
      final bytes = _payload(64 * 1024);
      final digest = _digestOf(bytes);
      final tampered = File(_pathIn(directory, finalName(digest)));
      await tampered.writeAsBytes(_payload(1024));
      final server = _FakeApkServer(bytes);
      await server.start();
      addTearDown(server.stop);

      await download(url: server.uri, expectedSha256: digest);

      expect(server.requestCount, greaterThan(0));
      expect(service.reusedFlags, [false]);
      // 覆盖之后磁盘上那份必须就是我们刚校验过的内容。
      expect(await sha256OfFile(tampered), digest);
    });

    test('服务端提前断开时下载失败，不会把残缺包交给安装器', () async {
      final server = _FakeApkServer(_payload(64 * 1024), truncate: true);
      await server.start();
      addTearDown(server.stop);

      // 不给 sha256：此时只有"收够字节数"这条底线能拦住残缺包。
      await expectLater(
        download(url: server.uri),
        throwsA(isA<Object>()),
      );

      expect(service.openedPaths, isEmpty);
      // 失败即删：临时包和成品名都不该留下（半成品留在公共下载目录里像个能装的包）。
      expect(await _filesIn(directory, isUpdateApkFileName), isEmpty);
    });

    test('下载地址模板里的 {new_version} 与 {versionCode} 会被替换', () async {
      final bytes = _payload(16 * 1024);
      final server = _FakeApkServer(bytes);
      await server.start();
      addTearDown(server.stop);

      await service.downloadAndOpenUpdateApk(
        _version,
        downloadUrlTemplate:
            'http://127.0.0.1:${server.port}/{new_version}/{versionCode}/app.apk',
        downloadDirectoryPath: directory.path,
        normalizeVersion: (version) => version,
        versionCode: _code,
      );

      expect(server.requestedPaths, isNotEmpty);
      expect(server.requestedPaths.first, '/$_version/$_code/app.apk');
    });
  });

  group('下载链路的诊断日志', () {
    test('成功下载记录「开始」与「就绪」，且不产生告警', () async {
      final bytes = _payload(32 * 1024);
      final digest = _digestOf(bytes);
      final server = _FakeApkServer(bytes);
      await server.start();
      addTearDown(server.stop);

      await download(url: server.uri, expectedSha256: digest);

      expect(_events(log), contains('update_download_started'));
      expect(_events(log), contains('update_download_finished'));
      final finished = _lastEvent(log, 'update_download_finished');
      expect(finished.module, LogModule.update.name);
      expect(finished.effectiveLevel, LogLevel.info);
      // 报告里要能看出最终落盘的是哪个文件。
      expect(finished.detail, contains(finalName(digest)));
      expect(finished.detail, contains('ms'));
      expect(log.alerts, isEmpty);

      final started = _lastEvent(log, 'update_download_started');
      expect(started.detail, contains('v$_version+$_code'));
      expect(started.detail, contains(shortSha256(digest)));
    });

    test('命中已下载的包只记「复用」，不记「开始下载」', () async {
      final bytes = _payload(32 * 1024);
      final digest = _digestOf(bytes);
      await File(_pathIn(directory, finalName(digest))).writeAsBytes(bytes);
      final server = _FakeApkServer(bytes);
      await server.start();
      addTearDown(server.stop);

      await download(url: server.uri, expectedSha256: digest);

      expect(_events(log), contains('update_download_reused'));
      expect(_events(log), isNot(contains('update_download_started')));
      expect(_lastEvent(log, 'update_download_reused').detail, contains(finalName(digest)));
    });

    test('分段失败回退单连接记 WARN 并进告警流，回退后照样成功', () async {
      final bytes = _payload(_multipartBytes);
      final digest = _digestOf(bytes);
      final server = _FakeApkServer(bytes, truncateSegments: true);
      await server.start();
      addTearDown(server.stop);

      await download(url: server.uri, expectedSha256: digest);

      final fallback = _lastEvent(log, 'update_multipart_fallback');
      expect(fallback.effectiveLevel, LogLevel.warn);
      expect(fallback.detail, contains('2 段'));
      expect(
        log.alerts.map((alert) => alert.eventType),
        contains('update_multipart_fallback'),
      );
      // 回退之后仍然下完并安装。
      expect(_events(log), contains('update_download_finished'));
      expect(service.openedPaths, [ _pathIn(directory, finalName(digest)) ]);
    });

    test('sha256 不符记 ERROR（带期望与实际前缀）并进告警流', () async {
      final server = _FakeApkServer(_payload(16 * 1024));
      await server.start();
      addTearDown(server.stop);
      final wrong = _digestOf([1, 2, 3]);

      await expectLater(
        download(url: server.uri, expectedSha256: wrong),
        throwsA(isA<Exception>()),
      );

      final mismatch = _lastEvent(log, 'update_sha256_mismatch');
      expect(mismatch.effectiveLevel, LogLevel.error);
      expect(mismatch.detail, contains(shortSha256(wrong)));
      expect(
        log.alerts.map((alert) => alert.eventType),
        contains('update_sha256_mismatch'),
      );
    });

    test('下载失败记 ERROR，并注明已删除临时包', () async {
      final server = _FakeApkServer(_payload(16 * 1024), truncate: true);
      await server.start();
      addTearDown(server.stop);

      await expectLater(download(url: server.uri), throwsA(isA<Object>()));

      final failed = _lastEvent(log, 'update_download_failed');
      expect(failed.effectiveLevel, LogLevel.error);
      expect(failed.detail, contains('已删除临时包'));
      expect(
        log.alerts.map((alert) => alert.eventType),
        contains('update_download_failed'),
      );
    });

    test('前置条件不满足时记「无法自动安装更新」', () async {
      // 测试宿主机不是 Android，正好走"平台不支持"这条分支。
      final preparation = await service.prepareUpdateDownload(_version);

      expect(preparation.canDownloadAndInstall, isFalse);
      final blocked = _lastEvent(log, 'update_download_blocked');
      expect(blocked.effectiveLevel, LogLevel.warn);
      expect(blocked.step, contains('平台'));
    });
  });
}
