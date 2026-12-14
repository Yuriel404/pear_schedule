import '../models/update_info.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'managed_http_client.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'app_user_agent.dart';
import 'diagnostic/diagnostic_level.dart';
import 'diagnostic_log.dart';
import 'update_apk_file.dart';

class AppUpdateService {
  AppUpdateService({DiagnosticLog? diagnostics}) : _diagnostics = diagnostics;

  static const _updateInstallerChannel = MethodChannel(
    'njust_schedule/update_installer',
  );

  /// 诊断日志：为空时不记录（只关心下载结果的测试场景）。
  final DiagnosticLog? _diagnostics;

  bool get shouldShowApkUpdate => true;

  Future<UpdateDownloadPreparation> prepareUpdateDownload(
    String remoteVersion,
  ) async {
    if (!Platform.isAndroid) {
      _logEvent(
        eventType: 'update_download_blocked',
        step: '当前平台不支持自动下载安装 APK',
        detail: Platform.operatingSystem,
      );
      return const UpdateDownloadPreparation(
        canDownloadAndInstall: false,
        message: '当前平台不支持自动下载安装 APK。',
      );
    }

    final downloadDirectoryPath = await _resolveAndroidUpdateDirectoryPath();
    if (downloadDirectoryPath == null || downloadDirectoryPath.isEmpty) {
      _logEvent(eventType: 'update_download_blocked', step: '定位不到可写入的安装包目录');
      return const UpdateDownloadPreparation(
        canDownloadAndInstall: false,
        message: '当前设备无法定位可写入的安装包目录，不能自动下载安装 APK。',
      );
    }

    final canInstallApk = await _canRequestPackageInstalls();
    if (!canInstallApk) {
      _logEvent(eventType: 'update_download_blocked', step: '未获授权安装未知来源应用');
      await _openManageUnknownAppSources();
      return const UpdateDownloadPreparation(
        canDownloadAndInstall: false,
        message: '请先在系统设置中允许本应用安装未知来源应用，然后重新检测更新。',
      );
    }

    return UpdateDownloadPreparation(
      canDownloadAndInstall: true,
      message: '正在下载安装包...',
      downloadDirectoryPath: downloadDirectoryPath,
    );
  }

  Future<String> downloadAndOpenUpdateApk(
    String remoteVersion, {
    required String downloadUrlTemplate,
    required String downloadDirectoryPath,
    required String Function(String version) normalizeVersion,
    int? versionCode,
    String? expectedSha256,
    void Function(int received, int? total)? onProgress,
  }) async {
    final directory = Directory(downloadDirectoryPath);
    await directory.create(recursive: true);
    // 整条链路的耗时：报告里"下载花了多久"是判断"是不是卡住了"的第一手信息。
    final stopwatch = Stopwatch()..start();

    final normalizedVersion = normalizeVersion(
      remoteVersion,
    ).replaceAll('+', '-').replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');

    // 远端给了 SHA-256 时，最终文件名在下载前就算得出来：若这份包已经躺在目录里
    // （上次下完没装成、用户先取消又点了重试），直接拿它安装，省掉整包重下。
    // 名字由内容摘要决定，但"名字对"不等于"内容对"——复用前本地再验一遍摘要。
    final expected = expectedSha256?.toLowerCase();
    if (expected != null && expected.isNotEmpty) {
      final cachedName = updateApkFinalName(
        normalizedVersion,
        versionCode: versionCode,
        sha256Hex: expected,
      );
      final cached = File(
        '${directory.path}${Platform.pathSeparator}$cachedName',
      );
      if (await cached.exists() && await _matchesSha256(cached, expected)) {
        final size = await cached.length();
        _logEvent(
          eventType: 'update_download_reused',
          step: '本地已有校验一致的安装包，直接安装',
          detail: '${_fileNameOf(cached)}  ${size}B',
        );
        return openDownloadedApk(cached, reused: true);
      }
    }

    // 清掉上次下载残留（没装成或装完没删）的安装包与分片：纯粹为省磁盘。
    // 正确性不再依赖这一步——最终文件名带内容短摘要，残留包不可能被误当成
    // 这次的包打开（见 finalizeDownloadedApk）。
    await clearDownloadedUpdates();

    // 先落到"版本名（+构建号）"的临时文件，下完算过摘要再改名
    // （见下方 finalizeDownloadedApk）。
    final tempFile = File(
      '${directory.path}${Platform.pathSeparator}'
      '${updateApkWorkingName(normalizedVersion, versionCode: versionCode)}',
    );
    var downloadUrl = downloadUrlTemplate.replaceAll(
      '{new_version}',
      remoteVersion,
    );
    // 远端若给了构建号，同时支持 {versionCode} 占位符；没有值时保留占位符原样
    // （宁可让地址明显不可用，也不要静默拼出一个错误地址）。
    final code = versionCode;
    if (code != null) {
      downloadUrl = downloadUrl.replaceAll('{versionCode}', code.toString());
    }

    final shaLabel = (expected == null || expected.isEmpty)
        ? '远端未提供摘要'
        : '期望 sha256 ${shortSha256(expected)}';
    _logEvent(
      eventType: 'update_download_started',
      step: '开始下载安装包',
      detail:
          '${_versionLabel(normalizedVersion, code)}  $shaLabel  $downloadUrl',
    );

    try {
      await _downloadFile(downloadUrl, tempFile, onProgress);
    } catch (error) {
      _logEvent(
        eventType: 'update_download_failed',
        step: '安装包下载失败',
        detail:
            '${_describe(error)}  已删除临时包  ${stopwatch.elapsedMilliseconds}ms',
      );
      // 失败即删：临时名里带着版本与构建号，留在公共下载目录里像个能装的包，容易被
      // 误点，也白占几十 MB（下次更新虽然会清掉，但不必等到那时候）。
      await deleteQuietly(tempFile);
      rethrow;
    }

    // 算本地摘要 →（远端给了值就）与远端比对 → 改名成「版本_构建号_短摘要」。
    // 同一个版本号重发的不同构建因此各有名字，不会撞车、也不会互相认错。
    late final File file;
    try {
      file = await finalizeDownloadedApk(
        tempFile,
        normalizedVersion: normalizedVersion,
        versionCode: versionCode,
        expectedSha256: expectedSha256,
      );
    } on UpdateApkChecksumException catch (error) {
      _logEvent(
        eventType: 'update_sha256_mismatch',
        step: '安装包校验失败，已删除下载的文件',
        detail:
            '期望 ${shortSha256(error.expected)}  实际 ${shortSha256(error.actual)}',
      );
      rethrow;
    }

    final message = await openDownloadedApk(file, reused: false);
    _logEvent(
      eventType: 'update_download_finished',
      step: '安装包已就绪并交给系统安装器',
      detail:
          '${_fileNameOf(file)}  ${await file.length()}B  '
          '${stopwatch.elapsedMilliseconds}ms',
    );
    return message;
  }

  /// 打开已落盘的安装包，返回给用户看的提示。
  ///
  /// 不是私有方法：测试替身会覆写它，以便在单测里把"拉起系统安装器"这一步换成
  /// 记账（否则 `flutter test` 会真的去打开一个 APK 文件）。生产路径照旧。
  Future<String> openDownloadedApk(File file, {required bool reused}) async {
    final openResult = await OpenFilex.open(file.path);
    if (openResult.type != ResultType.done) {
      _logEvent(
        eventType: 'update_install_open_failed',
        step: '拉不起系统安装器',
        detail: '${_fileNameOf(file)}  ${openResult.message}',
      );
      throw Exception('安装包已下载到 ${file.path}，但无法自动打开：${openResult.message}');
    }
    return reused ? '安装包已在设备上，直接安装：${file.path}' : '安装包已下载到：${file.path}';
  }

  /// 本地重算摘要，确认这次要复用的旧包内容没错。
  Future<bool> _matchesSha256(File file, String expected) async {
    try {
      return await sha256OfFile(file) == expected;
    } on FileSystemException {
      return false;
    }
  }

  /// 记录一条更新链路的诊断事件；级别由 `diagnosticEventLevels` 决定，WARN / ERROR
  /// 会进告警流。日志未打开时 `DiagnosticLog.addEvent` 自己会把记录丢掉。
  void _logEvent({
    required String eventType,
    required String step,
    String detail = '',
  }) {
    _diagnostics?.addEvent(
      module: LogModule.update,
      eventType: eventType,
      step: step,
      detail: detail,
    );
  }

  /// 日志里只写文件名：完整路径太长，报告里已有足够信息定位。
  String _fileNameOf(File file) => file.path.split(Platform.pathSeparator).last;

  /// 版本 + 构建号的展示写法。
  String _versionLabel(String normalizedVersion, int? versionCode) {
    final base = 'v$normalizedVersion';
    return versionCode == null ? base : '$base+$versionCode';
  }

  /// 异常信息进日志前去掉 `Exception: ` 前缀（与网络层同一处理）。
  String _describe(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  /// 已下载安装包的占用字节数。
  Future<int> downloadedUpdatesBytes() => _scanUpdateFiles(delete: false);

  /// 删除已下载但尚未安装（或装完残留）的安装包，返回释放的字节数。
  ///
  /// 只认应用自己的文件（下载中的 `njust_schedule_<version>[_<code>].apk`、下载完成的
  /// `njust_schedule_<version>[_<code>]_<短摘要>.apk`，以及分段下载留下的
  /// `.apk.part<序号>` 分片）：下载目录是公共目录，绝不能顺手删掉别人的文件。
  Future<int> clearDownloadedUpdates() => _scanUpdateFiles(delete: true);

  Future<int> _scanUpdateFiles({required bool delete}) async {
    var total = 0;
    for (final directory in await _updateDirectoryCandidates()) {
      if (!await directory.exists()) continue;
      try {
        final entities = await directory.list().toList();
        for (final entity in entities) {
          if (entity is! File) continue;
          if (!_isOwnUpdateFile(entity)) continue;
          try {
            total += await entity.length();
            if (delete) await entity.delete();
          } on FileSystemException {
            // 单个文件读不到 / 删不掉就跳过，不影响其余条目。
          }
        }
      } on FileSystemException {
        // 目录列不出来就当它没有。
      }
    }
    return total;
  }

  /// 是否是本应用留在下载目录里的文件（成品、临时包或分片）。
  bool _isOwnUpdateFile(File file) {
    final name = _fileNameOf(file);
    return isUpdateApkFileName(name) || isUpdateApkPartFileName(name);
  }

  /// 更新时可能落盘的全部目录：公共下载目录、应用私有 updates、文档目录。
  Future<List<Directory>> _updateDirectoryCandidates() async {
    final directories = <Directory>[];
    final downloads = await getExternalStorageDirectories(
      type: StorageDirectory.downloads,
    );
    if (downloads != null) directories.addAll(downloads);
    final external = await getExternalStorageDirectory();
    if (external != null) {
      directories.add(
        Directory('${external.path}${Platform.pathSeparator}updates'),
      );
    }
    directories.add(await getApplicationDocumentsDirectory());
    return directories;
  }

  Future<String?> _resolveAndroidUpdateDirectoryPath() async {
    final androidDownloadDirs = await getExternalStorageDirectories(
      type: StorageDirectory.downloads,
    );
    if (androidDownloadDirs != null && androidDownloadDirs.isNotEmpty) {
      for (final directory in androidDownloadDirs) {
        if (await directory.exists()) {
          return directory.path;
        }
      }
      return androidDownloadDirs.first.path;
    }

    final externalDirectory = await getExternalStorageDirectory();
    if (externalDirectory != null) {
      return '${externalDirectory.path}${Platform.pathSeparator}updates';
    }

    final documentsDirectory = await getApplicationDocumentsDirectory();
    return documentsDirectory.path;
  }

  /// 分段下载的门槛与上限：每段至少约 2MB，最多 4 段。
  static const _minSegmentBytes = 2 * 1024 * 1024;
  static const _maxSegments = 4;

  /// 分块上报进度的节流阈值（分段并发时回调很密）。
  static const _progressStepBytes = 256 * 1024;

  Future<void> _downloadFile(
    String url,
    File file,
    void Function(int received, int? total)? onProgress,
  ) async {
    // 先探测服务端是否支持 Range 分段：支持则并发分段下载，弱网/限速下更快；
    // 不支持（或分段中途失败）则回退到单连接整包下载。
    final total = await _probeTotalLength(url);
    final segments = total == null ? 1 : _segmentsFor(total);
    if (segments > 1) {
      try {
        await _downloadMultipart(
          url,
          file,
          total: total!,
          segments: segments,
          onProgress: onProgress,
        );
        return;
      } catch (error) {
        // 分段失败（Range 被拒、中途断连等）：清理交给单连接路径整包重下。
        // 最终也许照样成功，但"过程不正常"必须留痕，否则弱网抖动永远查不出来。
        _logEvent(
          eventType: 'update_multipart_fallback',
          step: '分段下载失败，改用单连接整包下载',
          detail: '$segments 段  ${_describe(error)}',
        );
      }
    }
    await _downloadSingle(url, file, onProgress);
  }

  /// 分段数：每段至少约 [_minSegmentBytes]，最多 [_maxSegments] 段；
  /// 太小（不足两段）就不分段，避免并发开销得不偿失。
  int _segmentsFor(int total) {
    if (total < _minSegmentBytes * 2) return 1;
    final bySize = total ~/ _minSegmentBytes;
    return bySize.clamp(2, _maxSegments).toInt();
  }

  /// 用 `Range: bytes=0-0` 探测总长度：返回 206 且能从 `Content-Range` 解析出
  /// 总长才算支持分段；其余（200 / 缺头 / 异常）返回 null。
  Future<int?> _probeTotalLength(String url) async {
    final client = managedHttpClient(lane: 'appUpdate', label: '安装包下载');
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers['User-Agent'] = AppUserAgent.client;
      request.headers['Range'] = 'bytes=0-0';
      final response = await client.send(request);
      // 不读完响应体连接不会释放；探测本身只取 1 字节。
      await response.stream.drain<void>();
      if (response.statusCode != 206) return null;
      final contentRange = response.headers['content-range'];
      if (contentRange == null) return null;
      // 形如 `bytes 0-0/12345`。
      final slash = contentRange.lastIndexOf('/');
      if (slash < 0) return null;
      final value = int.tryParse(contentRange.substring(slash + 1).trim());
      return (value != null && value > 0) ? value : null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// 分段并发下载：各段先各自下到一个临时分片文件，全部完成后再按顺序拼接成
  /// 最终文件。
  ///
  /// 不用「同一文件多句柄定位写入」，是因为 Dart 没有「不截断且可随机写」的打开
  /// 模式：`FileMode.writeOnly` 会截断、`writeOnlyAppend` 走 O_APPEND 会忽略定位，
  /// 两者都会写坏文件（真机实测安装时报「解析包出现问题」）。分片 + 拼接没有这些坑。
  Future<void> _downloadMultipart(
    String url,
    File file, {
    required int total,
    required int segments,
    void Function(int received, int? total)? onProgress,
  }) async {
    final segmentSize = (total + segments - 1) ~/ segments;
    final partFiles = <File>[];
    var received = 0;
    var lastReported = 0;
    onProgress?.call(0, total);

    void report() {
      if (received - lastReported >= _progressStepBytes || received >= total) {
        lastReported = received;
        onProgress?.call(received, total);
      }
    }

    try {
      final futures = <Future<void>>[];
      for (var index = 0; index < segments; index++) {
        final start = index * segmentSize;
        if (start >= total) break;
        final end = (start + segmentSize - 1).clamp(0, total - 1).toInt();
        final part = File('${file.path}.part$index');
        partFiles.add(part);
        futures.add(
          _downloadSegment(
            url,
            part,
            start: start,
            end: end,
            onBytes: (count) {
              received += count;
              report();
            },
          ),
        );
      }
      await Future.wait(futures);

      // 按分片顺序拼接成最终文件。
      final sink = file.openWrite();
      try {
        for (final part in partFiles) {
          await sink.addStream(part.openRead());
        }
      } finally {
        await sink.close();
      }

      // 结构完整性兜底：长度不符就当失败，交给单连接整包重下。
      if (await file.length() != total) {
        throw Exception('分段下载拼接后长度不符');
      }
      onProgress?.call(total, total);
    } finally {
      // 清理临时分片（成功或失败都要清）。
      for (final part in partFiles) {
        try {
          if (await part.exists()) await part.delete();
        } on FileSystemException {
          // 清理失败不影响结果。
        }
      }
    }
  }

  /// 下载单个区间 [start]-[end]（含）到 [part]，并校验收到的字节数正好等于区间长度。
  Future<void> _downloadSegment(
    String url,
    File part, {
    required int start,
    required int end,
    required void Function(int count) onBytes,
  }) async {
    final client = managedHttpClient(lane: 'appUpdate', label: '安装包下载');
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers['User-Agent'] = AppUserAgent.client;
      request.headers['Range'] = 'bytes=$start-$end';
      final response = await client.send(request);
      if (response.statusCode != 206) {
        throw Exception('分段下载失败 (${response.statusCode})');
      }
      var written = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          written += chunk.length;
          onBytes(chunk.length);
        }
      } finally {
        await sink.close();
      }
      final expected = end - start + 1;
      if (written != expected) {
        throw Exception('分段长度不符（收到 $written，应为 $expected）');
      }
    } finally {
      client.close();
    }
  }

  /// 单连接顺序下载（不支持分段或分段失败时的回退路径）。
  Future<void> _downloadSingle(
    String url,
    File file,
    void Function(int received, int? total)? onProgress,
  ) async {
    final client = managedHttpClient(lane: 'appUpdate', label: '安装包下载');
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers['User-Agent'] = AppUserAgent.client;
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw Exception('安装包下载失败 (${response.statusCode})');
      }

      // 服务端可能不给 Content-Length：此时 total 为 null，界面回退到不确定进度。
      final total = response.contentLength;
      if (await file.exists()) {
        await file.delete();
      }
      final sink = file.openWrite();
      var received = 0;
      onProgress?.call(received, total);
      try {
        // 自己逐块搬运（而不是 stream.pipe），顺便统计已下载字节上报进度。
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
      } finally {
        await sink.close();
      }
      // 与分段路径同一条底线：响应流可能"干净地提前结束"（中间层断连却不抛异常），
      // 所以按收到的字节数与 Content-Length 对账，少了就当失败——宁可让用户重试，
      // 也别把残缺包送去安装。（服务端不给长度时无从对账，此时只有远端 SHA-256 兜底。）
      if (total != null && received != total) {
        throw Exception('安装包下载不完整（收到 $received 字节，应为 $total）');
      }
    } finally {
      client.close();
    }
  }

  Future<bool> _canRequestPackageInstalls() async {
    if (!Platform.isAndroid) {
      return false;
    }
    try {
      final result = await _updateInstallerChannel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> _openManageUnknownAppSources() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await _updateInstallerChannel.invokeMethod<void>(
        'openManageUnknownAppSources',
      );
    } on PlatformException {
      return;
    }
  }
}
